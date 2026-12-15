import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:karipa/main.dart';
import 'package:karipa/services/device_connectivity.dart';
import 'package:karipa/services/active_recording_draft_store.dart';
import 'package:karipa/services/api_service.dart';
import 'package:karipa/services/auth_service.dart';
import 'package:karipa/services/favorite_routes_provider.dart';
import 'package:karipa/services/pending_activity_sync_store.dart';
import 'package:karipa/services/theme_service.dart';
import 'package:karipa/services/unit_preferences.dart';
import 'package:karipa/widgets/pending_activity_sync.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'favorite_routes_provider_test.dart' show route;
import 'workout_gps_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('karipa/connectivity');
  const changes = EventChannel('karipa/connectivity/events');
  const queue = PendingActivitySyncStore();
  late BuiltInMapCachingProvider cache;
  setUpAll(() {
    DeviceConnectivity.useNativeChannel = true;
    cache = BuiltInMapCachingProvider.getOrCreateInstance(
      cacheDirectory: Directory('build/offline-test-cache').absolute.path,
      maxCacheSize: null,
      readOnly: true,
    );
  });
  tearDownAll(() => cache.destroy());

  testWidgets('relaunch restores a finished draft for review and discard',
      (tester) async {
    SharedPreferences.setMockInitialValues({'isGuest': true});
    final store = ActiveRecordingDraftStore('guest');
    final draft = ActiveRecordingDraft(
      recordingMode: 'free',
      activityType: 'walking',
      startedAtUtc: DateTime.utc(2026, 12, 15),
    )..completedAtUtc = DateTime.utc(2026, 12, 15, 0, 5);
    await store.save(draft);
    SharedPreferences.resetStatic();
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => AuthService()),
        ChangeNotifierProvider(create: (_) => ThemeService()),
        ChangeNotifierProvider(create: (_) => UnitPreferences()),
      ],
      child: const KaripaApp(),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Save activity'), findsOneWidget);
    expect((await store.load())!.idempotencyKey, draft.idempotencyKey);
    await tester.tap(find.text('Discard activity'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Discard activity').last);
    await tester.pumpAndSettle();
    expect(await store.load(), isNull);
  });

  testWidgets('a timed-out upload retries the original payload on resume',
      (tester) async {
    SharedPreferences.setMockInitialValues(
        {'token': 'test-token', 'user_id': '7'});
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (_) async => true);
    messenger.setMockStreamHandler(
        changes, MockStreamHandler.inline(onListen: (_, events) {}));
    final auth = AuthService();
    await auth.initialized;
    final uploads = <String>[];
    await http.runWithClient(() async {
      await tester.pumpWidget(ChangeNotifierProvider.value(
        value: auth,
        child: const PendingActivitySync(child: SizedBox.shrink()),
      ));
      await tester.pump();
      final result = await ApiService.saveActivity(
        activityType: 'running',
        recordingMode: 'free_recording',
        distanceMeters: 1000,
        durationSeconds: 300,
        timePerKm: const [
          {'kilometer': 1, 'timeSeconds': 300}
        ],
        idempotencyKey: 'retry-7',
        startedAt: DateTime.utc(2026, 12, 15),
        completedAt: DateTime.utc(2026, 12, 15, 0, 5),
      );
      expect(result['pendingSync'], isTrue);
      expect(await queue.load(auth.recordingOwner), hasLength(1));
      final observer = tester.state(find.byType(PendingActivitySync))
          as WidgetsBindingObserver;
      observer.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await tester.pump();
      expect(uploads, hasLength(2));
      expect(uploads.first, uploads.last);
      expect(await queue.load(auth.recordingOwner), isEmpty);
      await tester.pumpWidget(const SizedBox.shrink());
      auth.dispose();
    },
        () => MockClient((request) async {
              if (request.url.path.endsWith('/health')) {
                return http.Response(
                    '{"status":"ok","service":"karipa-backend"}', 200);
              }
              if (request.url.path.endsWith('/tunnel')) {
                return http.Response(
                    '{"success":true,"url":"https://fixture.trycloudflare.com"}',
                    200);
              }
              uploads.add(request.body);
              if (uploads.length == 1) {
                throw TimeoutException('No acknowledgement');
              }
              return http.Response(
                  '{"success":true,"alreadySaved":true,"activity":{"id":"1"}}',
                  200);
            }));
  });

  for (final planned in [false, true]) {
    final mode = planned ? 'plan_route' : 'free_recording';
    testWidgets('$mode records offline and syncs once on reconnect',
        (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final gps = WorkoutGpsFixture(tester);
      var online = false;
      final messenger = tester.binding.defaultBinaryMessenger;
      late MockStreamHandlerEventSink events;
      messenger.setMockMethodCallHandler(channel, (_) async => online);
      messenger.setMockStreamHandler(changes,
          MockStreamHandler.inline(onListen: (_, sink) {
        events = sink;
        sink.success(false);
      }));
      SharedPreferences.setMockInitialValues({
        'token': 'test-token',
        'user_id': '7',
        'weight': 65.0,
        'favoriteRoutes.account-7': [jsonEncode(route().toJson())],
      });
      final posts = <Map<String, dynamic>>[];
      final requests = <String>[];
      Future<void> tap(String label) async {
        final target = find.text(label).last;
        await tester.ensureVisible(target);
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      await http.runWithClient(() async {
        final auth = AuthService();
        await auth.initialized;
        await tester.pumpWidget(MultiProvider(
          providers: [
            ChangeNotifierProvider.value(value: auth),
            ChangeNotifierProvider(create: (_) => ThemeService()),
            ChangeNotifierProvider(create: (_) => UnitPreferences()),
            ChangeNotifierProvider(create: (_) => FavoriteRoutesProvider(auth)),
          ],
          child: const PendingActivitySync(child: KaripaApp()),
        ));
        await tester.pumpAndSettle();
        await expectLater(
            ApiService.generateRoutes(
              activity: 'walking',
              targetDistanceKm: 2,
              preferences: const {},
              latitude: 14,
              longitude: 121,
            ),
            throwsA(predicate((e) => e.toString().contains("You're offline"))));
        final navigator =
            tester.state<NavigatorState>(find.byType(Navigator).first);
        if (planned) {
          navigator.pushNamed('/favorites');
          await tester.pumpAndSettle();
          await tap('View route');
          await tap('Start This Route');
          await tap('START ACTIVITY');
        } else {
          navigator.pushNamed('/active_tracking',
              arguments: {'activity': 'walking', 'recordingMode': mode});
          await tester.pumpAndSettle();
          await tap('Start');
        }
        expect(gps.starts, 1);
        requests.clear();
        gps.fix(0);
        gps.fix(1);
        await tester.pump();
        await tap('Pause');
        await tap('Resume');
        await tap('Finish & review');
        expect(requests, isEmpty);
        await tap('Finish & review');
        expect(gps.stops, 1);
        final store = ActiveRecordingDraftStore(auth.recordingOwner);
        final draft = (await store.load())!;
        expect(draft.completedAtUtc, isNotNull);
        await tap('Save activity');
        expect(find.textContaining('Saved offline'), findsOneWidget);
        expect(await store.load(), isNull);
        final payload = (await queue.load(auth.recordingOwner)).single;
        expect(payload['idempotencyKey'], draft.idempotencyKey);
        expect(payload['gpsData'], hasLength(2));
        expect(payload['distanceMeters'], greaterThan(0));
        expect(payload['routeData']?['geometry'],
            planned ? route().toJson()['geometry'] : null);
        expect(payload['recordingMode'], mode);
        expect(payload.containsKey('calorieMethodVersion'), isTrue);
        expect(payload['timePerKm'], isEmpty);
        expect(await queue.load('account-8'), isEmpty);
        expect(posts, isEmpty);
        await tap('View Activity History');
        expect(find.text('Pending sync'), findsOneWidget);
        online = true;
        events.success(true);
        await tester.pumpAndSettle();
        expect(posts, [payload]);
        expect(await queue.load(auth.recordingOwner), isEmpty);
        expect(find.text('Pending sync'), findsNothing);
        await ApiService.syncPendingActivities();
        expect(posts, hasLength(1));
        await tester.pumpWidget(const SizedBox.shrink());
        auth.dispose();
      },
          () => MockClient((request) async {
                requests.add(request.url.path);
                if (request.url.host == 'tile.openstreetmap.org') {
                  throw http.ClientException('Offline');
                }
                expect(online, isTrue);
                if (request.url.path.endsWith('/health')) {
                  return http.Response(
                      '{"status":"ok","service":"karipa-backend"}', 200);
                }
                if (request.url.path.endsWith('/tunnel')) {
                  return http.Response(
                      '{"success":true,"url":"https://fixture.trycloudflare.com"}',
                      200);
                }
                expect(request.url.path, '/api/activities');
                if (request.method == 'POST') {
                  posts.add(jsonDecode(request.body) as Map<String, dynamic>);
                  return http.Response(
                      '{"success":true,"activity":{"id":"1"}}', 201);
                }
                return http.Response('{"success":true,"activities":[]}', 200);
              }));
    });
  }
}
