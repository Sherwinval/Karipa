import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart'
    show BuiltInMapCachingProvider, FlutterMap;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:karipa/config/api_config.dart';
import 'package:karipa/services/auth_service.dart';
import 'package:karipa/models/route_model.dart';
import 'package:karipa/screens/active_tracking_screen.dart';
import 'package:karipa/services/unit_preferences.dart';
import 'package:karipa/theme/app_theme.dart';
import 'package:karipa/widgets/map/live_navigation_map.dart';
import 'package:karipa/widgets/map/navigation_puck_marker.dart';
import 'package:karipa/widgets/map/route_map_attribution.dart';
import 'package:karipa/widgets/route_map_widget.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _location = MethodChannel('flutter.baseflow.com/geolocator');
const _locationUpdates =
    EventChannel('flutter.baseflow.com/geolocator_updates');
final _testTile = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAAEElEQVR4AQEFAPr/AAAAAAAABQABZHiVOAAAAABJRU5ErkJggg==');

void main() {
  testWidgets(
      'free recording waits for Start before timers, permissions or GPS begin',
      (tester) async {
    await _withRecording(tester, autoStart: false, run: (context) async {
      expect(find.text('Ready'), findsOneWidget);
      expect(find.text('Start'), findsOneWidget);
      expect(find.byType(LiveNavigationMap), findsNothing);
      expect(context.permissionChecks, 0);
      expect(context.streamStarts, 0);
      expect(
          tester
              .widget<OutlinedButton>(
                  find.widgetWithText(OutlinedButton, 'Finish & review'))
              .onPressed,
          isNull);
      final state = tester.state(find.byType(ActiveTrackingScreen))
          as WidgetsBindingObserver;
      state.didChangeAppLifecycleState(AppLifecycleState.paused);
      await tester.pump(const Duration(seconds: 3));
      expect(find.text('Ready'), findsOneWidget);
      await _tapVisible(tester, find.text('Stats'));
      expect(find.text('00:00', findRichText: true), findsOneWidget);
      expect(context.permissionChecks, 0);

      await _tapVisible(tester, find.text('Map'));
      await _tapVisible(tester, find.text('Start'));
      expect(find.byType(LiveNavigationMap), findsOneWidget);
      expect(find.text('Recorded distance'), findsOneWidget);
      expect(find.text('Target distance'), findsNothing);
      expect(find.text('Pause'), findsOneWidget);
      expect(context.streamStarts, 1);
      expect(context.permissionChecks, greaterThan(0));
      await _tapVisible(tester, find.text('Pause'));
      expect(find.text('Resume'), findsOneWidget);
      await _tapVisible(tester, find.text('Resume'));
      expect(find.text('Pause'), findsOneWidget);
      expect(context.streamStarts, 1);
    });
  });

  testWidgets('planned route recording still starts on entry', (tester) async {
    await _withRecording(tester, recordingMode: 'plan_route',
        run: (context) async {
      expect(find.text('Start'), findsNothing);
      expect(find.byType(LiveNavigationMap), findsOneWidget);
      expect(tester.getSemantics(find.text('Map')).flagsCollection.isSelected,
          ui.Tristate.isTrue);
      for (final label in [
        'Active time',
        'Recorded distance',
        'Target distance',
        'Avg. pace'
      ]) {
        expect(find.text(label).hitTestable(), findsOneWidget);
      }
      expect(tester.getSize(find.byType(RouteMapWidget)).height,
          greaterThanOrEqualTo(160));
      await _tapVisible(tester, find.byTooltip('Route overview'));
      final camera =
          tester.widget<FlutterMap>(find.byType(FlutterMap)).mapController!;
      final zoom = camera.camera.zoom;
      final center = camera.camera.center;
      expect(
          tester
              .widget<RouteMapWidget>(find.byType(RouteMapWidget))
              .routePoints,
          hasLength(3));
      await _tapVisible(tester, find.text('Stats'));
      expect(find.byType(FlutterMap), findsNothing);
      expect(find.bySemanticsLabel('Follow route'), findsNothing);
      expect(tester.getSemantics(find.text('Stats')).flagsCollection.isSelected,
          ui.Tristate.isTrue);
      expect(find.bySemanticsLabel('Target distance, 5.00 km'), findsOneWidget);
      expect(
          find.bySemanticsLabel('Recorded distance, 0.00 km'), findsOneWidget);
      await _tapVisible(tester, find.text('Activity details'));
      expect(find.textContaining('Navigation progress is estimated from GPS'),
          findsOneWidget);
      await _tapVisible(tester, find.text('Pause'));
      await _tapVisible(tester, find.text('Map'));
      expect(tester.widget<FlutterMap>(find.byType(FlutterMap)).mapController,
          same(camera));
      expect(camera.camera.zoom, zoom);
      expect(camera.camera.center, center);
      expect(find.byTooltip('Follow route'), findsOneWidget);
      expect(find.text('Resume'), findsOneWidget);
      expect(context.streamStarts, 1);
    });
  });

  testWidgets('rotating in Stats preserves the paused map and its camera',
      (tester) async {
    await _withRecording(tester, recordingMode: 'plan_route',
        run: (fixture) async {
      await _tapVisible(tester, find.byTooltip('Route overview'));
      final camera =
          tester.widget<FlutterMap>(find.byType(FlutterMap)).mapController!;
      final center = camera.camera.center;
      final zoom = camera.camera.zoom;
      await _tapVisible(tester, find.text('Pause'));
      await _tapVisible(tester, find.text('Stats'));
      tester.view.physicalSize = const Size(640, 320);
      await tester.pumpAndSettle();
      await _tapVisible(tester, find.text('Map'));
      expect(find.text('Resume').hitTestable(), findsOneWidget);
      expect(tester.widget<FlutterMap>(find.byType(FlutterMap)).mapController,
          same(camera));
      tester.view.physicalSize = const Size(390, 844);
      await tester.pumpAndSettle();
      expect(camera.camera.center, center);
      expect(camera.camera.zoom, zoom);
      expect(fixture.streamStarts, 1);
      expect(tester.takeException(), isNull);
    });
  });

  for (final (width, height) in [(390.0, 844.0), (320.0, 640.0)]) {
    testWidgets('Map and Stats fit their primary readings at $width',
        (tester) async {
      await _withRecording(tester,
          width: width,
          height: height,
          targetDistanceKm: 100,
          recordingMode: 'plan_route', run: (fixture) async {
        fixture.fix(latitude: 14.5995, accuracy: 5, secondsAgo: 1);
        await tester.pumpAndSettle();
        final panel = find.byKey(const ValueKey('tracking-map-metrics'));
        final pause = find.widgetWithText(FilledButton, 'Pause');
        final panelBounds = tester.getRect(panel);
        final gap = tester.getRect(pause).top - panelBounds.bottom;
        expect(gap, inInclusiveRange(8, 12));
        final attribution = find.byType(RouteMapAttribution);
        if (const bool.fromEnvironment('RECORDING_CAPTURE')) {
          if (width == 390) {
            expect(tester.getSize(find.byType(RouteMapWidget)).height,
                greaterThan(300));
          }
        } else {
          // The test font advances every glyph by a full em.
          await tester.ensureVisible(attribution);
          await tester.pumpAndSettle();
        }
        expect(tester.getRect(attribution).bottom, lessThan(panelBounds.top));
        for (final label in [
          'Active time',
          'Recorded distance',
          'Target distance',
          'Avg. pace'
        ]) {
          expect(find.text(label).hitTestable(), findsOneWidget);
        }

        await _tapVisible(tester, find.text('Stats'));
        final group = find.byKey(const ValueKey('tracking-stats-readings'));
        final viewport = find.byKey(const PageStorageKey('recording-content'));
        final groupBounds = tester.getRect(group);
        expect(groupBounds.top,
            greaterThanOrEqualTo(tester.getRect(viewport).top));
        expect(groupBounds.height, greaterThan(300));
        final timer = find.descendant(
          of: group,
          matching: find.byWidgetPredicate((widget) =>
              widget is Text &&
              RegExp(r'^\d+:\d{2}(?::\d{2})?$')
                  .hasMatch(widget.textSpan?.toPlainText() ?? '')),
        );
        expect(tester.widget<Text>(timer).style!.fontSize,
            inInclusiveRange(62.0, 104.0));
        expect(tester.getRect(timer).center.dx, closeTo(width / 2, 0.5));
        expect(tester.getRect(timer).bottom,
            lessThan(tester.getRect(find.text('Active time')).top));
        final distance = find.text('0.00 km', findRichText: true);
        expect(tester.widget<RichText>(distance).text.style!.fontSize,
            inInclusiveRange(50.0, 84.0));
        expect(tester.getRect(distance).center.dx, closeTo(width / 2, 0.5));
        final target = find.text('100.00 km', findRichText: true);
        expect(tester.widget<RichText>(target).text.style!.fontSize,
            inInclusiveRange(28.0, 44.0));
        expect(tester.getRect(find.text('Avg. pace')).center.dx,
            lessThan(tester.getRect(find.text('Target distance')).center.dx));
        expect(find.text('Avg. pace').hitTestable(), findsOneWidget);
        expect(find.text('Target distance').hitTestable(), findsOneWidget);

        await _tapVisible(tester, pause);
        expect(find.text('Resume').hitTestable(), findsOneWidget);
        await _tapVisible(tester, find.text('Resume'));
        expect(pause.hitTestable(), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    });
  }

  testWidgets('long timer and wide distance stay together at 320 px',
      (tester) async {
    await _withRecording(tester,
        width: 320,
        height: 640,
        scale: 2,
        targetDistanceKm: 123456.78,
        recordingMode: 'plan_route', run: (fixture) async {
      fixture.now =
          fixture.now.add(const Duration(hours: 102, minutes: 3, seconds: 4));
      await tester.pump(const Duration(seconds: 1));
      await _tapVisible(tester, find.text('Stats'));
      final timer = find.text('102:03:04', findRichText: true);
      final target = find.text('123456.78 km', findRichText: true);
      final targetLabel = find.text('Target distance');
      await Scrollable.ensureVisible(tester.element(targetLabel),
          alignment: 0.5);
      await tester.pumpAndSettle();
      for (final reading in [timer, target]) {
        final bounds = tester.getRect(reading);
        expect(bounds.left, greaterThanOrEqualTo(0));
        expect(bounds.right, lessThanOrEqualTo(320));
      }
      expect(targetLabel.hitTestable(), findsOneWidget);
      expect(find.text('Pause').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('paused Stats scrolls to stacked readings at 200% text',
      (tester) async {
    await _withRecording(tester,
        width: 320,
        height: 560,
        scale: 2,
        targetDistanceKm: 100,
        recordingMode: 'plan_route', run: (fixture) async {
      await _tapVisible(tester, find.text('Pause'));
      await _tapVisible(tester, find.text('Stats'));
      final viewport = find.byKey(const PageStorageKey('recording-content'));
      final pace = find.text('Avg. pace');
      final target = find.text('Target distance');
      expect(tester.getRect(pace).bottom, lessThan(tester.getRect(target).top));
      expect(tester.getRect(pace).center.dx,
          closeTo(tester.getRect(target).center.dx, 0.5));
      final scrollable = find
          .descendant(of: viewport, matching: find.byType(Scrollable))
          .first;
      await tester.scrollUntilVisible(pace, 120, scrollable: scrollable);
      await tester.pumpAndSettle();
      expect(pace.hitTestable(), findsOneWidget);
      await tester.scrollUntilVisible(target, 120, scrollable: scrollable);
      await tester.pumpAndSettle();
      expect(target.hitTestable(), findsOneWidget);
      expect(
          find.bySemanticsLabel('Target distance, 100.00 km'), findsOneWidget);
      expect(find.text('Resume').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  for (final activity in ['walking', 'jogging', 'running', 'cycling']) {
    for (final imperial in [false, true]) {
      testWidgets('$activity keeps recording in Stats, imperial $imperial',
          (tester) async {
        await _withRecording(tester,
            activity: activity,
            imperial: imperial,
            recordingMode: 'plan_route', run: (fixture) async {
          fixture.fix(latitude: 14.5995, accuracy: 5, secondsAgo: 8);
          await tester.pump();
          await _tapVisible(tester, find.text('Stats'));
          fixture.fix(latitude: 14.6000, accuracy: 5, secondsAgo: 1);
          await tester.pumpAndSettle();
          expect(
              find.bySemanticsLabel(imperial
                  ? 'Recorded distance, 0.03 mi'
                  : 'Recorded distance, 0.06 km'),
              findsOneWidget);
          expect(
              find.bySemanticsLabel(imperial
                  ? 'Target distance, 3.11 mi'
                  : 'Target distance, 5.00 km'),
              findsOneWidget);
          await _tapVisible(tester, find.text('Map'));
          expect(
              tester
                  .widget<RouteMapWidget>(find.byType(RouteMapWidget))
                  .trackedPoints,
              hasLength(2));
          expect(fixture.streamStarts, 1);
        });
      });
    }
  }
  testWidgets('GPS failure survives a view switch', (tester) async {
    await _withRecording(tester, gpsEnabled: false, run: (fixture) async {
      expect(find.text('GPS needs attention'), findsOneWidget);
      await _tapVisible(tester, find.text('Stats'));
      expect(find.text('GPS needs attention'), findsOneWidget);
      expect(find.text('Target distance'), findsNothing);
      expect(fixture.streamStarts, 0);
    });
  });

  late BuiltInMapCachingProvider tileCache;
  setUpAll(() {
    tileCache = BuiltInMapCachingProvider.getOrCreateInstance(
      cacheDirectory: Directory('build/recording-test-cache').absolute.path,
      maxCacheSize: null,
      readOnly: true,
    );
  });
  tearDownAll(() => tileCache.destroy());

  if (const bool.fromEnvironment('RECORDING_CAPTURE')) {
    setUpAll(_loadPreviewFonts);
  }
  for (final (width, height, scale, activity) in [
    (320.0, 560.0, 2.0, 'walking'),
    (360.0, 640.0, 1.0, 'jogging'),
    (375.0, 640.0, 1.3, 'running'),
    (390.0, 844.0, 1.0, 'jogging'),
    (414.0, 720.0, 1.5, 'walking'),
    (430.0, 780.0, 2.0, 'cycling'),
    (640.0, 320.0, 2.0, 'cycling'),
  ]) {
    testWidgets(
        'keeps recording controls visible at $width×$height, text $scale',
        (tester) async {
      await _withRecording(
        tester,
        width: width,
        height: height,
        scale: scale,
        activity: activity,
        run: (context) async {
          final warning =
              find.text('Waiting for accurate GPS', skipOffstage: false);
          await Scrollable.ensureVisible(tester.element(warning),
              alignment: 0.5);
          await tester.pumpAndSettle();
          expect(find.text('Waiting for accurate GPS'), findsOneWidget);
          final map = find.byType(RouteMapWidget, skipOffstage: false);
          expect(tester.getSize(map).height,
              greaterThanOrEqualTo(height == 320 || scale <= 1.3 ? 160 : 240));
          final switchBounds =
              tester.getRect(find.byType(SegmentedButton<bool>));
          expect(switchBounds.height, greaterThanOrEqualTo(48));
          await tester.ensureVisible(
              find.byTooltip('Close recording', skipOffstage: false));
          await tester.pumpAndSettle();
          final finish = find.widgetWithText(OutlinedButton, 'Finish & review');
          final initialFinishRect = tester.getRect(finish);
          final pauseRect =
              tester.getRect(find.widgetWithText(FilledButton, 'Pause'));
          expect(pauseRect.height, greaterThanOrEqualTo(48));
          expect(initialFinishRect.width, pauseRect.width);
          expect(initialFinishRect.bottom, lessThan(height - 24));
          expect(initialFinishRect.height, greaterThanOrEqualTo(48));
          expect(
              find.byTooltip('Close recording').hitTestable(), findsOneWidget);

          await _tapVisible(tester, warning);
          expect(
              find.textContaining('Only accepted GPS fixes'), findsOneWidget);
          await _tapVisible(tester, find.text('Waiting for accurate GPS'));
          await _tapVisible(tester, find.text('Stats'));
          expect(find.text('Map').hitTestable(), findsOneWidget);
          expect(find.text('Waiting for accurate GPS'), findsOneWidget);
          expect(find.text('Target distance'), findsNothing);
          await tester.scrollUntilVisible(find.text('Activity details'), 100,
              scrollable: find
                  .descendant(
                      of: find.byKey(const PageStorageKey('recording-content')),
                      matching: find.byType(Scrollable))
                  .first);
          await _tapVisible(tester, find.text('Activity details'));
          expect(find.text(activity == 'cycling' ? 'Avg. speed' : 'Avg. pace'),
              findsOneWidget);
          expect(find.bySemanticsLabel('Est. gross calories, unavailable'),
              findsOneWidget);
          expect(find.textContaining('switch apps or lock the screen'),
              findsOneWidget);
          expect(tester.getRect(finish), initialFinishRect);
          expect(finish.hitTestable(), findsOneWidget);
          expect(find.text('Pause').hitTestable(), findsOneWidget);
          expect(tester.takeException(), isNull);
        },
      );
    });
  }

  testWidgets(
      'GPS quality, pause, resume and finish use the existing recording flow',
      (tester) async {
    await _withRecording(tester, run: (context) async {
      final map = find.byType(RouteMapWidget);
      final initialMapWidget = tester.widget(map);
      await tester.pump(const Duration(seconds: 1));
      expect(identical(tester.widget(map), initialMapWidget), isTrue);

      context.fix(latitude: 14.5995, accuracy: 60, secondsAgo: 3);
      await tester.pump();
      expect(find.text('Waiting for accurate GPS'), findsOneWidget);
      expect(tester.widget<RouteMapWidget>(map).trackedPoints, isEmpty);
      context.fix(latitude: 14.5995, accuracy: 5, secondsAgo: 2);
      await tester.pump();
      await tester.pumpAndSettle();
      expect(find.byType(NavigationPuckMarker), findsOneWidget);
      context.fix(latitude: 14.5996, accuracy: 5, secondsAgo: 1);
      await tester.pump();
      expect(find.text('Waiting for accurate GPS'), findsNothing);
      expect(tester.widget<RouteMapWidget>(map).trackedPoints, hasLength(2));
      expect(tester.getSize(find.byTooltip('Switch to North-up')).shortestSide,
          greaterThanOrEqualTo(48));

      await _tapVisible(tester, find.text('Pause'));
      expect(find.text('Paused', findRichText: true), findsOneWidget);
      await _tapVisible(tester, find.text('Finish & review'));
      expect(find.text('Finish recording?'), findsOneWidget);
      await _tapVisible(tester, find.text('Back to activity'));
      expect(find.text('Resume').hitTestable(), findsOneWidget);
      expect(context.review, isNull);
      await _tapVisible(tester, find.text('Resume'));
      expect(find.text('Recording', findRichText: true), findsOneWidget);
      await _tapVisible(tester, find.byTooltip('Close recording'));
      expect(find.byType(AlertDialog), findsOneWidget);
      await tester.tapAt(const Offset(2, 2));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      await _tapVisible(tester, find.text('Back to activity'));
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text('Pause').hitTestable(), findsOneWidget);
      await _tapVisible(tester, find.text('Finish & review'));
      await _tapVisible(
          tester,
          find.descendant(
              of: find.byType(AlertDialog),
              matching: find.widgetWithText(FilledButton, 'Finish & review')));
      expect(find.text('Recording review fixture'), findsOneWidget);
      expect(context.review?.name, '/activity_complete');
      final result = context.review?.arguments as Map;
      expect(result['recordingMode'], 'free_recording');
      expect(result['activityType'], 'jogging');
      expect(result['distanceKm'], greaterThan(0));
      expect(result['gpsPoints'], hasLength(2));
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('accepted movement can show pace and a gross calorie estimate',
      (tester) async {
    await _withRecording(tester, hasProfileWeight: true, run: (context) async {
      await _tapVisible(tester, find.text('Stats'));
      await _tapVisible(tester, find.text('Activity details'));
      expect(find.bySemanticsLabel('Est. gross calories, unavailable'),
          findsOneWidget);
      context.now = context.now.add(const Duration(seconds: 5));
      await tester.pump(const Duration(seconds: 1));
      context.fix(latitude: 14.5995, accuracy: 5, secondsAgo: 3);
      await tester.pump();
      context.fix(latitude: 14.6000, accuracy: 5, secondsAgo: 1);
      await tester.pump();
      expect(find.textContaining(' kcal', findRichText: true), findsOneWidget);
      expect(find.bySemanticsLabel('Est. gross calories, unavailable'),
          findsNothing);
      expect(find.bySemanticsLabel('Avg. pace, unavailable'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  if (const bool.fromEnvironment('RECORDING_CAPTURE')) {
    for (final (width, height, scale, brightness, suffix) in [
      (390.0, 844.0, 1.0, Brightness.light, 'light'),
      (390.0, 844.0, 1.0, Brightness.dark, 'dark'),
      (320.0, 640.0, 1.0, Brightness.light, 'narrow'),
      (320.0, 560.0, 2.0, Brightness.dark, 'large-text-paused'),
    ]) {
      testWidgets('renders recording preview at $suffix', (tester) async {
        await _withRecording(tester,
            width: width,
            height: height,
            scale: scale,
            brightness: brightness,
            recordingMode: 'plan_route', run: (context) async {
          context.fix(latitude: 14.5995, accuracy: 5, secondsAgo: 8);
          await tester.pump();
          context.fix(latitude: 14.6000, accuracy: 5, secondsAgo: 1);
          await tester.pumpAndSettle();
          for (var frame = 0; frame < 5; frame++) {
            await tester.runAsync(
                () => Future<void>.delayed(const Duration(milliseconds: 150)));
            await tester.pumpAndSettle();
          }
          if (scale > 1) await _tapVisible(tester, find.text('Pause'));
          for (final mode in ['Map', 'Stats']) {
            if (mode == 'Stats') await _tapVisible(tester, find.text(mode));
            await tester.runAsync(() async {
              final boundary = context.boundary.currentContext!
                  .findRenderObject() as RenderRepaintBoundary;
              final image = await boundary.toImage();
              final data =
                  await image.toByteData(format: ui.ImageByteFormat.png);
              final directory = Directory('build/recording-review')
                ..createSync(recursive: true);
              File('${directory.path}/recording-${mode.toLowerCase()}-$suffix.png')
                  .writeAsBytesSync(data!.buffer.asUint8List());
              image.dispose();
            });
          }
        });
      });
    }
  }
}

Future<void> _tapVisible(WidgetTester tester, Finder finder) async {
  await Scrollable.ensureVisible(tester.element(finder), alignment: 0.5);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> _loadPreviewFonts() async {
  var sdk = File(Platform.resolvedExecutable).parent;
  while (sdk.parent.path != sdk.path) {
    final icons = File(
        '${sdk.path}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
    if (icons.existsSync()) {
      await (FontLoader('MaterialIcons')
            ..addFont(SynchronousFuture(
                ByteData.sublistView(icons.readAsBytesSync()))))
          .load();
      break;
    }
    sdk = sdk.parent;
  }
  // Use local fallback fonts for preview text with network fonts disabled.
  for (final (family, filename) in [
    ('Manrope', 'arialbd.ttf'),
    ('Inter', 'arial.ttf')
  ]) {
    final file = File('C:/Windows/Fonts/$filename');
    if (file.existsSync()) {
      await (FontLoader(family)
            ..addFont(SynchronousFuture(
                ByteData.sublistView(file.readAsBytesSync()))))
          .load();
    }
  }
}

class _RecordingFixture {
  DateTime now = DateTime.now().toUtc();
  int permissionChecks = 0;
  int streamStarts = 0;
  final boundary = GlobalKey();
  late MockStreamHandlerEventSink _positions;
  RouteSettings? review;

  void fix(
      {required double latitude,
      required double accuracy,
      required int secondsAgo}) {
    _positions.success({
      'latitude': latitude,
      'longitude': 120.9802,
      'accuracy': accuracy,
      'timestamp': DateTime.now()
          .subtract(Duration(seconds: secondsAgo))
          .millisecondsSinceEpoch,
    });
  }
}

Future<void> _withRecording(
  WidgetTester tester, {
  double width = 390,
  double height = 844,
  double scale = 1,
  String activity = 'jogging',
  Brightness brightness = Brightness.light,
  bool hasProfileWeight = false,
  bool autoStart = true,
  bool imperial = false,
  bool gpsEnabled = true,
  double targetDistanceKm = 5,
  String recordingMode = 'free_recording',
  required Future<void> Function(_RecordingFixture) run,
}) async {
  final fixture = _RecordingFixture();
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(_location, (call) async {
    fixture.permissionChecks++;
    return switch (call.method) {
      'isLocationServiceEnabled' => gpsEnabled,
      'checkPermission' => 2,
      _ => null,
    };
  });
  messenger.setMockStreamHandler(
    _locationUpdates,
    MockStreamHandler.inline(onListen: (_, events) {
      fixture.streamStarts++;
      fixture._positions = events;
    }),
  );
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, height);
  tester.view.padding = const FakeViewPadding(top: 24, bottom: 24);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetPadding);
  addTearDown(() => messenger.setMockMethodCallHandler(_location, null));
  SharedPreferences.setMockInitialValues({
    if (imperial) 'unitSystem': 'imperial',
    if (hasProfileWeight) ...{'token': 'widget-test-token', 'weight': 65.0},
  });

  final auth = AuthService();
  await auth.initialized;
  addTearDown(auth.dispose);
  await http.runWithClient(() async {
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: auth),
        ChangeNotifierProvider(create: (_) => UnitPreferences()),
      ],
      child: RepaintBoundary(
        key: fixture.boundary,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.buildTheme(
              brightness: brightness, useGoogleFonts: false),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          home: ActiveTrackingScreen(
              route: recordingMode == 'plan_route'
                  ? PathRoute.fromJson({
                      'targetDistanceKm': targetDistanceKm,
                      'distanceKm': 4.29,
                      'geometry': {
                        'coordinates': [
                          [120.980, 14.599],
                          [120.980, 14.603],
                          [120.982, 14.603]
                        ]
                      }
                    })
                  : null,
              activity: activity,
              now: () => fixture.now,
              recordingMode: recordingMode),
          onGenerateRoute: (settings) {
            fixture.review = settings;
            return MaterialPageRoute<void>(
              builder: (_) =>
                  const Scaffold(body: Text('Recording review fixture')),
            );
          },
        ),
      ),
    ));
    try {
      await tester.pumpAndSettle();
      if (autoStart && recordingMode == 'free_recording') {
        await _tapVisible(tester, find.text('Start'));
      }
      await run(fixture);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
    }
  },
      () => MockClient((request) async {
            if (request.url.path == '/api/health') {
              return request.url.host == 'fixture.trycloudflare.com' ||
                      request.url.host == Uri.parse(ApiConfig.baseUrl).host
                  ? http.Response(
                      '{"status":"ok","service":"karipa-backend"}', 200)
                  : http.Response('{}', 404);
            }
            if (request.url.path.endsWith('/api/tunnel')) {
              return http.Response(
                  '{"success":true,"url":"https://fixture.trycloudflare.com"}',
                  200);
            }
            final tile = File(
                'build/route-preview-tile-${request.url.pathSegments.join('-')}');
            return http.Response.bytes(
                const bool.fromEnvironment('RECORDING_CAPTURE') &&
                        tile.existsSync()
                    ? tile.readAsBytesSync()
                    : _testTile,
                200,
                headers: {'content-type': 'image/png'});
          }));
}
