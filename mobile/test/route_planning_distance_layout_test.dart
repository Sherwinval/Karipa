import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show Tristate;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:karipa/screens/route_planning_screen.dart';
import 'package:karipa/theme/app_theme.dart';

final _field = find.byType(TextField);
final _generate = find.widgetWithText(ElevatedButton, 'Generate Routes');
const _location = MethodChannel('flutter.baseflow.com/geolocator');
const _emptyError = 'Enter a target distance.';
const _numberError = 'Enter a valid distance.';
const _decimalError = 'Enter a digit after the decimal separator.';
const _rangeError = 'Enter a distance from 3 to 100 km.';
const _precisionError = 'Use 0.5 km steps, such as 4.5 km.';

Future<void> _mount(
  WidgetTester tester, {
  Size size = const Size(320, 640),
  double scale = 1,
  Brightness brightness = Brightness.light,
  String activity = 'running',
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetViewInsets);
  await tester.pumpWidget(MaterialApp(
    theme: AppTheme.buildTheme(brightness: brightness, useGoogleFonts: false),
    builder: (context, child) => MediaQuery(
      data:
          MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
      child: child!,
    ),
    home: RoutePlanningScreen(activity: activity),
  ));
  await tester.pumpAndSettle();
}

TextField _distanceField(WidgetTester tester) =>
    tester.widget<TextField>(_field);

void main() {
  testWidgets('the single distance field is editable and labeled on arrival',
      (tester) async {
    await _mount(tester, activity: 'walking');

    final field = _distanceField(tester);
    expect(field.controller!.text, '3.0');
    expect(field.focusNode!.hasFocus, isFalse);
    expect(field.keyboardType,
        const TextInputType.numberWithOptions(decimal: true));
    expect(field.textInputAction, TextInputAction.done);
    final label = find.text('Target distance');
    final unit = find.text('km');
    final presets = find.byType(ChoiceChip);
    expect(label, findsOneWidget);
    expect(unit, findsOneWidget);
    expect(tester.getRect(label).bottom, lessThan(tester.getRect(_field).top));
    expect(tester.getRect(_field).bottom,
        lessThan(tester.getRect(presets.first).top));
    expect(tester.getRect(presets.last).bottom,
        lessThan(tester.getRect(find.text('Estimated time')).top));
    expect(find.byType(Slider), findsNothing);
    expect(find.byType(TextButton), findsNothing);

    final editable = tester.getSemantics(find.byType(EditableText));
    expect(editable.label, 'Target distance in kilometers');
    expect(editable.value, '3.0');
    final preset = find.text('3 km');
    expect(
        tester
            .getSemantics(preset)
            .getSemanticsData()
            .flagsCollection
            .isSelected,
        Tristate.isTrue);

    await tester.tap(unit);
    await tester.pumpAndSettle();
    expect(field.focusNode!.hasFocus, isTrue);
    await tester.enterText(_field, '');
    expect(find.text(_emptyError), findsNothing);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(field.focusNode!.hasFocus, isFalse);
    expect(find.text(_emptyError), findsOneWidget);
    expect(unit, findsOneWidget);
    expect(label, findsOneWidget);
  }, semanticsEnabled: true);

  for (final brightness in Brightness.values) {
    testWidgets('presets wrap and retain contrast at 200% text in $brightness',
        (tester) async {
      await _mount(tester, scale: 2, brightness: brightness);
      final presets = find.byType(ChoiceChip);
      expect(presets, findsNWidgets(4));
      final fieldBounds = tester.getRect(_field);
      final chipRows = <double>{};
      for (final element in presets.evaluate()) {
        final chip = find.byWidget(element.widget);
        final bounds = tester.getRect(chip);
        chipRows.add(bounds.top);
        expect(bounds.height, greaterThanOrEqualTo(48));
        expect(bounds.left, greaterThanOrEqualTo(fieldBounds.left));
        expect(bounds.right, lessThanOrEqualTo(fieldBounds.right));
      }
      expect(chipRows, hasLength(greaterThan(1)));
      expect(tester.getRect(find.text('Estimated time')).bottom,
          lessThan(tester.getRect(find.text('~18 min')).top));

      final field = _distanceField(tester);
      final theme = Theme.of(tester.element(_field));
      final fill = field.decoration!.fillColor!;
      expect(_contrast(field.style!.color!, fill), greaterThanOrEqualTo(4.5));
      final decoration = theme.inputDecorationTheme;
      expect(_contrast(decoration.enabledBorder!.borderSide.color, fill),
          greaterThanOrEqualTo(3));
      expect(_contrast(decoration.focusedBorder!.borderSide.color, fill),
          greaterThanOrEqualTo(3));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('valid edits update estimates and boundaries stay exact',
      (tester) async {
    await _mount(tester);
    for (final (text, estimate) in [
      ('3', '~18 min'),
      ('4.5', '~27 min'),
      ('30', '~3 hr'),
      ('30.5', '~3 hr 3 min'),
      ('100.000', '~10 hr'),
    ]) {
      await tester.enterText(_field, text);
      await tester.pumpAndSettle();
      expect(_distanceField(tester).controller!.text, text);
      expect(find.text(estimate), findsOneWidget);
      expect(_distanceField(tester).decoration!.errorText, isNull);
    }

    for (final (text, error) in [
      ('4.', _decimalError),
      ('invalid', _numberError),
      ('4.25', _precisionError),
      ('4.5000000000000000001', _precisionError),
      ('2.5', _rangeError),
      ('100.0000000000000000001', _rangeError),
      ('100.5', _rangeError),
    ]) {
      await tester.enterText(_field, text);
      await tester.pumpAndSettle();
      expect(_distanceField(tester).controller!.text, text);
      expect(_distanceField(tester).decoration!.errorText, isNull);
      expect(find.text('~10 hr'), findsNothing);
      _distanceField(tester).focusNode!.unfocus();
      await tester.pumpAndSettle();
      expect(find.text(error), findsOneWidget);
    }
  });

  testWidgets('invalid Generate focuses the field and never starts location',
      (tester) async {
    var locationCalls = 0;
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(_location, (_) async {
      locationCalls++;
      return false;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(_location, null));
    await _mount(tester, size: const Size(640, 360), scale: 2);
    await tester.enterText(_field, '10');
    await tester.pumpAndSettle();
    expect(find.text('~1 hr'), findsOneWidget);
    await tester.enterText(_field, '');
    tester.view.viewInsets = const FakeViewPadding(bottom: 200);
    await tester.pumpAndSettle();
    await tester.ensureVisible(_generate);
    await tester.pumpAndSettle();
    expect(_generate.hitTestable(), findsOneWidget);
    expect(tester.getRect(_generate).bottom, lessThanOrEqualTo(160));

    await tester.tap(_generate);
    await tester.pumpAndSettle();
    expect(locationCalls, 0);
    expect(_distanceField(tester).focusNode!.hasFocus, isTrue);
    expect(_distanceField(tester).controller!.text, isEmpty);
    expect(find.text('~1 hr'), findsNothing);
    await tester.ensureVisible(find.text(_emptyError));
    await tester.pumpAndSettle();
    expect(find.text(_emptyError).hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);

    final replacement = find.widgetWithText(ChoiceChip, '~42.5K');
    await tester.ensureVisible(replacement);
    await tester.pumpAndSettle();
    await tester.tap(replacement);
    await tester.pumpAndSettle();
    expect(_distanceField(tester).controller!.text, '42.5');
    expect(find.text(_emptyError), findsNothing);
  });

  for (final scale in [1.0, 2.0]) {
    testWidgets('generation dismisses the keyboard and locks edits at $scale',
        (tester) async {
      final serviceEnabled = Completer<bool>();
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
          _location, (_) => serviceEnabled.future);
      addTearDown(() => messenger.setMockMethodCallHandler(_location, null));
      await _mount(tester, scale: scale, activity: 'cycling');
      await tester.enterText(_field, '42.5');
      tester.view.viewInsets = const FakeViewPadding(bottom: 220);
      await tester.pumpAndSettle();
      expect(tester.testTextInput.isVisible, isTrue);

      final preference =
          find.widgetWithText(SwitchListTile, 'Cycling Infrastructure');
      final scroll = Scrollable.of(tester.element(preference)).position;
      scroll.jumpTo(scroll.maxScrollExtent);
      await tester.pumpAndSettle();
      expect(_generate.hitTestable(), findsOneWidget);
      final actionBounds = tester.getRect(_generate);
      expect(actionBounds.bottom, lessThanOrEqualTo(640 - 220));
      expect(tester.getRect(preference).bottom, lessThan(actionBounds.top));

      await tester.tap(_generate);
      await tester.pump();
      final loading =
          find.widgetWithText(ElevatedButton, 'Generating & Ranking Routes...');
      expect(loading.hitTestable(), findsOneWidget);
      expect(
          find.descendant(
              of: loading, matching: find.byType(CircularProgressIndicator)),
          findsOneWidget);
      expect(tester.widget<ElevatedButton>(loading).onPressed, isNull);
      expect(_distanceField(tester).enabled, isFalse);
      expect(
          tester
              .widgetList<ChoiceChip>(find.byType(ChoiceChip))
              .every((chip) => chip.onSelected == null),
          isTrue);
      expect(tester.testTextInput.isVisible, isFalse);

      await tester.pumpWidget(const SizedBox.shrink());
      serviceEnabled.complete(false);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }
}

double _contrast(Color first, Color second) {
  final a = first.computeLuminance();
  final b = second.computeLuminance();
  return (math.max(a, b) + 0.05) / (math.min(a, b) + 0.05);
}
