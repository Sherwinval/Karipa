import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:karipa/screens/active_tracking_screen.dart';
import 'package:karipa/services/active_recording_draft_store.dart';
import 'package:karipa/services/recording_notification_service.dart';
import 'package:karipa/services/route_progress_tracker.dart';
import 'package:karipa/services/unit_preferences.dart';
import 'package:karipa/theme/app_theme.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'workout_gps_fixture.dart';

const _channel = MethodChannel('karipa/workout');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('planned and free notifications include live context and Android flags',
      () async {
    SharedPreferences.setMockInitialValues({});
    final units = UnitPreferences();
    addTearDown(units.dispose);
    await units.initialized;

    const planned = RecordingNotificationStats(
      activity: 'running',
      freeRecording: false,
      paused: false,
      distanceMeters: 1400,
      elapsed: '09:42',
      paceOrSpeed: '06:56 /km',
      routeName: 'Riverside',
      remainingMeters: 3600,
      turn: RouteTurn(LatLng(0, 0), 80, 90, 90),
    );
    const free = RecordingNotificationStats(
      activity: 'cycling',
      freeRecording: true,
      paused: false,
      distanceMeters: 6400,
      elapsed: '18:10',
      paceOrSpeed: '21.1 km/h',
    );
    for (final stats in [planned, free]) {
      expect(stats.notification(units), containsPair('ongoing', true));
      expect(stats.notification(units), containsPair('noClear', true));
      expect(stats.notification(units), containsPair('autoCancel', false));
      expect(stats.notification(units), containsPair('onlyAlertOnce', true));
      expect(stats.notification(units),
          containsPair('channelId', 'karipa_active_recording'));
    }
    expect(
        planned.notification(units)['title'], 'Karipa • Running • Riverside');
    expect(planned.notification(units)['body'],
        '1.4 km done • 3.6 km left • 09:42 • Turn right in 80 m');
    expect(
        free.notification(units)['title'], 'Karipa • Cycling • Free Recording');
    expect(free.notification(units)['body'], '6.40 km • 18:10 • 21.1 km/h');

    await units.setSystem(UnitSystem.imperial);
    expect(planned.notification(units)['body'],
        '0.9 mi done • 2.2 mi left • 09:42 • Turn right in 262 ft');
    const paused = RecordingNotificationStats(
      activity: 'running',
      freeRecording: false,
      paused: true,
      distanceMeters: 1400,
      elapsed: '09:42',
      paceOrSpeed: '11:09 /mi',
      remainingMeters: 3600,
      offRoute: true,
    );
    expect(paused.notification(units)['title'], 'Karipa • Running • Paused');
    expect(paused.notification(units)['body'],
        'Paused • 0.9 mi done • 2.2 mi left • 09:42');
    expect(paused.notification(units)['action'], 'resume');
    expect(
      RecordingNotificationStats(
        activity: 'cycling',
        freeRecording: true,
        paused: false,
        distanceMeters: 6400,
        elapsed: '18:10',
        paceOrSpeed: units.formatSpeed(21.1),
      ).notification(units)['body'],
      '3.98 mi • 18:10 • 13.1 mph',
    );
  });

  test('route changes publish immediately and distance refreshes at 25 m',
      () async {
    SharedPreferences.setMockInitialValues({});
    final units = UnitPreferences();
    addTearDown(units.dispose);
    await units.initialized;
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    final calls = <MethodCall>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
        _channel, (call) async => calls.add(call));
    final service = RecordingNotificationService(
      units: units,
      onPauseChanged: (_) {},
      onOpen: () {},
      onStop: () {},
    );
    addTearDown(() {
      service.stop();
      messenger.setMockMethodCallHandler(_channel, null);
      debugDefaultTargetPlatformOverride = null;
    });

    RecordingNotificationStats stats(double distance,
            {bool offRoute = false, RouteTurn? turn}) =>
        RecordingNotificationStats(
          activity: 'walking',
          freeRecording: false,
          paused: false,
          distanceMeters: distance,
          elapsed: '00:30',
          paceOrSpeed: '06:00 /km',
          offRoute: offRoute,
          turn: turn,
        );

    service.start(stats(100));
    service.start(stats(100));
    final session = calls.single.arguments['session'];
    expect(calls.single.arguments['title'], 'Karipa • Walking • Planned Route');
    expect(calls.single.arguments['body'], endsWith('On route'));
    service.update(stats(124));
    expect(calls, hasLength(1));
    service.update(stats(125));
    expect(calls.last.method, 'update');
    service.update(stats(125, offRoute: true));
    expect(calls.last.arguments['body'],
        endsWith('Off route — head back toward path'));
    service.update(stats(125, turn: const RouteTurn(LatLng(0, 0), 80, 90, 90)));
    expect(calls.last.arguments['body'], endsWith('Turn right in 80 m'));
    service.update(stats(125, turn: const RouteTurn(LatLng(0, 1), 80, 90, 90)));
    expect(calls, hasLength(5));
    expect(calls.every((call) => call.arguments['session'] == session), isTrue);
  });

  testWidgets(
      'Android actions pause and resume the workout and stop for review',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final gps = WorkoutGpsFixture(tester);
    final store = ActiveRecordingDraftStore('guest');
    final calls = <MethodCall>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    var now = DateTime.now().toUtc();
    Map<String, dynamic>? review;
    String? reviewRoute;
    messenger.setMockMethodCallHandler(
        _channel, (call) async => calls.add(call));
    addTearDown(() {
      messenger.setMockMethodCallHandler(_channel, null);
    });

    await tester.pumpWidget(ChangeNotifierProvider(
      create: (_) => UnitPreferences(),
      child: MaterialApp(
        theme: AppTheme.buildTheme(
            brightness: Brightness.light, useGoogleFonts: false),
        home: ActiveTrackingScreen(
          activity: 'walking',
          recordingMode: 'free_recording',
          now: () => now,
        ),
        onGenerateRoute: (settings) {
          reviewRoute = settings.name;
          review = settings.arguments! as Map<String, dynamic>;
          return MaterialPageRoute<void>(
            builder: (_) => const Scaffold(body: Text('Review Activity')),
          );
        },
      ),
    ));
    expect(calls, isEmpty);
    await tester.tap(find.text('Start'));
    await tester.pumpAndSettle();
    expect(calls.single.method, 'start');
    final session = calls.single.arguments['session'];
    expect(calls.single.arguments['actionLabel'], 'Pause');

    Future<void> action(String name) => messenger.handlePlatformMessage(
          _channel.name,
          const StandardMethodCodec()
              .encodeMethodCall(MethodCall(name, session)),
          (_) {},
        );

    gps.fix(0);
    await tester.pump();
    now = now.add(const Duration(seconds: 10));
    await action('pause');
    await tester.pumpAndSettle();
    expect(calls.last.arguments['actionLabel'], 'Resume');
    expect(calls.last.arguments['body'],
        'Paused • 0.00 km • 00:10 • Free Recording');
    expect(find.text('Resume'), findsOneWidget);
    gps.fix(1);
    now = now.add(const Duration(seconds: 20));
    await tester.pump(const Duration(seconds: 1));
    final paused = (await store.load())!;
    expect(paused.isPaused, isTrue);
    expect(paused.points, hasLength(1));

    await action('resume');
    await tester.pumpAndSettle();
    expect(calls.last.arguments['actionLabel'], 'Pause');
    expect(calls.last.arguments['body'], startsWith('0.00 km • 00:10'));
    expect(find.text('Pause'), findsOneWidget);
    gps.fix(2);
    await tester.pump();

    await action('stop');
    expect(calls.last.method, 'stop');
    await tester.pumpAndSettle();
    expect(gps.stops, 1);
    expect(reviewRoute, '/activity_complete');
    expect(find.text('Review Activity'), findsOneWidget);
    final completed = (await store.load())!;
    expect(completed.completedAtUtc, now);
    expect(completed.points, hasLength(2));
    expect(review!['gpsData'],
        completed.points.map((point) => point.toJson()).toList());
    expect(review!['idempotencyKey'], completed.idempotencyKey);
    expect(calls.where((call) => call.method == 'stop'), hasLength(1));
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));
}
