import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:karipa/services/route_progress_tracker.dart';
import 'package:karipa/services/unit_preferences.dart';
import 'package:karipa/theme/app_theme.dart';
import 'package:karipa/theme/map_polyline_style.dart';
import 'package:karipa/widgets/map/live_navigation_map.dart';
import 'package:karipa/widgets/map/navigation_bottom_hud.dart';
import 'package:karipa/widgets/map/navigation_puck_marker.dart';
import 'package:karipa/widgets/map/route_map_attribution.dart';
import 'package:karipa/widgets/map/upcoming_turn_arrow_marker.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';

const initial = LatLng(14.6, 120.98);
const route = [
  initial,
  LatLng(14.6, 120.981),
  LatLng(14.601, 120.981),
  LatLng(14.601, 120.98),
  initial,
];

void main() {
  late BuiltInMapCachingProvider cache;
  setUpAll(() {
    cache = BuiltInMapCachingProvider.getOrCreateInstance(
      cacheDirectory:
          Directory('build/live-navigation-test-cache').absolute.path,
      maxCacheSize: null,
      readOnly: true,
    );
  });
  tearDownAll(() => cache.destroy());

  testWidgets(
      'navigation follows on start, pauses on drag, and resumes on re-center',
      (tester) async {
    final location = ValueNotifier(initial);
    final progress = RouteProgressTracker(route)..update(initial);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ValueListenableBuilder(
          valueListenable: location,
          builder: (_, point, __) => LiveNavigationMap(
            route: route,
            track: const [],
            location: point,
            heading: 90,
            accuracy: 5,
            progress: progress,
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.byType(NavigationPuckMarker), findsOneWidget);
    expect(find.byType(UpcomingTurnArrowMarker), findsOneWidget);
    expect(find.text('Re-center'), findsNothing);
    MapCamera camera() =>
        MapCamera.of(tester.element(find.byType(PolylineLayer)));
    expect(camera().zoom, closeTo(17.2, 0.01));
    expect(camera().rotation % 360, closeTo(270, 0.01));

    await tester.drag(find.byType(FlutterMap), const Offset(140, 60));
    await tester.pumpAndSettle();
    expect(find.text('Re-center'), findsOneWidget);
    final panned = camera().center;
    location.value = const LatLng(14.6, 120.9803);
    await tester.pumpAndSettle();
    expect(camera().center, panned);

    await tester.tap(find.text('Re-center'));
    await tester.pumpAndSettle();
    expect(find.text('Re-center'), findsNothing);
    expect(camera().center.longitude, greaterThan(location.value.longitude));
    expect(camera().center.latitude, closeTo(location.value.latitude, 0.00001));

    await tester.tap(find.byTooltip('Switch to North-up'));
    await tester.pumpAndSettle();
    expect(camera().rotation % 360, closeTo(0, 0.01));
    await tester.tap(find.byTooltip('Route overview'));
    await tester.pumpAndSettle();
    expect(camera().zoom, lessThan(17.2));
    await tester.tap(find.byTooltip('Follow route'));
    await tester.pumpAndSettle();
    expect(camera().zoom, closeTo(17.2, 0.01));
    await tester.pumpWidget(const SizedBox.shrink());
    location.dispose();
  });

  testWidgets('HUD shows remaining time, imperial distance, ETA and actions',
      (tester) async {
    SharedPreferences.setMockInitialValues({'unitSystem': 'imperial'});
    final units = UnitPreferences();
    await units.initialized;
    var paused = false;
    var finished = false;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
          bottomNavigationBar: NavigationBottomHud(
        units: units,
        remainingKm: 3.4,
        remainingTime: const Duration(minutes: 24),
        eta: DateTime(2026, 12, 11, 16, 38),
        elapsed: '06:04',
        traveledKm: 1,
        pace: '10:00 /mi',
        paused: false,
        onPause: () => paused = true,
        onFinish: () => finished = true,
      )),
    ));
    expect(find.text('24 min'), findsOneWidget);
    expect(find.text('2.1 mi remaining'), findsOneWidget);
    expect(find.textContaining(RegExp(r'ETA 4:38\s+PM')), findsOneWidget);
    await tester.tap(find.text('Pause'));
    await tester.tap(find.text('Finish & review'));
    expect(paused && finished, isTrue);
    units.dispose();
  });

  testWidgets('live map reserves space for controls and attribution at 200%',
      (tester) async {
    const fix = LatLng(14.6, 120.9805);
    final progress = RouteProgressTracker(route)..update(fix);
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.buildTheme(
          brightness: Brightness.dark, useGoogleFonts: false),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: const TextScaler.linear(2)),
        child: child!,
      ),
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 320,
            height: 160,
            child: LiveNavigationMap(
              route: route,
              track: const [],
              location: fix,
              heading: 90,
              accuracy: 5,
              progress: progress,
            ),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    final lines =
        tester.widget<PolylineLayer>(find.byType(PolylineLayer)).polylines;
    expect(lines.first.color, MapPolylineStyle.inactive);
    expect(lines.last.color, MapPolylineStyle.planned);
    expect(find.byType(NavigationPuckMarker), findsOneWidget);
    final banner = tester.getRect(find.byType(SingleChildScrollView));
    final control = tester.getRect(find.byTooltip('Route overview'));
    final credit = tester.getRect(find.byType(RouteMapAttribution));
    expect(banner.overlaps(control), isFalse);
    expect(control.overlaps(credit), isFalse);
    await tester.drag(find.byType(FlutterMap), const Offset(-42, 0));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Re-center'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
