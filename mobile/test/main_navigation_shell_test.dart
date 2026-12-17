import 'dart:async';
import 'dart:convert';
import 'dart:io' show Directory;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_map/flutter_map.dart' show BuiltInMapCachingProvider;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:karipa/models/activity_model.dart';
import 'package:karipa/screens/activity_details_screen.dart';
import 'package:karipa/screens/main_navigation_shell.dart';
import 'package:karipa/screens/profile_screen.dart';
import 'package:karipa/services/auth_service.dart';
import 'package:karipa/services/favorite_routes_provider.dart';
import 'package:karipa/services/theme_service.dart';
import 'package:karipa/services/unit_preferences.dart';
import 'package:karipa/theme/app_theme.dart';
import 'package:karipa/widgets/karipa_logo.dart';
import 'package:karipa/widgets/main_navigation_bar.dart';
import 'package:karipa/widgets/home/home_recent_activity_row.dart';
import 'package:karipa/widgets/map/route_map_attribution.dart';
import 'package:karipa/widgets/route_map_widget.dart';

part 'main_navigation_shell_fixture.dart';

Future<void> _tab(WidgetTester tester, int index) async {
  final labels = ['Home', 'Leaderboard', 'History', 'Profile'];
  await tester.tap(find.descendant(
      of: find.byType(MainNavigationBar), matching: find.text(labels[index])));
  await tester.pumpAndSettle();
  expect(find.byType(MainNavigationBar), findsOneWidget);
  expect(
      tester
          .widget<MainNavigationBar>(find.byType(MainNavigationBar))
          .currentIndex,
      index);
}

Finder _glass() => find
    .descendant(
        of: find.byType(MainNavigationBar), matching: find.byType(ClipRRect))
    .first;

void main() {
  late BuiltInMapCachingProvider tileCache;
  setUpAll(() {
    tileCache = BuiltInMapCachingProvider.getOrCreateInstance(
      cacheDirectory: Directory('build/workout-shell-test-cache').absolute.path,
      maxCacheSize: null,
      readOnly: true,
    );
  });
  tearDownAll(() => tileCache.destroy());

  testWidgets('Theme toggle swaps the Home wordmark within the pinned lockup',
      (tester) async {
    await _mount(tester, _Fixture(), guest: true, width: 320, scale: 2,
        run: () async {
      final logo = find.byType(KaripaLogo);
      final artwork = find.descendant(of: logo, matching: find.byType(Image));
      List<String> assets() => tester
          .widgetList<Image>(artwork)
          .map((image) => (image.image as AssetImage).assetName)
          .toList();
      final bounds = tester.getRect(logo);
      final symbolBounds = tester.getRect(artwork.first);
      expect(assets(), [KaripaLogo.symbolAsset, KaripaLogo.lightWordmarkAsset]);

      await _tab(tester, 3);
      final toggle = find.byType(SwitchListTile);
      await Scrollable.ensureVisible(tester.element(toggle), alignment: 0.25);
      await tester.pumpAndSettle();
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      await _tab(tester, 0);

      expect(assets(), [KaripaLogo.symbolAsset, KaripaLogo.darkWordmarkAsset]);
      expect(tester.getRect(logo), bounds);
      expect(tester.getRect(artwork.first), symbolBounds);
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('Home keeps its complete lockup pinned while scrolling',
      (tester) async {
    await _mount(tester, _Fixture(), guest: true, height: 640, scale: 2,
        run: () async {
      final header = find.byType(AppBar);
      final logo =
          find.descendant(of: header, matching: find.byType(KaripaLogo));
      final bounds = tester.getRect(logo);
      final artwork = find.descendant(of: logo, matching: find.byType(Image));
      expect(artwork, findsNWidgets(2));
      for (var index = 0; index < 2; index++) {
        final image = tester.getRect(artwork.at(index));
        expect(image.top, greaterThanOrEqualTo(bounds.top));
        expect(image.bottom, lessThanOrEqualTo(bounds.bottom));
      }
      final home = find.byKey(const ValueKey('home-scroll'));
      await tester.drag(home, const Offset(0, -180));
      await tester.pumpAndSettle();
      final scroll =
          find.descendant(of: home, matching: find.byType(Scrollable));
      expect(tester.state<ScrollableState>(scroll).position.pixels,
          greaterThan(0));
      expect(tester.getRect(logo), bounds);
      expect(find.byTooltip('Open profile').hitTestable(), findsOneWidget);
    });
  });

  testWidgets('glass overlays History while the last journal entry clears it',
      (tester) async {
    final activities = List.generate(
        12,
        (index) => {
              'id': 'record-$index',
              'activityType': index == 11 ? 'cycling' : 'walking',
              'distanceKm': 1.5,
              'durationSeconds': 900,
              'startedAt': DateTime.utc(2026, 11, 27 - index).toIso8601String(),
              'completedAt':
                  DateTime.utc(2026, 11, 27 - index, 1).toIso8601String(),
            });
    await _mount(tester, _Fixture(),
        respond: (_) async => http.Response(
            jsonEncode({'success': true, 'activities': activities}), 200),
        run: () async {
          await _tab(tester, 2);
          final glass = _glass();
          expect(
              find.descendant(of: glass, matching: find.byType(BackdropFilter)),
              findsOneWidget);
          final scrollable = find.descendant(
              of: find.byType(ListView), matching: find.byType(Scrollable));
          expect(tester.getRect(scrollable).bottom,
              greaterThan(tester.getRect(glass).top));
          final last = find.text('Cycling');
          await tester.scrollUntilVisible(last, 340, scrollable: scrollable);
          final position = tester.state<ScrollableState>(scrollable).position;
          position.jumpTo(position.maxScrollExtent);
          await tester.pumpAndSettle();
          final entry = find.byKey(const ValueKey('history-entry-record-11'));
          expect(tester.getRect(entry).bottom,
              lessThanOrEqualTo(tester.getRect(glass).top));
          expect(last.hitTestable(), findsOneWidget);
        });
  });

  testWidgets('Home opens the planned workout and preserves map and actions',
      (tester) async {
    final route = {
      'id': 'lap',
      'name': 'Near A. Burgos Street Loop B with an extended approach',
      'distanceKm': 49.7,
      'absoluteDistanceDeviationKm': 0.3,
      'percentageDistanceDeviation': 0.6,
      'geometry': {
        'coordinates': [
          [121.17, 13.94],
          [121.18, 13.95]
        ]
      },
    };
    final activities = [
      {
        'id': 'ride',
        'activityType': 'cycling',
        'recordingMode': 'plan_route',
        'startedAt': '2026-12-14T11:13:00',
        'completedAt': '2026-12-14T11:13:15',
        'distanceKm': 0,
        'durationSeconds': 15,
        'targetDistanceKm': 50,
        'routeData': route,
      }
    ];
    final requests = <String>[];
    await _mount(tester, _Fixture(), width: 320, scale: 2, favorites: true,
        respond: (request) async {
      final path = request.url.path;
      if (path.endsWith('/routes')) {
        if (request.method == 'POST') {
          requests.add('save route');
          return http.Response(
              jsonEncode({'success': true, 'route': route}), 201);
        }
        return http.Response('{"success":true,"routes":[]}', 200);
      }
      if (request.method == 'DELETE' && path.endsWith('/activities/ride')) {
        requests.add('delete activity');
        activities.clear();
        return http.Response('{"success":true}', 200);
      }
      return http.Response(
          jsonEncode({'success': true, 'activities': activities}), 200);
    }, run: () async {
      final row = find.byType(HomeRecentActivityRow);
      await Scrollable.ensureVisible(tester.element(row), alignment: 0.2);
      await tester.pumpAndSettle();
      await tester.tap(row);
      await tester.pumpAndSettle();
      expect(find.text('Cycling workout'), findsOneWidget);
      expect(find.text(route['name']! as String), findsOneWidget);
      expect(find.byType(MainNavigationBar), findsNothing);
      final map = tester.widget<RouteMapWidget>(find.byType(RouteMapWidget));
      expect(map.interactive, isTrue);
      expect(map.routePoints, hasLength(2));
      expect(map.trackedPoints, isNull);
      expect(find.byType(RouteMapAttribution), findsOneWidget);
      expect(find.text('No GPS track was recorded.'), findsOneWidget);
      expect(find.text('0.00 km'), findsOneWidget);
      expect(find.text('49.70 km'), findsOneWidget);
      expect(find.text('50.00 km'), findsOneWidget);
      expect(find.text('0.30 km (0.6%)'), findsOneWidget);
      final calorieInfo = find.text('About calorie estimates');
      await tester.ensureVisible(calorieInfo);
      await tester.tap(calorieInfo);
      await tester.pumpAndSettle();
      expect(find.textContaining('No calorie estimate is available'),
          findsOneWidget);
      expect(find.text('0 verified coordinate checkpoints recorded'),
          findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.byTooltip('Save route'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Remove from saved routes'), findsOneWidget);
      await tester.tap(find.byTooltip('Delete activity'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(requests, ['save route']);
      await tester.tap(find.byTooltip('Delete activity'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ElevatedButton, 'Delete'));
      await tester.pumpAndSettle();
      expect(requests, ['save route', 'delete activity']);
      expect(find.byType(ActivityDetailsScreen), findsNothing);
      expect(find.byType(MainNavigationBar), findsOneWidget);
    });
  });

  for (final (width, height, scale, dark) in [
    (390.0, 844.0, 1.0, false),
    (320.0, 900.0, 2.0, true),
  ]) {
    testWidgets(
        'history groups workouts and opens their details at $width / $scale',
        (tester) async {
      Map<String, Object?> record(
        String id,
        String type,
        DateTime start,
        DateTime end, {
        bool free = false,
        double distance = 1.5,
        int seconds = 900,
      }) =>
          {
            'id': id,
            'activityType': type,
            'recordingMode': free ? 'free_recording' : 'plan_route',
            'startedAt': start.toIso8601String(),
            'completedAt': end.toIso8601String(),
            'distanceKm': distance,
            'durationSeconds': seconds,
            'totalElapsedSeconds': seconds + 15,
            'averagePaceMinPerKm': type == 'running' ? 6 : null,
            'calories': type == 'running' ? 90 : null,
            if (type == 'running')
              'gpsData': [
                {'latitude': 13.94, 'longitude': 121.17},
                {'latitude': 13.95, 'longitude': 121.18},
              ],
          };
      final activities = [
        record('walk', 'walking', DateTime(2026, 12, 13, 13),
            DateTime(2026, 12, 13, 13, 15)),
        record('jog', 'jogging', DateTime(2026, 12, 13, 23, 58),
            DateTime(2026, 12, 14, 0, 13),
            free: true),
        record('bike', 'cycling', DateTime(2026, 12, 14, 11, 13),
            DateTime(2026, 12, 14, 11, 14),
            distance: 0, seconds: 30),
        record('run', 'running', DateTime(2026, 12, 14, 7, 30),
            DateTime(2026, 12, 14, 7, 45),
            free: true, distance: scale == 2 ? 123456.78 : 2.5),
        if (scale == 2)
          record('pending-long', 'long distance morning walking session',
              DateTime(2026, 12, 12, 7, 30), DateTime(2026, 12, 12, 7, 45)),
      ];
      await _mount(tester, _Fixture(),
          width: width,
          height: height,
          scale: scale,
          dark: dark,
          respond: (_) async => http.Response(
              jsonEncode({'success': true, 'activities': activities}), 200),
          run: () async {
            await _tab(tester, 2);
            final today = find.text('December 14, 2026');
            final bike = find.byKey(const ValueKey('history-entry-bike'));
            final run = find.byKey(const ValueKey('history-entry-run'));
            final jog = find.byKey(const ValueKey('history-entry-jog'));
            final walk = find.byKey(const ValueKey('history-entry-walk'));
            expect(today, findsOneWidget);
            expect(find.byType(Card), findsNothing);
            expect(tester.getBottomLeft(today).dy,
                lessThan(tester.getTopLeft(bike).dy));
            final cyclingTime =
                DateFormat.jm().format(DateTime(2026, 12, 14, 11, 13));
            expect(find.text('Plan a Route · $cyclingTime'), findsOneWidget);
            final distance =
                find.descendant(of: bike, matching: find.text('0.00 km'));
            expect(distance, findsOneWidget);
            expect(
                find.descendant(of: bike, matching: find.text('Unavailable')),
                findsOneWidget);
            expect(find.text('Est. gross calories'), findsNothing);
            expect(find.textContaining('Total elapsed'), findsNothing);
            await Scrollable.ensureVisible(tester.element(distance),
                alignment: 0.35);
            await tester.pumpAndSettle();
            expect(distance.hitTestable(), findsOneWidget);
            await tester.tap(distance);
            await tester.pumpAndSettle();
            expect(find.byType(ActivityDetailsScreen), findsOneWidget);
            final calories = find.text('Est. gross calories');
            await tester.ensureVisible(calories);
            expect(
                tester
                    .renderObject<RenderParagraph>(calories)
                    .didExceedMaxLines,
                isFalse);
            expect(find.text('Total elapsed'), findsOneWidget);
            expect(find.text('00:45'), findsOneWidget);
            expect(tester.takeException(), isNull);
            await tester.pageBack();
            await tester.pumpAndSettle();
            await tester.scrollUntilVisible(run, 120);
            expect(find.text(scale == 2 ? '123456.78 km' : '2.50 km'),
                findsOneWidget);
            expect(find.text('06:00 /km'), findsOneWidget);
            if (scale == 1) {
              final runName =
                  find.descendant(of: run, matching: find.text('Running'));
              await Scrollable.ensureVisible(tester.element(runName),
                  alignment: 0.25);
              await tester.pumpAndSettle();
              await tester.tap(runName);
              await tester.pumpAndSettle();
              expect(find.text('Running workout'), findsOneWidget);
              expect(find.text('Free Recording'), findsOneWidget);
              expect(find.text('Recorded track'), findsOneWidget);
              expect(find.text('Planned route'), findsNothing);
              final map =
                  tester.widget<RouteMapWidget>(find.byType(RouteMapWidget));
              expect(map.routePoints, isEmpty);
              expect(map.trackedPoints, hasLength(2));
              expect(find.text('90 kcal'), findsOneWidget);
              expect(find.text('Provisional'), findsOneWidget);
              expect(find.text('Target distance'), findsNothing);
              expect(find.text('2 verified coordinate checkpoints recorded'),
                  findsOneWidget);
              await tester.pageBack();
              await tester.pumpAndSettle();
            }
            await tester.scrollUntilVisible(jog, 120);
            final joggingTime =
                DateFormat.jm().format(DateTime(2026, 12, 13, 23, 58));
            expect(find.text('Free Recording · Dec 13 · $joggingTime'),
                findsOneWidget);
            await tester.scrollUntilVisible(walk, 120);
            expect(find.text('December 13, 2026'), findsOneWidget);
            expect(find.text('Walking'), findsOneWidget);
            if (scale == 2) {
              final longName =
                  find.text('Long distance morning walking session');
              await tester.scrollUntilVisible(longName, 120);
              expect(
                  tester
                      .renderObject<RenderParagraph>(longName)
                      .didExceedMaxLines,
                  isFalse);
              expect(find.text('Pending sync'), findsOneWidget);
            }
            expect(tester.takeException(), isNull);
          });
    });
  }

  testWidgets(
      'history loading, error and empty states retain retry and start actions',
      (tester) async {
    final fixture = _Fixture();
    final pending = Completer<http.Response>();
    await _mount(tester, fixture, settle: false, respond: (request) async {
      if (request.url.path.endsWith('/activities') && fixture.activities <= 2) {
        return pending.future;
      }
      return http.Response('{"success":true,"activities":[]}', 200);
    }, run: () async {
      await tester.tap(find.text('History'));
      await tester.pump();
      expect(
          find.byWidgetPredicate((widget) =>
              widget is CircularProgressIndicator &&
              widget.semanticsLabel == 'Loading activity history'),
          findsOneWidget);
      pending.complete(http.Response('{"message":"History unavailable"}', 503));
      await tester.pumpAndSettle();
      expect(find.text('Could not load activity history'), findsOneWidget);
      await tester.tap(find.text('Try Again'));
      await tester.pumpAndSettle();
      expect(find.text('No Activities Found'), findsOneWidget);
      await tester.tap(find.text('Start an Activity'));
      await tester.pumpAndSettle();
      expect(find.text('/activity_selection'), findsOneWidget);
    });
  });

  testWidgets('high-contrast glass keeps its targets and intercepts taps',
      (tester) async {
    var bodyTaps = 0;
    int? selected;
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.buildTheme(useGoogleFonts: false),
      builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(highContrast: true),
          child: child!),
      home: Scaffold(
        extendBody: true,
        body: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => bodyTaps++,
            child: const SizedBox.expand()),
        bottomNavigationBar: MainNavigationBar(
            currentIndex: 0, onTap: (index) => selected = index),
      ),
    ));
    expect(find.byType(BackdropFilter), findsNothing);
    final glass = tester.getRect(_glass());
    await tester.tapAt(Offset(glass.left + 2, glass.center.dy));
    expect(bodyTaps, 0);
    await tester.tap(find.text('History'));
    expect(selected, 2);
    expect(bodyTaps, 0);
    await tester.tapAt(const Offset(100, 100));
    expect(bodyTaps, 1);
  });

  testWidgets('loading and failures keep the shared bar available',
      (tester) async {
    final fixture = _Fixture();
    final pending = Completer<http.Response>();
    await _mount(tester, fixture, settle: false, respond: (request) async {
      if (request.url.path.endsWith('/activities')) return pending.future;
      return http.Response('{"message":"Access restricted"}', 403);
    }, run: () async {
      expect(find.byType(MainNavigationBar), findsOneWidget);
      await _tab(tester, 1);
      expect(find.text('Could not load the leaderboard'), findsOneWidget);
      await _tab(tester, 0);
      expect(fixture.activities, 1);
      pending.complete(http.Response('{"message":"History unavailable"}', 503));
      await tester.pumpAndSettle();
      await _tab(tester, 2);
      expect(find.text('Try Again'), findsOneWidget);
      await _tab(tester, 0);
      expect(fixture.navigator.currentState!.canPop(), false);
    });
  });

  testWidgets(
      'populated History retains detail arguments and refreshes on return',
      (tester) async {
    final fixture = _Fixture();
    await _mount(tester, fixture,
        respond: (_) async => http.Response(
            '{"success":true,"activities":[{"id":"walk","activityType":"walking","distanceKm":1.5,"durationSeconds":900,"startedAt":"2026-11-27T08:00:00Z","calories":null}]}',
            200),
        run: () async {
          await _tab(tester, 2);
          final before = fixture.activities;
          await tester.tap(find.text('Walking'));
          await tester.pumpAndSettle();
          expect(find.byType(MainNavigationBar), findsNothing);
          expect(
              tester
                  .widget<ActivityDetailsScreen>(
                      find.byType(ActivityDetailsScreen))
                  .activity
                  .id,
              'walk');
          fixture.navigator.currentState!.pop(true);
          await tester.pumpAndSettle();
          expect(fixture.activities, before + 1);
          expect(
              tester
                  .widget<MainNavigationBar>(find.byType(MainNavigationBar))
                  .currentIndex,
              2);
          expect(tester.takeException(), isNull);
        });
  });

  testWidgets('one bar and one root route across repeated tab switches',
      (tester) async {
    final fixture = _Fixture();
    await _mount(tester, fixture, run: () async {
      expect(fixture.activities, 1);
      expect(fixture.profiles, 0);
      expect(fixture.leaderboard, 0);
      final barState = tester.element(find.byType(MainNavigationBar));
      for (var pass = 0; pass < 2; pass++) {
        for (final index in [1, 0, 2, 0, 3, 0]) {
          await _tab(tester, index);
          expect(
              tester.element(find.byType(MainNavigationBar)), same(barState));
          expect(find.byType(Scaffold), findsOneWidget);
          expect(find.byTooltip('Back'), findsNothing);
          expect(fixture.navigator.currentState!.canPop(), false);
        }
      }
      expect(fixture.routes.pushes, 1);
      final requests = fixture.activities;
      await _tab(tester, 0);
      expect(fixture.activities, requests);
      expect(fixture.routes.pushes, 1);
      await tester.tap(find.byTooltip('Open profile'));
      await tester.pumpAndSettle();
      expect(
          tester
              .widget<MainNavigationBar>(find.byType(MainNavigationBar))
              .currentIndex,
          3);
      await _tab(tester, 0);
      await tester.ensureVisible(find.text('View all'));
      await tester.tap(find.text('View all'));
      await tester.pumpAndSettle();
      expect(
          tester
              .widget<MainNavigationBar>(find.byType(MainNavigationBar))
              .currentIndex,
          2);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(
          tester
              .widget<MainNavigationBar>(find.byType(MainNavigationBar))
              .currentIndex,
          0);
      expect(fixture.routes.pushes, 1);
    });
  });

  testWidgets('Profile drafts survive switching and inactive polling pauses',
      (tester) async {
    final fixture = _Fixture();
    await _mount(tester, fixture, run: () async {
      await _tab(tester, 3);
      await tester.ensureVisible(find.text('Edit'));
      await tester.tap(find.text('Edit'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField).first, '181');
      final state = tester.state(find.byType(ProfileScreen));
      await _tab(tester, 0);
      final requests = fixture.profiles;
      await tester.pump(const Duration(seconds: 15));
      expect(fixture.profiles, requests);
      await _tab(tester, 3);
      expect(tester.state(find.byType(ProfileScreen)), same(state));
      expect(
          tester
              .widget<TextFormField>(find.byType(TextFormField).first)
              .controller!
              .text,
          '181');
      await tester.ensureVisible(find.text('Imperial'));
      await tester.tap(find.text('Imperial'));
      await tester.pumpAndSettle();
      expect(
          tester
              .widget<TextFormField>(find.byType(TextFormField).first)
              .controller!
              .text,
          '5.94');
      await tester.ensureVisible(find.text('Dark mode'));
      await tester.tap(find.text('Dark mode'));
      await tester.pumpAndSettle();
      expect(
          Theme.of(tester.element(find.byType(MainNavigationBar))).brightness,
          Brightness.dark);
      await _tab(tester, 0);
      await _tab(tester, 3);
      expect(
          tester
              .widget<TextFormField>(find.byType(TextFormField).first)
              .controller!
              .text,
          '5.94');
      await tester.ensureVisible(find.text('Cancel'));
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      final beforePoll = fixture.profiles;
      await tester.pump(AuthService.profileSyncInterval);
      await tester.pumpAndSettle();
      expect(fixture.profiles, beforePoll + 1);
    });
  });

  for (final (width, scale) in [(320.0, 2.0), (390.0, 1.0)]) {
    testWidgets(
        'Profile keeps open sections and scroll position when toggled at $width',
        (tester) async {
      final fixture = _Fixture();
      await _mount(tester, fixture, width: width, scale: scale, run: () async {
        await _tab(tester, 3);
        final profile = find.byType(ProfileScreen);
        final bar = find.byType(MainNavigationBar);
        final state = tester.state(profile);
        final scrollable = find.descendant(
          of: profile,
          matching: find.byType(Scrollable),
        );
        ScrollPosition scroll() =>
            tester.state<ScrollableState>(scrollable).position;
        final toggle = find.byType(SwitchListTile);
        final signOut = find.widgetWithText(OutlinedButton, 'Sign Out');
        for (final label in [
          'How measurements are used',
          'About display units'
        ]) {
          final row = find.text(label);
          await Scrollable.ensureVisible(tester.element(row), alignment: 0.25);
          await tester.pumpAndSettle();
          await tester.tap(row);
          await tester.pumpAndSettle();
        }
        await Scrollable.ensureVisible(tester.element(toggle), alignment: 0.35);
        await tester.pumpAndSettle();

        List<Rect> layout() => [
              for (final finder in [
                find.byType(AppBar),
                find.byTooltip('Change profile photo'),
                find.text('Alex Long Family Name'),
                find.text('Edit name'),
                find.text('Body measurements'),
                find.text('Edit'),
                find.text('176 cm'),
                find.text('72 kg'),
                find.textContaining('published MET examples'),
                find.byType(SegmentedButton<UnitSystem>),
                find.textContaining('Imperial height'),
                toggle,
                find.text('Activity History'),
                signOut,
                bar,
              ])
                tester.getRect(finder),
            ];

        expect(toggle.hitTestable(), findsOneWidget);
        final lightLayout = layout();
        final offset = scroll().pixels;
        final extent = scroll().maxScrollExtent;
        for (final brightness in [Brightness.dark, Brightness.light]) {
          await tester.tap(toggle);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 80));
          expect(layout(), lightLayout);
          await tester.pumpAndSettle();
          expect(Theme.of(tester.element(profile)).brightness, brightness);
          expect(tester.state(profile), same(state));
          expect(scroll().pixels, offset);
          expect(scroll().maxScrollExtent, extent);
          expect(layout(), lightLayout);
          scroll().jumpTo(extent);
          await tester.pumpAndSettle();
          expect(tester.getRect(signOut).bottom,
              lessThan(tester.getRect(bar).top));
          expect(signOut.hitTestable(), findsOneWidget);
          scroll().jumpTo(offset);
          await tester.pumpAndSettle();
        }
        expect(tester.takeException(), isNull);
      });
    });
  }

  testWidgets('nested routes hide the bar and return to the selected tab',
      (tester) async {
    final fixture = _Fixture();
    await _mount(tester, fixture, run: () async {
      await _tab(tester, 2);
      fixture.navigator.currentState!.pushNamed('/activity_details');
      await tester.pumpAndSettle();
      expect(find.byType(MainNavigationBar), findsNothing);
      fixture.navigator.currentState!.pop(true);
      await tester.pumpAndSettle();
      expect(
          tester
              .widget<MainNavigationBar>(find.byType(MainNavigationBar))
              .currentIndex,
          2);
      await _tab(tester, 3);
      await tester.ensureVisible(find.text('Sign Out'));
      await tester.tap(find.text('Sign Out'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Log Out'));
      await tester.pumpAndSettle();
      expect(find.byType(MainNavigationShell), findsNothing);
      expect(fixture.navigator.currentState!.canPop(), false);
      expect(find.text('/login'), findsOneWidget);
    });
  });

  for (final (width, height, scale) in [
    (320.0, 640.0, 2.0),
    (390.0, 844.0, 1.0),
    (640.0, 360.0, 2.0)
  ]) {
    testWidgets('guest shell fits $width x $height at $scale', (tester) async {
      final fixture = _Fixture();
      await _mount(tester, fixture,
          guest: true,
          width: width,
          height: height,
          scale: scale, run: () async {
        for (final index in [1, 2, 3, 0]) {
          await _tab(tester, index);
          expect(
              tester.getRect(_glass()).bottom, lessThanOrEqualTo(height - 24));
          final targets =
              find.descendant(of: _glass(), matching: find.byType(InkWell));
          expect(targets, findsNWidgets(4));
          for (var index = 0; index < 4; index++) {
            expect(tester.getSize(targets.at(index)).shortestSide,
                greaterThanOrEqualTo(48));
          }
          expect(
              find
                  .descendant(
                      of: find.byType(MainNavigationBar),
                      matching: find.text('Home'))
                  .hitTestable(),
              findsOneWidget);
          expect(tester.takeException(), isNull);
        }
        await _tab(tester, 3);
        if (height > 500) {
          tester.view.viewInsets = const FakeViewPadding(bottom: 260);
          addTearDown(tester.view.resetViewInsets);
          await tester.pumpAndSettle();
        }
        await tester.ensureVisible(find.text('Exit Guest Mode'));
        expect(find.text('Exit Guest Mode').hitTestable(), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    });
  }
}
