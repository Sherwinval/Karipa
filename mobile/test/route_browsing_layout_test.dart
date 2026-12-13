import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:karipa/models/route_model.dart';
import 'package:karipa/screens/ready_to_start_screen.dart';
import 'package:karipa/screens/recommended_routes_screen.dart';
import 'package:karipa/screens/route_details_screen.dart';
import 'package:karipa/screens/route_presentation.dart';
import 'package:karipa/services/route_progress_tracker.dart';
import 'package:karipa/services/unit_preferences.dart';
import 'package:karipa/theme/app_theme.dart';
import 'package:karipa/theme/design_tokens.dart';
import 'package:karipa/widgets/map/live_navigation_map.dart';
import 'package:karipa/widgets/route_map_widget.dart';
import 'package:karipa/widgets/routes/route_comparison_banner.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _technicalName = 'Valhalla Generated out-and-back (0.75x)';
const _reasoning = 'Unverified AI description repeated at length. ';
const _notice = 'Street lighting could not be verified.';
final _captureKey = GlobalKey();

void main() {
  late BuiltInMapCachingProvider tileCache;
  setUpAll(() async {
    if (const bool.fromEnvironment('ROUTE_UI_CAPTURE')) {
      // Readable offline review captures; normal tests retain Ahem's wide glyphs.
      for (final pair in [('Manrope', 'arialbd.ttf'), ('Inter', 'arial.ttf')]) {
        final file = File('C:/Windows/Fonts/${pair.$2}');
        if (file.existsSync()) {
          await (FontLoader(pair.$1)
                ..addFont(
                    Future.value(ByteData.sublistView(file.readAsBytesSync()))))
              .load();
        }
      }
      final icons =
          File('build/unit_test_assets/fonts/MaterialIcons-Regular.otf');
      if (icons.existsSync()) {
        await (FontLoader('MaterialIcons')
              ..addFont(
                  Future.value(ByteData.sublistView(icons.readAsBytesSync()))))
            .load();
      }
    }
    tileCache = BuiltInMapCachingProvider.getOrCreateInstance(
      cacheDirectory:
          Directory('build/route-browsing-test-cache').absolute.path,
      maxCacheSize: null,
      readOnly: true,
    );
  });
  tearDownAll(() => tileCache.destroy());

  for (final size in [
    const Size(320, 460),
    const Size(390, 844),
    const Size(640, 320)
  ]) {
    for (final scale in [1.0, 1.5, 2.0]) {
      for (final brightness in Brightness.values) {
        testWidgets('selection flow at $size text $scale ${brightness.name}',
            (tester) async {
          final route = _route({
            'reasoning': _reasoning * 100,
            'overallInsight': _reasoning * 100
          });
          final settings = await _pumpRoutes(tester,
              routes: [route],
              size: size,
              scale: scale,
              brightness: brightness);
          expect(find.text('Running · 4.00 km target'), findsOneWidget);
          expect(find.text('1 route available'), findsOneWidget);
          expect(find.text('AI recommendation'), findsOneWidget);
          expect(find.textContaining('Unverified AI'), findsNothing);
          await _capture(
              tester, 'list-${size.width.toInt()}-$scale-${brightness.name}');
          await tester.scrollUntilVisible(find.text('View route'), 120);
          expect(find.text('Out-and-back Route 1'), findsWidgets);
          expect(find.text('4.10 km · Est. 49 min'), findsOneWidget);
          expect(find.text('0.10 km longer than target'), findsOneWidget);
          expect(find.text('Recommended'), findsOneWidget);
          await tester.scrollUntilVisible(
              find.text('How routes are ranked'), 120);
          await _tap(tester, find.text('How routes are ranked'));
          expect(find.textContaining('AI compares selected preferences'),
              findsOneWidget);
          expect(find.textContaining('Unverified AI'), findsNothing);
          await _tap(tester, find.text('How routes are ranked'));
          await tester.scrollUntilVisible(find.text('View route'), -120);
          await _tap(tester, find.text('View route'));
          expect(settings.single.name, '/route_details');
          final routeArgs =
              Map<String, Object?>.from(settings.single.arguments as Map);
          expect(routeArgs.remove('presentation'), isA<RoutePresentation>());
          expect(routeArgs, {
            'route': route,
            'activity': 'running',
            'currentLocation': _currentLocation,
            'displayName': 'Out-and-back Route 1',
          });
          expect(find.text('Out-and-back Route 1'), findsWidgets);
          expect(find.byType(RouteComparisonBanner), findsNothing);
          expect(find.text('Est. duration'), findsOneWidget);
          expect(find.text('Target 4.00 km · 0.10 km longer'), findsOneWidget);
          final action =
              find.widgetWithText(FilledButton, 'Select Route & Prepare');
          final actionRect = tester.getRect(action);
          expect(actionRect.height, greaterThanOrEqualTo(56));
          expect(actionRect.bottom, lessThanOrEqualTo(size.height - 24));
          expect(action.hitTestable(), findsOneWidget);
          final scroll =
              find.byKey(const PageStorageKey('selected-route-scroll'));
          await tester.drag(scroll, const Offset(0, -250));
          await tester.pumpAndSettle();
          expect(tester.getRect(action), actionRect);
          await tester.ensureVisible(find.text('Route details'));
          await _tap(tester, find.text('Route details'));
          await tester.ensureVisible(
              find.textContaining('Map data does not verify sidewalks'));
          await tester.pumpAndSettle();
          expect(find.text(_technicalName), findsNothing);
          expect(find.textContaining('Original name: $_technicalName'),
              findsOneWidget);
          expect(find.textContaining('Unverified AI'), findsNothing);
          expect(tester.getRect(action), actionRect);
          expect(tester.takeException(), isNull);
          await tester.drag(scroll, const Offset(0, 2000));
          await tester.pumpAndSettle();
          await _capture(tester,
              'details-${size.width.toInt()}-$scale-${brightness.name}');
          await _tap(tester, action);
          expect(settings.last.name, '/ready_to_start');
          expect(settings.last.arguments, {
            'route': route,
            'activity': 'running',
            'currentLocation': _currentLocation,
          });
          await tester.pageBack();
          await tester.pumpAndSettle();
          await tester.pageBack();
          await tester.pumpAndSettle();
          expect(find.text('Recommended Routes'), findsOneWidget);
          expect(tester.takeException(), isNull);
        });
      }
    }
  }

  testWidgets(
      'outside tolerance, fallback, deduplicated notes and imperial units',
      (tester) async {
    const note = 'Loop constraint relaxed to offer alternatives.';
    final routes = List.generate(
        3,
        (index) => _route({
              'id': 'option-$index',
              'name': 'Valhalla Route',
              'distanceKm': 3.0 - index * 0.1,
              'durationSeconds': null,
              'rankingSource': 'deterministic_fallback',
              'isTopRecommendation': index == 0,
              'closeCandidateAvailable': false,
              'preferenceNotice': _notice,
              'generationNote': note,
            }));
    await _pumpRoutes(tester,
        routes: routes, imperial: true, activity: 'cycling');
    expect(find.text('Cycling · 2.49 mi target'), findsOneWidget);
    expect(find.text('Route recommendation'), findsOneWidget);
    expect(find.text('AI recommendation'), findsNothing);
    expect(
        find.text(
            'No routes within your target range. These are the closest available options.'),
        findsOneWidget);
    expect(find.text(_notice), findsOneWidget);
    expect(find.text(note), findsNothing);
    await tester.scrollUntilVisible(find.text('View route').first, 120);
    expect(find.text('1.86 mi · Time estimate unavailable'), findsOneWidget);
    expect(find.text('0.62 mi shorter than target'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('How routes are ranked'), 200);
    await _tap(tester, find.text('How routes are ranked'));
    expect(find.textContaining('Without AI'), findsOneWidget);
    await _tap(tester, find.text('How routes are ranked'));
    await _tap(tester, find.text('Generation details'));
    expect(find.text(note), findsOneWidget);
    expect(find.textContaining('Reason for'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  for (final brightness in Brightness.values) {
    testWidgets(
        'resolved location name follows selection in ${brightness.name}',
        (tester) async {
      const name = 'Near F. Platon Street Loop A';
      final route = _route({
        'name': name,
        'features': {'isLoop': true, 'isClosedLoop': true}
      });
      final visited =
          await _pumpRoutes(tester, routes: [route], brightness: brightness);
      expect(
          tester
              .widget<RouteComparisonBanner>(find.byType(RouteComparisonBanner))
              .name,
          name);
      expect(find.byIcon(Icons.auto_awesome), findsNothing);
      expect(find.text(name), findsNWidgets(2));
      await _capture(tester, 'location-name-${brightness.name}');
      await _tap(tester, find.text('View route'));
      expect(find.text(name), findsOneWidget);
      expect(visited.last.arguments, containsPair('displayName', name));
      expect(tester.takeException(), isNull);
    });

    testWidgets('recommendation stays on flagged route in ${brightness.name}',
        (tester) async {
      final winner = _route({
        'id': 'winner',
        'rank': 1,
        'name': 'Loop route',
        'distanceKm': 4.45,
        'overallInsight': 'The 5.35 km route is closest.',
        'features': {'isLoop': true, 'isClosedLoop': true}
      });
      final closer = _route({
        'id': 'closer',
        'rank': 2,
        'name': 'Loop route',
        'distanceKm': 5.35,
        'isTopRecommendation': false,
        'features': {'isLoop': true, 'isClosedLoop': true}
      });
      await _pumpRoutes(tester,
          routes: [winner, closer],
          targetDistanceKm: 5,
          brightness: brightness);
      final panel = tester
          .widget<RouteComparisonBanner>(find.byType(RouteComparisonBanner));
      expect(panel.name, 'Loop Route 1');
      expect(panel.insight, isNot(contains('closest')));
      expect(panel.insight, contains('0.55 km short'));
      expect(panel.planningTip, contains('longer alternatives'));
      void expectRecommendationColor(Color background) {
        final badge = find.text('Recommended');
        final style = tester.widget<Text>(badge).style!;
        final accent = KaripaGreenAccent.recommendation(background, brightness);
        expect(style.color, accent.foreground);
        expect(
            find.ancestor(
                of: badge,
                matching: find.byWidgetPredicate((widget) =>
                    widget is DecoratedBox &&
                    widget.decoration is BoxDecoration &&
                    (widget.decoration as BoxDecoration).color ==
                        accent.surface)),
            findsOneWidget);
      }

      final firstCardTop =
          tester.getTopLeft(find.byKey(const ValueKey('winner'))).dy;
      expect(
          firstCardTop -
              tester.getBottomLeft(find.byType(RouteComparisonBanner)).dy,
          lessThanOrEqualTo(24));
      // First-preview placement needs readable font metrics, not Ahem's
      // deliberately oversized square glyphs used for overflow stress tests.
      if (const bool.fromEnvironment('ROUTE_UI_CAPTURE')) {
        expect(firstCardTop, lessThan(844 * 0.65));
      }
      await _capture(tester, 'consistent-recommendation-${brightness.name}');
      final winnerCard = find.byKey(const ValueKey('winner'));
      expect(
          find.descendant(of: winnerCard, matching: find.text(panel.insight)),
          findsNothing);
      expect(
          find.descendant(
              of: winnerCard, matching: find.text(panel.planningTip!)),
          findsNothing);
      expect(
          find.descendant(of: winnerCard, matching: find.text('Recommended')),
          findsOneWidget);
      final colors = Theme.of(tester.element(winnerCard)).colorScheme;
      expectRecommendationColor(colors.surfaceContainerLow);
      final closerCard = find.byKey(const ValueKey('closer'));
      await tester.scrollUntilVisible(closerCard, 150);
      expect(
          find.descendant(of: closerCard, matching: find.text('Recommended')),
          findsNothing);
      await _tap(tester,
          find.descendant(of: closerCard, matching: find.text('View route')));
      expect(find.text('Loop Route 2'), findsOneWidget);
      expect(find.text('Recommended'), findsNothing);
      expect(find.text('Why this route'), findsNothing);
      expect(find.text('About this option'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(winnerCard, -150);
      await _tap(tester,
          find.descendant(of: winnerCard, matching: find.text('View route')));
      expect(find.text('Loop Route 1'), findsOneWidget);
      expect(find.text('Recommended'), findsOneWidget);
      expectRecommendationColor(colors.surface);
      expect(find.text('Why this route'), findsOneWidget);
      expect(find.text(panel.insight), findsOneWidget);
      expect(find.text(panel.planningTip!), findsOneWidget);
      expect(find.textContaining('closest'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('conflicting flags stay suppressed when opening details',
      (tester) async {
    final routes = [
      _route({'id': 'a', 'rank': 1, 'name': 'Loop route'}),
      _route({'id': 'b', 'rank': 2, 'name': 'Loop route'}),
    ];
    await _pumpRoutes(tester, routes: routes);
    expect(find.text('Recommendation unavailable. Compare the routes below.'),
        findsOneWidget);
    expect(find.byType(RouteComparisonBanner), findsNothing);
    expect(find.text('Recommended'), findsNothing);
    await _tap(tester, find.text('View route').first);
    expect(find.text('Recommended'), findsNothing);
    expect(find.text('Why this route'), findsNothing);
    expect(find.textContaining('best available'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('multiple routes keep list order, names and original identity',
      (tester) async {
    final routes = [
      _route({
        'id': 'first',
        'rank': 2,
        'isTopRecommendation': false,
        'distanceKm': 3.0
      }),
      _route({'id': 'second', 'rank': 1, 'distanceKm': 4.1}),
      _route({
        'id': 'third',
        'distanceKm': 4.4,
        'name':
            'Riverside and neighborhood trail from the old market to the community park',
        'isTopRecommendation': false
      }),
    ];
    final settings = await _pumpRoutes(tester,
        routes: routes, size: const Size(320, 640), scale: 2);
    expect(find.textContaining('Closest to your target'), findsOneWidget);
    await tester.scrollUntilVisible(find.byKey(const ValueKey('second')), 200);
    final second = find.byKey(const ValueKey('second'));
    await _tap(
        tester, find.descendant(of: second, matching: find.text('View route')));
    expect(find.text('Out-and-back Route 1'), findsWidgets);
    expect((settings.single.arguments as Map)['route'], same(routes[1]));
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text(routes[2].name), 200);
    expect(find.text(routes[2].name), findsOneWidget);
    await _tap(
        tester,
        find.descendant(
            of: find.byKey(const ValueKey('third')),
            matching: find.text('View route')));
    expect(find.text(routes[2].name), findsOneWidget);
    expect(find.text('Route'), findsOneWidget);
    expect(find.text('Select Route & Prepare').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final brightness in Brightness.values) {
    testWidgets(
        'long name and omitted tip at 320px, 200% text, ${brightness.name}',
        (tester) async {
      const name = 'Barangay Seven and the Historic Market Neighborhood Loop';
      final route = _route({
        'name': name,
        'distanceKm': 4.0,
        'features': {'isLoop': true, 'isClosedLoop': true}
      });
      await _pumpRoutes(tester,
          routes: [route],
          size: const Size(320, 640),
          scale: 2,
          brightness: brightness);
      expect(find.text('Planning tip'), findsNothing);
      expect(find.textContaining('only route returned'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('View route'), 150);
      await _tap(tester, find.text('View route'));
      expect(find.text(name), findsOneWidget);
      expect(find.text('Planning tip'), findsNothing);
      expect(find.text('Select Route & Prepare').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  for (final activity in ['walking', 'jogging', 'running', 'cycling']) {
    testWidgets(
        '$activity handles missing metrics, insights and recommendation',
        (tester) async {
      final route = _route({
        'distanceKm': 0,
        'targetDistanceKm': 0,
        'durationSeconds': 0,
        'features': <String, Object?>{},
        'isTopRecommendation': false,
        'overallInsight': null,
        'reasoning': ''
      });
      await _pumpRoutes(tester,
          routes: [route],
          activity: activity,
          size: const Size(320, 640),
          scale: 2);
      expect(find.byType(RouteComparisonBanner), findsNothing);
      await tester.scrollUntilVisible(find.text('View route'), 120);
      expect(find.text('Distance unavailable · Time estimate unavailable'),
          findsOneWidget);
      expect(find.text('Target comparison unavailable'), findsOneWidget);
      expect(find.text('Recommended'), findsNothing);
      await _tap(tester, find.text('View route'));
      expect(find.text('Unavailable'), findsNWidgets(2));
      expect(find.text('Requested target unavailable'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
      'empty results do not invent a tolerance warning or recommendation',
      (tester) async {
    await _pumpRoutes(tester, routes: [], activity: 'walking');
    expect(find.text('0 routes available'), findsOneWidget);
    expect(find.text('View route'), findsNothing);
    expect(find.text('How routes are ranked'), findsNothing);
    expect(find.byType(RouteComparisonBanner), findsNothing);
    expect(find.textContaining('No routes within'), findsNothing);
  });

  test('presentation claims require measured features and actual distances',
      () {
    final units = UnitPreferences();
    final route = _route({
      'distanceKm': 4.001,
      'absoluteDistanceDeviationKm': 0,
      'maximumDistanceDeviationKm': 0.0001
    });
    expect(routeTargetComparison(route, units),
        'Less than 0.01 km longer than target');
    expect(
        routeTradeoff(_route({
          'features': {'retraceRatio': '0.9', 'isLoop': false}
        })),
        isNull);
    expect(
        routeTradeoff(_route({
          'features': {'isLoop': true, 'backtrackingRatio': 0.1}
        })),
        'Some repeated sections');
    expect(
        routeTradeoff(_route({
          'features': {'retraceRatio': double.nan}
        })),
        isNull);
    expect(
        routeShapeLabel(_route({
          'name': 'Custom',
          'features': {'isLoop': false}
        })),
        isNull);
    expect(routeDisplayName(_route({'name': 'Route 99'}), displayNumber: 2),
        'Route 99');
    expect(
        routesOutsideTargetTolerance([
          _route({
            'distanceKm': 3.0,
            'closeCandidateAvailable': false,
          })
        ], 4),
        isTrue);
    expect(
        routesOutsideTargetTolerance([
          _route({
            'distanceKm': 4.0,
            'closeCandidateAvailable': false,
          })
        ], 4),
        isFalse);
    expect(
        routesOutsideTargetTolerance([
          _route({
            'distanceKm': 3.0,
            'closeCandidateAvailable': false,
            'maximumDistanceDeviationKm': null,
          })
        ], 4),
        isFalse);
    for (final usesAi in [true, false]) {
      expect(routeRankingBullets(usesAi), hasLength(3));
      expect(routeRankingBullets(usesAi).join(' ').split(' ').length,
          lessThanOrEqualTo(40));
    }
    units.dispose();
  });

  for (final (width, height, brightness) in [
    (320.0, 690.0, Brightness.light),
    (320.0, 690.0, Brightness.dark),
    (390.0, 844.0, Brightness.light),
    (390.0, 844.0, Brightness.dark),
  ]) {
    testWidgets('planned route preview flow at $width in ${brightness.name}',
        (tester) async {
      final route = _route({
        'name': 'Crossing route',
        'features': {'isLoop': true},
        'geometry': {
          'type': 'LineString',
          'coordinates': [
            [120.978, 14.598],
            [120.982, 14.602],
            [120.978, 14.602],
            [120.982, 14.598],
            [120.978, 14.598],
          ],
        },
      });
      final tile = base64Decode(
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAAEElEQVR4AQEFAPr/AAAAAAAABQABZHiVOAAAAABJRU5ErkJggg==');
      final suffix = '${width.toInt()}-${brightness.name}';
      final fix = _currentLocation.toJson()
        ..['latitude'] = route.coordinates.first.latitude
        ..['longitude'] = route.coordinates.first.longitude;
      await http.runWithClient(() async {
        final visited = await _pumpRoutes(
          tester,
          routes: [route],
          size: Size(width, height),
          brightness: brightness,
          location: Position.fromMap(fix),
        );
        await tester.scrollUntilVisible(find.text('View route'), 44);
        expect(find.byType(RouteMapWidget), findsOneWidget);
        await tester.ensureVisible(find.byType(RouteMapWidget));
        await tester.pumpAndSettle();
        await _capture(tester, 'directional-recommendation-$suffix');
        await _tap(tester, find.text('View route'));
        expect(find.text('Start / Finish'), findsOneWidget);
        expect(find.text('You are here'), findsOneWidget);
        await _capture(tester, 'directional-details-$suffix');
        await _tap(tester, find.text('Preview route'));
        expect(find.text('Full route'), findsOneWidget);
        expect(find.text('Start / Finish'), findsOneWidget);
        expect(visited.map((settings) => settings.name), ['/route_details']);
        await _capture(tester, 'directional-overview-$suffix');
        await _tap(tester, find.byTooltip('Next section'));
        expect(find.textContaining('Section 1 of'), findsOneWidget);
        await _capture(tester, 'directional-section-$suffix');
        await tester.tap(find.byType(CloseButton));
        await tester.pumpAndSettle();
        await _tap(tester, find.text('Select Route & Prepare'));
        expect(find.text('Ready to Start'), findsOneWidget);
        expect(find.text('Planning location available'), findsOneWidget);
        expect(visited.last.name, '/ready_to_start');
        expect(
            tester
                .widget<RouteMapWidget>(find.byType(RouteMapWidget))
                .routePoints,
            same(route.coordinates));
        await tester.ensureVisible(find.byType(RouteMapWidget));
        await tester.pumpAndSettle();
        await _capture(tester, 'directional-ready-$suffix');
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());

        if (const bool.fromEnvironment('ROUTE_UI_CAPTURE')) {
          const fix = LatLng(14.5995, 120.9795);
          final progress = RouteProgressTracker(route.coordinates)..update(fix);
          await tester.pumpWidget(MaterialApp(
            theme: AppTheme.buildTheme(
                brightness: brightness, useGoogleFonts: false),
            home: Scaffold(
              body: Center(
                child: RepaintBoundary(
                  key: _captureKey,
                  child: SizedBox(
                    height: 272,
                    width: width,
                    child: LiveNavigationMap(
                      route: route.coordinates,
                      track: const [],
                      location: fix,
                      heading: 45,
                      accuracy: 8,
                      progress: progress,
                    ),
                  ),
                ),
              ),
            ),
          ));
          await tester.pumpAndSettle();
          await _capture(tester, 'directional-live-$suffix');
          await tester.pumpWidget(const SizedBox.shrink());
        }
      },
          () => MockClient((request) async {
                var bytes = tile;
                if (const bool.fromEnvironment('ROUTE_UI_CAPTURE')) {
                  final key = request.url.pathSegments.join('-');
                  final local = File('build/route-preview-tile-$key');
                  if (local.existsSync()) {
                    bytes = local.readAsBytesSync();
                  }
                }
                return http.Response.bytes(bytes, 200, headers: {
                  'content-type': 'image/png',
                  'cache-control': 'max-age=3600'
                });
              }));
    });
  }

  for (final brightness in Brightness.values) {
    for (final (size, scale, hasLocation) in [
      (const Size(390, 844), 1.0, true),
      (const Size(320, 640), 2.0, true),
      (const Size(320, 640), 2.0, false),
      (const Size(640, 320), 2.0, false),
    ]) {
      testWidgets(
          'Ready to Start footer at $size text $scale ${brightness.name}, planning location $hasLocation',
          (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = size;
        tester.view.padding = const FakeViewPadding(top: 24, bottom: 24);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetPadding);
        SharedPreferences.setMockInitialValues({});
        final route = _route({
          'name': 'Neighborhood loop via Riverside Park and the East Promenade',
          'geometry': {
            'coordinates': [
              [121.147, 14.08],
              [121.149, 14.081],
              [121.148, 14.083],
              [121.147, 14.08],
            ],
          },
        });
        final position = hasLocation ? _currentLocation : null;
        final tile = base64Decode(
            'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAAEElEQVR4AQEFAPr/AAAAAAAABQABZHiVOAAAAABJRU5ErkJggg==');
        RouteSettings? tracking;
        await http.runWithClient(() async {
          await tester.pumpWidget(ChangeNotifierProvider(
            create: (_) => UnitPreferences(),
            child: MaterialApp(
              theme: AppTheme.buildTheme(
                  brightness: brightness, useGoogleFonts: false),
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: TextScaler.linear(scale)),
                child: child!,
              ),
              home: ReadyToStartScreen(
                route: route,
                activity: 'running',
                currentLocation: position,
              ),
              onGenerateRoute: (settings) {
                tracking = settings;
                return MaterialPageRoute<void>(
                    builder: (_) => const Scaffold());
              },
            ),
          ));
          await tester.pumpAndSettle();

          final button = find.widgetWithText(ElevatedButton, 'START ACTIVITY');
          final initialButtonRect = tester.getRect(button);
          expect(button.hitTestable(), findsOneWidget);
          expect(
              initialButtonRect.height,
              scale == 2 && size.width == 320
                  ? greaterThan(56)
                  : greaterThanOrEqualTo(56));
          expect(initialButtonRect.width, size.width - 48);
          expect(initialButtonRect.bottom, lessThanOrEqualTo(size.height - 24));
          expect(find.text(route.name), findsOneWidget);
          expect(
              tester
                  .widget<RouteMapWidget>(find.byType(RouteMapWidget))
                  .routePoints,
              same(route.coordinates));

          final status = find.text(hasLocation
              ? 'Planning location available'
              : 'No GPS position from planning');
          final card =
              find.ancestor(of: status, matching: find.byType(Container));
          final viewport = find.ancestor(
              of: status, matching: find.byType(CustomScrollView));
          final scroll = Scrollable.of(tester.element(status)).position;
          scroll.jumpTo(scroll.maxScrollExtent);
          await tester.pumpAndSettle();
          final cardRect = tester.getRect(card);
          expect(
              cardRect.top, greaterThanOrEqualTo(tester.getRect(viewport).top));
          expect(initialButtonRect.top - cardRect.bottom, closeTo(16, 0.1));
          expect(tester.getRect(button), initialButtonRect);
          await tester.tap(button);
          await tester.pumpAndSettle();
          expect(tracking?.name, '/active_tracking');
          expect(tracking?.arguments, {
            'route': route,
            'activity': 'running',
            'initialPosition': position,
          });
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox.shrink());
        },
            () => MockClient((_) async => http.Response.bytes(tile, 200,
                headers: {'content-type': 'image/png'})));
      });
    }
  }

  testWidgets(
      'map geometry, gestures, controller and recenter survive disclosure and scrolling',
      (tester) async {
    final tile = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+aEOQAAAAASUVORK5CYII=');
    await http.runWithClient(() async {
      final route = _route({
        'name': 'Valhalla Generated loop (1x)',
        'distanceKm': 4.0,
        'absoluteDistanceDeviationKm': 0,
        'features': {
          'isLoop': true,
          'isClosedLoop': true,
          'backtrackingRatio': 0.12,
          'roadTypes': ['residential', 'secondary']
        },
        'geometry': {
          'coordinates': [
            [121.148, 14.082],
            [121.151, 14.085],
            [121.148, 14.082]
          ]
        },
      });
      await _pumpRoutes(tester, routes: [route], activity: 'jogging');
      final preview =
          tester.widget<RouteMapWidget>(find.byType(RouteMapWidget));
      expect(preview.routePoints, same(route.coordinates));
      expect(preview.interactive, isFalse);
      await _tap(tester, find.text('View route'));
      final map = tester.widget<RouteMapWidget>(find.byType(RouteMapWidget));
      expect(map.routePoints, same(route.coordinates));
      expect(map.interactive, isTrue);
      expect(map.currentLocation, const LatLng(14.08, 121.147));
      final controller =
          tester.widget<FlutterMap>(find.byType(FlutterMap)).mapController!;
      await tester.drag(find.byType(FlutterMap), const Offset(40, 30));
      await tester.pumpAndSettle();
      await _tap(tester, find.byTooltip('Recenter map'));
      expect(tester.getSize(find.byType(FloatingActionButton)).shortestSide,
          greaterThanOrEqualTo(48));
      expect(controller.camera.center.latitude, closeTo(14.08, 0.00001));
      expect(controller.camera.center.longitude, closeTo(121.147, 0.00001));
      expect(controller.camera.zoom, 16);
      await tester.ensureVisible(find.text('Route details'));
      await _tap(tester, find.text('Route details'));
      expect(find.text('Map labels · residential, secondary'), findsOneWidget);
      expect(tester.widget<FlutterMap>(find.byType(FlutterMap)).mapController,
          same(controller));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
        () => MockClient((_) async => http.Response.bytes(tile, 200,
            headers: {'content-type': 'image/png'})));
  });
}

Future<void> _capture(WidgetTester tester, String name) async {
  if (!const bool.fromEnvironment('ROUTE_UI_CAPTURE')) return;
  if (name.startsWith('directional-')) {
    for (var frame = 0; frame < 3; frame++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 150)));
      await tester.pumpAndSettle();
    }
  }
  await tester.runAsync(() async {
    final render = _captureKey.currentContext!.findRenderObject()!
        as RenderRepaintBoundary;
    final image = await render.toImage();
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    final directory = Directory('build/route-ui-review')
      ..createSync(recursive: true);
    File('${directory.path}/$name.png')
        .writeAsBytesSync(bytes!.buffer.asUint8List());
    image.dispose();
  });
}

PathRoute _route([Map<String, Object?> overrides = const {}]) =>
    PathRoute.fromJson({
      'id': 'out-and-back',
      'name': _technicalName,
      'activityType': 'running',
      'distanceKm': 4.097,
      'targetDistanceKm': 4.0,
      'absoluteDistanceDeviationKm': 0.097,
      'percentageDistanceDeviation': 2.43,
      'durationSeconds': 2940,
      'maximumDistanceDeviationKm': 0.5,
      'closeCandidateAvailable': true,
      'rankingSource': 'ai_assisted',
      'isTopRecommendation': true,
      'reasoning': _reasoning,
      'features': {'isLoop': false},
      ...overrides,
    });

final _currentLocation = Position(
  latitude: 14.08,
  longitude: 121.147,
  timestamp: DateTime(2026, 11, 26),
  accuracy: 3,
  altitude: 0,
  altitudeAccuracy: 0,
  heading: 0,
  headingAccuracy: 0,
  speed: 0,
  speedAccuracy: 0,
);

Future<List<RouteSettings>> _pumpRoutes(
  WidgetTester tester, {
  required List<PathRoute> routes,
  Size size = const Size(390, 844),
  double scale = 1.0,
  Brightness brightness = Brightness.light,
  String activity = 'running',
  double targetDistanceKm = 4.0,
  bool imperial = false,
  Position? location,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  tester.view.padding = const FakeViewPadding(top: 24, bottom: 24);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetPadding);
  SharedPreferences.setMockInitialValues(
      {if (imperial) 'unitSystem': 'imperial'});

  final visited = <RouteSettings>[];
  await tester.pumpWidget(ChangeNotifierProvider(
    create: (_) => UnitPreferences(),
    child: MaterialApp(
      theme: AppTheme.buildTheme(brightness: brightness, useGoogleFonts: false),
      builder: (context, child) => RepaintBoundary(
          key: _captureKey,
          child: MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          )),
      initialRoute: '/recommendations',
      routes: {
        '/': (_) => const Scaffold(),
        '/recommendations': (_) => RecommendedRoutesScreen(
              routes: routes,
              activity: activity,
              targetDistanceKm: targetDistanceKm,
              currentLocation: location ?? _currentLocation,
            ),
      },
      onGenerateRoute: (settings) {
        visited.add(settings);
        final args = settings.arguments as Map<String, Object?>;
        return MaterialPageRoute<void>(
          settings: settings,
          builder: (_) => switch (settings.name) {
            '/route_details' => RouteDetailsScreen(
                route: args['route'] as PathRoute,
                activity: args['activity'] as String,
                currentLocation: args['currentLocation'] as Position?,
                displayName: args['displayName'] as String?,
                presentation: args['presentation'] as RoutePresentation?,
              ),
            '/ready_to_start' => ReadyToStartScreen(
                route: args['route'] as PathRoute,
                activity: args['activity'] as String,
                currentLocation: args['currentLocation'] as Position?,
              ),
            _ =>
              Scaffold(appBar: AppBar(), body: const Text('Tracking fixture')),
          },
        );
      },
    ),
  ));
  await tester.pumpAndSettle();
  return visited;
}

Future<void> _tap(WidgetTester tester, Finder target) async {
  await Scrollable.ensureVisible(tester.element(target), alignment: 0.5);
  await tester.pumpAndSettle();
  expect(target.hitTestable(), findsOneWidget);
  await tester.tap(target);
  await tester.pumpAndSettle();
}
