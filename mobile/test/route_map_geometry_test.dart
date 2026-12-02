import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:karipa/theme/app_theme.dart';
import 'package:karipa/widgets/route_map_widget.dart';
import 'package:latlong2/latlong.dart';

const _loop = [
  LatLng(14.6000, 120.9800),
  LatLng(14.6100, 120.9800),
  LatLng(14.6100, 120.9805),
  LatLng(14.6000, 120.9805),
  LatLng(14.6000, 120.9800),
];

void main() {
  late BuiltInMapCachingProvider tileCache;
  setUpAll(() {
    tileCache = BuiltInMapCachingProvider.getOrCreateInstance(
      cacheDirectory:
          Directory('build/route-geometry-test-cache').absolute.path,
      maxCacheSize: null,
      readOnly: true,
    );
  });
  tearDownAll(() => tileCache.destroy());

  for (final interactive in [true, false]) {
    for (final width in [320.0, 390.0]) {
      testWidgets('closed loop landmarks and framing: $width, $interactive',
          (tester) async {
        await _pumpMap(tester,
            route: _loop, interactive: interactive, width: width);

        final start = tester.getRect(_landmark('Start'));
        final finish = tester.getRect(_landmark('Finish'));
        expect(start.overlaps(finish), isFalse);
        final viewport = tester.getRect(find.byType(FlutterMap));
        expect(viewport.contains(start.topLeft), isTrue);
        expect(viewport.contains(finish.bottomRight), isTrue);
        _expectFramed(tester, _loop);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      });
    }
  }

  testWidgets('review frames recorded geometry beyond the planned route',
      (tester) async {
    const track = [
      LatLng(14.5900, 120.9700),
      LatLng(14.6200, 120.9900),
    ];
    await _pumpMap(tester, route: _loop, track: track);
    _expectFramed(tester, [..._loop, ...track]);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('free recording frames its track and shows endpoint landmarks',
      (tester) async {
    await _pumpMap(tester, route: const [], track: _loop);
    _expectFramed(tester, _loop);
    expect(_landmark('Start'), findsOneWidget);
    expect(_landmark('Finish'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}

Finder _landmark(String label) => find.byWidgetPredicate(
      (widget) => widget is Semantics && widget.properties.label == label,
    );

Future<void> _pumpMap(
  WidgetTester tester, {
  required List<LatLng> route,
  List<LatLng>? track,
  bool interactive = false,
  double width = 320,
}) async {
  await tester.pumpWidget(MaterialApp(
    theme: AppTheme.buildTheme(useGoogleFonts: false),
    home: Scaffold(
      body: Center(
        child: SizedBox(
          width: width,
          height: interactive ? 240 : 148,
          child: RouteMapWidget(
            routePoints: route,
            trackedPoints: track,
            interactive: interactive,
          ),
        ),
      ),
    ),
  ));
  await tester.pumpAndSettle();
}

void _expectFramed(WidgetTester tester, List<LatLng> points) {
  final layerContext = tester.element(find.byType(PolylineLayer));
  final camera = MapCamera.of(layerContext);
  final size = tester.getSize(find.byType(FlutterMap));
  for (final point in points) {
    final offset = camera.latLngToScreenOffset(point);
    expect(offset.dx, inInclusiveRange(27.9, size.width - 27.9));
    expect(offset.dy, inInclusiveRange(27.9, size.height - 27.9));
  }
}
