import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:karipa/theme/app_theme.dart';
import 'package:karipa/screens/route_preview_screen.dart';
import 'package:karipa/widgets/map/route_preview_geometry.dart';
import 'package:karipa/widgets/route_map_widget.dart';
import 'package:latlong2/latlong.dart';

const _loop = [
  LatLng(14.6000, 120.9800),
  LatLng(14.6100, 120.9800),
  LatLng(14.6100, 120.9805),
  LatLng(14.6000, 120.9805),
  LatLng(14.6000, 120.9800),
];
const _open = [
  LatLng(14.600, 120.980),
  LatLng(14.603, 120.982),
  LatLng(14.603, 120.985),
  LatLng(14.604, 120.986),
];
const _backtrack = [
  LatLng(14.600, 120.980),
  LatLng(14.600, 120.982),
  LatLng(14.600, 120.984),
  LatLng(14.600, 120.982),
  LatLng(14.600, 120.980),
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

        final marker = tester.getRect(_landmark('Start / Finish'));
        expect(_landmark('Start'), findsNothing);
        expect(_landmark('Finish'), findsNothing);
        final viewport = tester.getRect(find.byType(FlutterMap));
        expect(viewport.contains(marker.topLeft), isTrue);
        expect(viewport.contains(marker.bottomRight), isTrue);
        _expectFramed(tester, _loop);
        final layer = tester.widget<PolylineLayer>(find.byType(PolylineLayer));
        expect(layer.simplificationTolerance, 0);
        expect(layer.polylines.single.points, _loop);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      });
    }
  }

  for (final (width, dark, scale) in [
    (320.0, false, 2.0),
    (390.0, true, 1.0),
  ]) {
    testWidgets('open endpoints and co-located fix are readable at $width',
        (tester) async {
      await _pumpMap(tester,
          route: _open,
          width: width,
          interactive: true,
          currentLocation: _open.first,
          dark: dark,
          textScale: scale);
      final viewport = tester.getRect(find.byType(FlutterMap));
      for (final name in ['Start', 'Finish', 'You are here']) {
        expect(_landmark(name), findsOneWidget, reason: name);
      }
      final labels = [
        for (final name in ['Start', 'Finish', 'You are here'])
          tester.getRect(_landmark(name)),
      ];
      for (var i = 0; i < labels.length; i++) {
        expect(viewport.contains(labels[i].topLeft), isTrue);
        expect(viewport.contains(labels[i].bottomRight), isTrue);
        for (var j = 0; j < i; j++) {
          expect(labels[i].overlaps(labels[j]), isFalse);
        }
        expect(
            labels[i].overlaps(
                tester.getRect(find.text('© OpenStreetMap contributors'))),
            isFalse);
        expect(
            labels[i].overlaps(tester.getRect(find.byTooltip('Recenter map'))),
            isFalse);
      }
      expect(find.byIcon(Icons.trip_origin), findsOneWidget);
      expect(find.byIcon(Icons.flag_outlined), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('section controls keep ordered passes and camera gestures local',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 600);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final points = [..._backtrack];
    final geometry = RoutePreviewGeometry(points);
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.buildTheme(useGoogleFonts: false),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: const TextScaler.linear(2)),
        child: child!,
      ),
      home: Scaffold(
        body: Builder(builder: (context) {
          return TextButton(
            onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
              builder: (_) => RoutePreviewScreen(geometry: geometry),
            )),
            child: const Text('Open preview'),
          );
        }),
      ),
    ));
    await tester.tap(find.text('Open preview'));
    await tester.pumpAndSettle();

    final next = find.byTooltip('Next section');
    final previous = find.byTooltip('Previous section');
    final layer = find.byType(PolylineLayer);
    final controller = MapController.of(tester.element(layer));
    List<Polyline> lines() => tester.widget<PolylineLayer>(layer).polylines;
    expect(find.text('Full route'), findsOneWidget);
    expect(lines().single.points, points);
    expect(tester.getSize(next).height, greaterThanOrEqualTo(48));

    await tester.tap(next);
    await tester.pumpAndSettle();
    expect(find.text('Section 1 of 2'), findsOneWidget);
    expect(lines().last.points.first, _backtrack.first);
    expect(lines().last.points.last, _backtrack[2]);
    expect(lines().first.color, isNot(lines().last.color));
    final zoom = controller.camera.zoom;
    final center = controller.camera.center;
    controller.move(const LatLng(14.6005, 120.982), zoom + 0.5);
    await tester.pumpAndSettle();
    expect(controller.camera.center, isNot(center));
    expect(controller.camera.zoom, zoom + 0.5);
    expect(find.text('Section 1 of 2'), findsOneWidget);

    await tester.tap(next);
    await tester.pumpAndSettle();
    expect(find.text('Section 2 of 2'), findsOneWidget);
    expect(lines().last.points.first, _backtrack[2]);
    expect(lines().last.points.last, _backtrack.first);
    expect(
        tester
            .widget<IconButton>(
              find.widgetWithIcon(IconButton, Icons.chevron_right),
            )
            .onPressed,
        isNull);

    await tester.tap(previous);
    await tester.pumpAndSettle();
    expect(find.text('Section 1 of 2'), findsOneWidget);
    await tester.tap(find.text('Full overview'));
    await tester.pumpAndSettle();
    expect(find.text('Full route'), findsOneWidget);
    expect(lines().single.points, _backtrack);
    expect(points, _backtrack);
    await tester.tap(find.byType(CloseButton));
    await tester.pumpAndSettle();
    expect(find.text('Open preview'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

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
    expect(_landmark('Start / Finish'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('empty or single-point routes have no direction layer',
      (tester) async {
    await _pumpMap(tester, route: const []);
    expect(_landmark('Start'), findsNothing);
    expect(find.byType(PolylineLayer), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await _pumpMap(tester, route: [_open.first]);
    expect(_landmark('Start'), findsOneWidget);
    expect(_landmark('Finish'), findsNothing);
    expect(find.byType(PolylineLayer), findsNothing);
    expect(tester.takeException(), isNull);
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
  LatLng? currentLocation,
  bool dark = false,
  double textScale = 1,
}) async {
  await tester.pumpWidget(MaterialApp(
    theme: AppTheme.buildTheme(
      brightness: dark ? Brightness.dark : Brightness.light,
      useGoogleFonts: false,
    ),
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context)
          .copyWith(textScaler: TextScaler.linear(textScale)),
      child: child!,
    ),
    home: Scaffold(
      body: Center(
        child: SizedBox(
          width: width,
          height: interactive ? 240 : 148,
          child: RouteMapWidget(
            routePoints: route,
            trackedPoints: track,
            interactive: interactive,
            currentLocation: currentLocation,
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
