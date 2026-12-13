import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show SemanticsAction;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:karipa/screens/route_planning_screen.dart';
import 'package:karipa/theme/app_theme.dart';
import 'package:karipa/theme/design_tokens.dart';

void main() {
  testWidgets('distance slider and presets remain accessible on small screens',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 800);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(
            sliderTheme:
                AppTheme.buildTheme(useGoogleFonts: false).sliderTheme),
        home: const RoutePlanningScreen(activity: 'walking'),
      ),
    );
    await tester.pumpAndSettle();

    final sliderFinder = find.byType(Slider);
    final slider = tester.widget<Slider>(sliderFinder);
    expect(tester.getSize(sliderFinder).height, greaterThanOrEqualTo(48));
    expect(slider.min, 3.0);
    expect(slider.max, 30.0);
    expect(slider.divisions, 54);
    expect(slider.value, 3.0);
    expect(find.text('3.0 km'), findsOneWidget);
    expect(slider.semanticFormatterCallback?.call(3.0), '3.0 kilometers');
    expect(slider.semanticFormatterCallback?.call(30.0), '30.0 kilometers');
    final sliderSemantics = tester.getSemantics(sliderFinder);
    expect(sliderSemantics.getSemanticsData().label, 'Target distance');
    expect(find.bySemanticsLabel('Selected distance'), findsOneWidget);
    expect(
      tester
          .getSemantics(find.bySemanticsLabel('Selected distance'))
          .getSemanticsData()
          .value,
      '3.0 kilometers',
    );

    const visibleNarrowScreenPresetsKm = [3, 15, 30];
    final presetRects = <Rect>[];
    final layoutRect = tester.getRect(
      find
          .ancestor(of: sliderFinder, matching: find.byType(LayoutBuilder))
          .first,
    );
    for (final distance in visibleNarrowScreenPresetsKm) {
      final preset = find.text('$distance km').last;
      expect(preset, findsOneWidget);
      final rect = tester.getRect(preset);
      presetRects.add(rect);
      expect(rect.left, greaterThanOrEqualTo(0));
      expect(rect.right, lessThanOrEqualTo(320));
      expect(tester.widget<Text>(preset).maxLines, 1);
      expect(
        tester.getSemantics(preset).getSemanticsData().flagsCollection.isButton,
        isFalse,
      );
    }
    for (final hiddenDistance in [20, 25]) {
      expect(find.text('$hiddenDistance km'), findsNothing);
    }
    expect(
      presetRects[0].center.dy,
      closeTo(presetRects[1].center.dy, 0.1),
    );
    expect(
      presetRects[1].center.dy,
      closeTo(presetRects[2].center.dy, 0.1),
    );
    for (var first = 0; first < presetRects.length; first++) {
      for (var second = first + 1; second < presetRects.length; second++) {
        expect(
          presetRects[first]
              .inflate(4)
              .overlaps(presetRects[second].inflate(4)),
          isFalse,
        );
      }
    }

    await tester.tapAt(
      tester.getCenter(find.text('15 km')),
    );
    await tester.pumpAndSettle();
    expect(tester.widget<Slider>(sliderFinder).value, 3.0);

    final controlTheme = tester.widget<SliderTheme>(find.byType(SliderTheme));
    expect(controlTheme.data.activeTrackColor, KaripaPalette.veniceBlue);
    expect(controlTheme.data.thumbColor, KaripaPalette.veniceBlue);
    expect(find.byType(TextButton), findsWidgets);
    expect(find.byType(ChoiceChip), findsNWidgets(3));

    final maximumMarkerWidth =
        presetRects.map((rect) => rect.width).reduce((first, second) {
      return math.max(first, second).toDouble();
    });
    final sliderInset = math.max(24.0, maximumMarkerWidth / 2);
    final expectedLabelCenters = visibleNarrowScreenPresetsKm.map((distance) {
      final normalizedValue = (distance - 3) / 27;
      return layoutRect.left +
          sliderInset +
          6 +
          normalizedValue * (layoutRect.width - 2 * sliderInset - 12);
    }).toList(growable: false);
    for (var index = 0; index < presetRects.length; index++) {
      expect(presetRects[index].center.dx,
          closeTo(expectedLabelCenters[index], 1));
    }

    final sliderRect = tester.getRect(sliderFinder);
    await tester.tapAt(Offset(sliderRect.center.dx, sliderRect.top + 2));
    await tester.pumpAndSettle();
    final tappedValue = tester.widget<Slider>(sliderFinder).value;
    expect(tappedValue, greaterThan(10.0));
    expect(
      (tappedValue - 3.0) / 0.5,
      closeTo(((tappedValue - 3.0) / 0.5).roundToDouble(), 0.00001),
    );

    final drag = await tester.startGesture(sliderRect.center);
    await drag.moveBy(const Offset(1000, 0));
    await tester.pump(const Duration(milliseconds: 200));
    expect(tester.widget<Slider>(sliderFinder).value, 30.0);
    expect(tester.widget<Slider>(sliderFinder).label, '30.0 km');
    expect(find.text('30.0 km'), findsOneWidget);
    await drag.up();
    await tester.pumpAndSettle();

    final sliderFocus = tester.widget<FocusableActionDetector>(find.descendant(
        of: sliderFinder, matching: find.byType(FocusableActionDetector)));
    sliderFocus.focusNode!.requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    expect(tester.widget<Slider>(sliderFinder).value, 29.5);
    tester.semantics.performAction(
      find.semantics.byAction(SemanticsAction.increase),
      SemanticsAction.increase,
    );
    await tester.pumpAndSettle();
    expect(tester.widget<Slider>(sliderFinder).value, 30.0);
    await tester
        .tapAt(Offset(presetRects.first.center.dx, sliderRect.center.dy));
    await tester.pumpAndSettle();
    expect(tester.widget<Slider>(sliderFinder).value, 3.0);
    await tester
        .tapAt(Offset(presetRects.last.center.dx, sliderRect.center.dy));
    await tester.pumpAndSettle();
    expect(tester.widget<Slider>(sliderFinder).value, 30.0);
    await tester.ensureVisible(find.text('Prioritize Sidewalks & Trails'));
    await tester.pumpAndSettle();
    await tester
        .ensureVisible(find.widgetWithText(ElevatedButton, 'Generate Routes'));
    await tester.pumpAndSettle();
    final actionTop = tester
        .getTopLeft(find.widgetWithText(ElevatedButton, 'Generate Routes'))
        .dy;
    final preferenceBottom =
        tester.getBottomLeft(find.text('Prioritize Sidewalks & Trails')).dy;
    expect(actionTop - preferenceBottom, greaterThanOrEqualTo(20));
    expect(tester.takeException(), isNull);
  }, semanticsEnabled: true);

  for (final brightness in Brightness.values) {
    for (final (size, scale, highContrast) in [
      (const Size(320, 640), 2.0, false),
      (const Size(320, 640), 1.0, false),
      (const Size(390, 844), 1.0, false),
      (const Size(640, 320), 2.0, true),
    ]) {
      testWidgets(
          'slider labels and contrast at $size text $scale ${brightness.name}',
          (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = size;
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);
        final theme =
            AppTheme.buildTheme(brightness: brightness, useGoogleFonts: false);
        await tester.pumpWidget(MaterialApp(
          theme: theme,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(scale),
              highContrast: highContrast,
            ),
            child: child!,
          ),
          home: const RoutePlanningScreen(activity: 'walking'),
        ));
        await tester.pumpAndSettle();
        final slider = find.byType(Slider);
        await tester.ensureVisible(slider);
        await tester.pumpAndSettle();
        final layout = find
            .ancestor(of: slider, matching: find.byType(LayoutBuilder))
            .first;
        final markers = find.descendant(
          of: layout,
          matching: find.byType(AnimatedScale),
        );
        final bounds = tester.getRect(layout);
        final sliderInset =
            (tester.widget<Slider>(slider).padding! as EdgeInsets).left;
        final travelStart = bounds.left + sliderInset + 6;
        final travelWidth = bounds.width - 2 * (sliderInset + 6);
        final distances = <int>[];
        for (final marker in markers.evaluate()) {
          final text = find.descendant(
              of: find.byWidget(marker.widget), matching: find.byType(Text));
          final distance =
              int.parse(tester.widget<Text>(text).data!.split(' ').first);
          distances.add(distance);
          final rect = tester.getRect(text);
          expect(rect.left, greaterThanOrEqualTo(bounds.left));
          expect(rect.right, lessThanOrEqualTo(bounds.right));
          expect(rect.center.dx,
              closeTo(travelStart + (distance - 3) / 27 * travelWidth, 0.1));
        }
        expect(distances, containsAll([3, 30]));
        if (scale == 1 && size.width == 390) expect(distances, contains(15));

        final scheme = theme.colorScheme;
        final control =
            tester.widget<SliderTheme>(find.byType(SliderTheme)).data;
        final card = scheme.surfaceContainerLow;
        final rail = Color.alphaBlend(control.inactiveTrackColor!, card);
        expect(control.inactiveTrackColor!.a == 1, highContrast);
        for (final (foreground, background) in [
          (control.activeTrackColor!, rail),
          (control.thumbColor!, card),
          (control.inactiveTickMarkColor!, rail),
          (highContrast ? scheme.onSurface : scheme.outline, rail),
          (highContrast ? scheme.onSurface : scheme.outline, card),
          (control.activeTickMarkColor!, control.activeTrackColor!),
          (scheme.onPrimary, control.thumbColor!),
        ]) {
          expect(_contrast(foreground, background), greaterThanOrEqualTo(3));
        }
        for (final (foreground, background) in [
          (scheme.onSurface, card),
          (scheme.onSurfaceVariant, card),
          (scheme.primary, card),
          (
            control.valueIndicatorTextStyle!.color!,
            control.valueIndicatorColor!
          ),
        ]) {
          expect(_contrast(foreground, background), greaterThanOrEqualTo(4.5));
        }

        final lastPreference = find.widgetWithText(
            SwitchListTile, 'Prioritize Sidewalks & Trails');
        await Scrollable.ensureVisible(tester.element(lastPreference),
            alignment: 1);
        await tester.pumpAndSettle();
        final viewport = tester.getRect(find.byType(SingleChildScrollView));
        final row = tester.getRect(lastPreference);
        if (scale == 1) {
          expect(row.top, greaterThanOrEqualTo(viewport.top - 0.1));
        }
        expect(row.bottom, lessThanOrEqualTo(viewport.bottom + 0.1));
        expect(
            viewport.bottom,
            lessThanOrEqualTo(tester
                .getTopLeft(
                    find.widgetWithText(ElevatedButton, 'Generate Routes'))
                .dy));
        expect(tester.takeException(), isNull);
      });
    }
  }

  for (final scale in [1.0, 2.0]) {
    testWidgets(
        'Generate Routes clears the keyboard and retains its loading state at text $scale',
        (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 640);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetViewInsets);
      const location = MethodChannel('flutter.baseflow.com/geolocator');
      final serviceEnabled = Completer<bool>();
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        location,
        (call) => serviceEnabled.future,
      );
      addTearDown(() => tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(location, null));
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.buildTheme(useGoogleFonts: false),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: const RoutePlanningScreen(activity: 'cycling'),
      ));
      await tester.pumpAndSettle();

      final custom = find.text('Enter a custom distance');
      await tester.ensureVisible(custom);
      await tester.tap(custom);
      await tester.pumpAndSettle();
      final field = find.byType(TextField);
      await tester.ensureVisible(field);
      await tester.enterText(field, '42.5');
      tester.view.viewInsets = const FakeViewPadding(bottom: 220);
      await tester.pumpAndSettle();
      expect(tester.testTextInput.isVisible, isTrue);

      final preference =
          find.widgetWithText(SwitchListTile, 'Cycling Infrastructure');
      final scroll = Scrollable.of(tester.element(preference)).position;
      scroll.jumpTo(scroll.maxScrollExtent);
      await tester.pumpAndSettle();
      final action = find.widgetWithText(ElevatedButton, 'Generate Routes');
      final actionRect = tester.getRect(action);
      expect(action.hitTestable(), findsOneWidget);
      expect(actionRect.bottom, lessThanOrEqualTo(640 - 220));
      expect(tester.getRect(preference).bottom, lessThan(actionRect.top));
      if (scale == 1) {
        expect(
            tester.getRect(preference).top,
            greaterThanOrEqualTo(
                tester.getTopLeft(find.byType(SingleChildScrollView)).dy));
      }
      expect(find.descendant(of: action, matching: find.byType(Icon)),
          findsNothing);

      await tester.tap(action);
      await tester.pump();
      final loading =
          find.widgetWithText(ElevatedButton, 'Generating & Ranking Routes...');
      expect(loading.hitTestable(), findsOneWidget);
      expect(
          find.descendant(
              of: loading, matching: find.byType(CircularProgressIndicator)),
          findsOneWidget);
      expect(tester.widget<ElevatedButton>(loading).onPressed, isNull);
      expect(tester.widget<Slider>(find.byType(Slider)).onChanged, isNull);
      expect(tester.widget<TextField>(field).enabled, isFalse);
      // The platform dismisses the keyboard after Generate Routes unfocuses it.
      expect(tester.testTextInput.isVisible, isFalse);
      await tester.pumpWidget(const SizedBox.shrink());
      serviceEnabled.complete(false);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('slider snaps to stops and gives one haptic per snap',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 800);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final hapticCalls = <MethodCall>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'HapticFeedback.vibrate') hapticCalls.add(call);
        return null;
      },
    );
    addTearDown(() {
      tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null);
    });

    await tester.pumpWidget(
      const MaterialApp(home: RoutePlanningScreen(activity: 'walking')),
    );
    await tester.pumpAndSettle();

    final sliderFinder = find.byType(Slider);
    final sliderRect = tester.getRect(sliderFinder);
    final layoutRect = tester.getRect(
      find
          .ancestor(of: sliderFinder, matching: find.byType(LayoutBuilder))
          .first,
    );
    const targetValue = 14.5;
    const targetPosition = (targetValue - 3) / 27;
    final targetX = layoutRect.left +
        24 +
        6 +
        targetPosition * (layoutRect.width - 48 - 12);

    await tester.tapAt(Offset(targetX, sliderRect.center.dy));
    await tester.pump(const Duration(milliseconds: 100));

    expect(tester.widget<Slider>(sliderFinder).value, 15.0);
    expect(hapticCalls, hasLength(1));
    expect(
      hapticCalls.single.arguments,
      'HapticFeedbackType.selectionClick',
    );
    final selectedMarker = find.text('15 km');
    final selectedMarkerScale = find.ancestor(
      of: selectedMarker,
      matching: find.byType(AnimatedScale),
    );
    expect(
      tester.widget<AnimatedScale>(selectedMarkerScale).scale,
      1.12,
    );

    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();
    expect(tester.widget<AnimatedScale>(selectedMarkerScale).scale, 1.0);

    final nextStepX =
        layoutRect.left + 24 + 6 + (12.5 / 27) * (layoutRect.width - 48 - 12);
    await tester.tapAt(
      Offset(nextStepX, sliderRect.center.dy),
    );
    await tester.pumpAndSettle();
    expect(tester.widget<Slider>(sliderFinder).value, 15.5);
    expect(hapticCalls, hasLength(1));
  });

  testWidgets('custom distances validate and override the standard slider',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 900);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      const MaterialApp(home: RoutePlanningScreen(activity: 'walking')),
    );
    await tester.pumpAndSettle();

    final fieldFinder = find.byType(TextField);
    await tester.ensureVisible(find.text('Enter a custom distance'));
    await tester.tap(find.text('Enter a custom distance'));
    await tester.pumpAndSettle();
    final field = tester.widget<TextField>(fieldFinder);
    expect(field.decoration?.labelText, 'Custom distance (km)');
    expect(field.keyboardType,
        const TextInputType.numberWithOptions(decimal: true));
    expect(
      find.text('30.5?100 km, in 0.5 km steps.'),
      findsOneWidget,
    );
    final sliderFinder = find.byType(Slider);
    final buttonFinder = find.widgetWithText(ElevatedButton, 'Generate Routes');

    await tester.enterText(fieldFinder, '30');
    await tester.pumpAndSettle();
    expect(find.text('Enter a distance greater than 30 km.'), findsOneWidget);
    expect(tester.widget<Slider>(sliderFinder).onChanged, isNull);
    expect(tester.widget<ElevatedButton>(buttonFinder).onPressed, isNull);

    await tester.enterText(fieldFinder, 'not a number');
    await tester.pumpAndSettle();
    expect(find.text('Enter a valid number of kilometers.'), findsOneWidget);

    await tester.enterText(fieldFinder, '30.25');
    await tester.pumpAndSettle();
    expect(
      find.text('Use 0.5 km increments, such as 30.5 km.'),
      findsOneWidget,
    );

    await tester.enterText(fieldFinder, '101');
    await tester.pumpAndSettle();
    expect(find.text('Maximum custom distance is 100 km.'), findsOneWidget);

    await tester.enterText(fieldFinder, '42.5');
    await tester.pumpAndSettle();
    expect(find.text('42.5 km'), findsOneWidget);
    expect(tester.widget<Slider>(sliderFinder).value, 3.0);
    expect(tester.widget<Slider>(sliderFinder).onChanged, isNull);
    expect(
        find.text('Custom target active; standard slider covers 3 to 30 km.'),
        findsOneWidget);
    expect(tester.widget<ElevatedButton>(buttonFinder).onPressed, isNotNull);
    expect(
      tester
          .getSemantics(find.bySemanticsLabel('Selected distance'))
          .getSemanticsData()
          .value,
      '42.5 kilometers, custom target active',
    );

    await tester.enterText(fieldFinder, '100');
    await tester.pumpAndSettle();
    expect(find.text('100.0 km'), findsOneWidget);
    expect(tester.widget<ElevatedButton>(buttonFinder).onPressed, isNotNull);
    expect(
      tester
          .getSemantics(find.bySemanticsLabel('Selected distance'))
          .getSemanticsData()
          .value,
      '100.0 kilometers, custom target active',
    );

    await tester.enterText(fieldFinder, '');
    await tester.pumpAndSettle();
    expect(find.text('3.0 km'), findsOneWidget);
    expect(tester.widget<Slider>(sliderFinder).onChanged, isNotNull);
  }, semanticsEnabled: true);
}

double _contrast(Color first, Color second) {
  final a = first.computeLuminance();
  final b = second.computeLuminance();
  return (math.max(a, b) + 0.05) / (math.min(a, b) + 0.05);
}
