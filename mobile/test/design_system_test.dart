import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:karipa/theme/app_theme.dart';
import 'package:karipa/theme/design_tokens.dart';
import 'package:karipa/theme/map_polyline_style.dart';
import 'package:karipa/widgets/activity_selection_card.dart';
import 'package:karipa/widgets/karipa_button.dart';
import 'package:karipa/widgets/karipa_feedback.dart';
import 'package:karipa/widgets/metric_tile.dart';
import 'package:karipa/widgets/route_recommendation_card.dart';
import 'package:karipa/widgets/section_heading.dart';
import 'package:karipa/widgets/status_badge.dart';

double contrast(Color a, Color b) {
  final l1 = a.computeLuminance();
  final l2 = b.computeLuminance();
  return ((l1 > l2 ? l1 : l2) + 0.05) / ((l1 > l2 ? l2 : l1) + 0.05);
}

ThemeData testTheme(Brightness brightness) =>
    AppTheme.buildTheme(brightness: brightness, useGoogleFonts: false);

Future<void> showComponent(
  WidgetTester tester,
  Widget child, {
  double width = 320,
  double textScale = 1,
  Brightness brightness = Brightness.light,
  bool reduceMotion = false,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, 900);
  await tester.pumpWidget(MaterialApp(
    theme: testTheme(brightness),
    home: Builder(
        builder: (context) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                textScaler: TextScaler.linear(textScale),
                disableAnimations: reduceMotion,
              ),
              child: Scaffold(
                  body: SafeArea(
                      child: SingleChildScrollView(
                padding: EdgeInsets.all(AppSpacing.pageMargin(width)),
                child: child,
              ))),
            )),
  ));
  await tester.pump();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final brightness in Brightness.values) {
    test('${brightness.name}: semantic pairs and control states have contrast',
        () {
      final theme = testTheme(brightness);
      final c = theme.colorScheme;
      final pairs = <(Color, Color)>[
        (c.primary, c.onPrimary),
        (c.primaryContainer, c.onPrimaryContainer),
        (c.secondary, c.onSecondary),
        (c.secondaryContainer, c.onSecondaryContainer),
        (c.tertiary, c.onTertiary),
        (c.tertiaryContainer, c.onTertiaryContainer),
        (c.surface, c.onSurface),
        (c.surfaceContainerLow, c.onSurface),
        (c.surfaceContainerLow, c.primary),
        (c.surfaceContainerLow, c.onSurfaceVariant),
        (c.surface, c.primary),
        (c.surface, c.onSurfaceVariant),
        (c.error, c.onError),
        (c.errorContainer, c.onErrorContainer),
        (c.inverseSurface, c.onInverseSurface),
        (c.primaryFixed, c.onPrimaryFixed),
        (c.primaryFixedDim, c.onPrimaryFixedVariant),
        (c.secondaryFixed, c.onSecondaryFixed),
        (c.secondaryFixedDim, c.onSecondaryFixedVariant),
        (c.tertiaryFixed, c.onTertiaryFixed),
        (c.tertiaryFixedDim, c.onTertiaryFixedVariant),
      ];
      for (final (fill, ink) in pairs) {
        expect(contrast(fill, ink), greaterThanOrEqualTo(4.5));
      }
      for (final background in [c.surface, c.surfaceContainerLow]) {
        final recommendation =
            KaripaGreenAccent.recommendation(background, brightness);
        expect(contrast(recommendation.surface, recommendation.foreground),
            greaterThanOrEqualTo(4.5));
        for (final accent in [
          KaripaGreenAccent.activityIcon(background, brightness),
          KaripaGreenAccent.supportingIcon(background, brightness),
          KaripaGreenAccent.activityHero(background, brightness),
        ]) {
          expect(contrast(accent.surface, accent.foreground),
              greaterThanOrEqualTo(3));
        }
      }
      for (final style in [
        theme.filledButtonTheme.style!,
        theme.outlinedButtonTheme.style!
      ]) {
        for (final states in [
          <WidgetState>{},
          {WidgetState.disabled},
          {WidgetState.focused}
        ]) {
          final fill = style.backgroundColor!.resolve(states)!;
          final ink = style.foregroundColor!.resolve(states)!;
          expect(contrast(fill, ink), greaterThanOrEqualTo(4.5));
          expect(style.minimumSize!.resolve(states)!.height,
              greaterThanOrEqualTo(48));
          expect(contrast(style.side!.resolve(states)!.color, c.surface),
              greaterThanOrEqualTo(3));
        }
      }
      final link = theme.textButtonTheme.style!;
      for (final state in [
        WidgetState.hovered,
        WidgetState.focused,
        WidgetState.pressed
      ]) {
        final overlay = link.overlayColor!.resolve({state})!;
        final background = Color.alphaBlend(overlay, c.primaryContainer);
        expect(contrast(c.primary, background), greaterThanOrEqualTo(4.5));
      }
      final tokens = theme.extension<KaripaColors>()!;
      expect(contrast(MapPolylineStyle.planned, MapPolylineStyle.plannedCasing),
          greaterThanOrEqualTo(3));
      expect(
          contrast(MapPolylineStyle.recorded, MapPolylineStyle.recordedCasing),
          greaterThanOrEqualTo(3));
      expect(
          contrast(c.outline, c.surfaceContainerLow), greaterThanOrEqualTo(3));
      expect(
          contrast(c.error, c.surfaceContainerLow), greaterThanOrEqualTo(4.5));
      expect(contrast(tokens.success, c.surfaceContainerLow),
          greaterThanOrEqualTo(4.5));
      expect(contrast(tokens.warning, c.surfaceContainerLow),
          greaterThanOrEqualTo(4.5));
      final selected = {WidgetState.selected};
      final switchTheme = theme.switchTheme;
      final track = switchTheme.trackColor!.resolve(selected)!;
      final thumb = switchTheme.thumbColor!.resolve(selected)!;
      final edge = switchTheme.trackOutlineColor!.resolve(selected)!;
      expect(track, c.tertiaryContainer);
      expect(thumb, c.onTertiaryContainer);
      expect(edge, c.primary);
      expect(contrast(track, thumb), greaterThanOrEqualTo(3));
      expect(contrast(edge, track), greaterThanOrEqualTo(3));
      expect(
        contrast(edge, c.surfaceContainerLow),
        greaterThanOrEqualTo(3),
      );

      final segmented = theme.segmentedButtonTheme.style!;
      expect(segmented.backgroundColor!.resolve(selected), track);
      expect(segmented.foregroundColor!.resolve(selected), thumb);
    });

    test('${brightness.name}: glass foregrounds hold up over varied content',
        () {
      final c = testTheme(brightness).colorScheme;
      final glass = KaripaNavigationMaterial.from(c);
      for (final content in [
        Colors.black,
        Colors.white,
        c.surface,
        c.surfaceContainerLow,
        c.primary,
        c.error,
      ]) {
        final surface = Color.alphaBlend(glass.tint, content);
        final selected = Color.alphaBlend(glass.selectionTint, surface);
        final highlight = Color.alphaBlend(glass.highlight, surface);
        final reflection = Color.alphaBlend(glass.reflection, surface);
        final selectedHighlight = Color.alphaBlend(glass.highlight, selected);
        for (final fill in [surface, highlight, reflection, glass.surface]) {
          expect(contrast(c.onSurface, fill), greaterThanOrEqualTo(4.5));
          expect(contrast(glass.icon, fill), greaterThanOrEqualTo(3));
        }
        for (final fill in [selected, selectedHighlight]) {
          expect(
              contrast(c.onTertiaryContainer, fill), greaterThanOrEqualTo(3));
        }
      }
    });

    for (final width in [320.0, 360.0, 412.0]) {
      testWidgets(
          '${brightness.name}: components fit ${width.toInt()}px at 200% text',
          (tester) async {
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final components = <Widget>[
          const SectionHeading(
              title: 'Make your next move',
              subtitle: 'Walking, jogging, running and cycling.'),
          KaripaButton(
              label: 'Choose your next activity',
              icon: Icons.arrow_forward,
              onPressed: () {}),
          KaripaButton.secondary(
              label: 'Explore route preferences', onPressed: () {}),
          const KaripaButton(
              label: 'Generating route', onPressed: null, isLoading: true),
          const MetricTile(
              label: 'Elapsed active time',
              value: '01:24:36',
              prominent: true,
              icon: Icons.timer_outlined),
          const MetricTile(
              label: 'Estimated remaining distance',
              value: '12.45',
              unit: 'km',
              icon: Icons.straighten),
          const StatusBadge(
              text: 'Estimated completion time unavailable',
              icon: Icons.info_outline),
          ActivitySelectionCard(
              label: 'Walking',
              description: 'Move at your own pace.',
              icon: Icons.directions_walk,
              selected: true,
              onTap: () {}),
          RouteRecommendationCard(
              title: 'Riverside exploration',
              distanceLabel: '5.25 km',
              estimatedDurationLabel: '45 min',
              suitabilityLabel: 'Preference match',
              explanation: 'Based on your selected distance and preferences.',
              recommended: true,
              mapPreview: const SizedBox(
                  height: 160,
                  child: Center(child: Text('Map preview fixture'))),
              onPressed: () {}),
          KaripaFeedback(
              title: 'Location unavailable',
              message: 'Check your device location permission.',
              kind: FeedbackKind.error,
              actionLabel: 'Try again',
              onAction: () {}),
          const KaripaFeedback(
              title: 'No activities yet',
              message: 'Your saved activities will appear here.',
              kind: FeedbackKind.empty),
          const KaripaProgress(label: 'Generating route options'),
          const KaripaProgress(label: 'Distance progress', value: 0.5),
          const Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
                child:
                    MetricTile(label: 'Distance', value: '12.45', unit: 'km')),
            SizedBox(width: AppSpacing.md),
            Expanded(
                child: MetricTile(label: 'Route type', value: 'Out & Back')),
          ]),
        ];
        for (final component in components) {
          await showComponent(tester, component,
              width: width, textScale: 2, brightness: brightness);
          expect(tester.takeException(), isNull,
              reason: '${component.runtimeType} overflowed');
        }
      });
    }
  }

  testWidgets('buttons forward callbacks and disable busy/null actions',
      (tester) async {
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var primaryTaps = 0;
    var secondaryTaps = 0;
    await showComponent(
        tester,
        Column(children: [
          KaripaButton(label: 'Start', onPressed: () => primaryTaps++),
          KaripaButton.secondary(
              label: 'Back', onPressed: () => secondaryTaps++),
          KaripaButton(
              label: 'Saving', isLoading: true, onPressed: () => primaryTaps++),
          const KaripaButton(label: 'Unavailable', onPressed: null),
        ]));
    await tester.tap(find.text('Start'));
    await tester.tap(find.text('Back'));
    await tester.tap(find.text('Saving'));
    await tester.tap(find.text('Unavailable'));
    expect(primaryTaps, 1);
    expect(secondaryTaps, 1);
    expect(tester.getSize(find.widgetWithText(FilledButton, 'Start')).height,
        greaterThanOrEqualTo(56));
  });

  testWidgets('all four activity cards expose selection and forward taps',
      (tester) async {
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final semantics = tester.ensureSemantics();
    try {
      var taps = 0;
      for (final label in ['Walking', 'Jogging', 'Running', 'Cycling']) {
        await showComponent(
            tester,
            ActivitySelectionCard(
                label: label,
                icon: Icons.directions_walk,
                selected: true,
                onTap: () => taps++));
        expect(find.bySemanticsLabel(label), findsOneWidget);
        final node = tester.getSemantics(find.bySemanticsLabel(label));
        expect(
            node,
            matchesSemantics(
                label: label,
                isButton: true,
                isSelected: true,
                hasSelectedState: true,
                hasEnabledState: true,
                isEnabled: true,
                hasTapAction: true,
                hasFocusAction: true,
                isFocusable: true));
        await tester.tap(find.text(label));
      }
      expect(taps, 4);
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('route and feedback actions forward the supplied callbacks',
      (tester) async {
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var routeTaps = 0;
    var retryTaps = 0;
    await showComponent(
        tester,
        RouteRecommendationCard(
            title: 'Route',
            distanceLabel: '5 km',
            estimatedDurationLabel: '30 min',
            suitabilityLabel: 'Moderate',
            explanation: 'Preference match only.',
            onPressed: () => routeTaps++));
    await tester.tap(find.text('View route details'));
    await showComponent(
        tester,
        KaripaFeedback(
            title: 'Try again',
            message: 'Request unavailable.',
            actionLabel: 'Retry',
            onAction: () => retryTaps++));
    await tester.tap(find.text('Retry'));
    expect(routeTaps, 1);
    expect(retryTaps, 1);
  });

  testWidgets('metric announces label/value/unit once without live updates',
      (tester) async {
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final semantics = tester.ensureSemantics();
    try {
      await showComponent(tester,
          const MetricTile(label: 'Distance', value: '5.25', unit: 'km'));
      expect(find.bySemanticsLabel('Distance: 5.25 km'), findsOneWidget);
      expect(tester.getSemantics(find.bySemanticsLabel('Distance: 5.25 km')),
          matchesSemantics(label: 'Distance: 5.25 km'));
    } finally {
      semantics.dispose();
    }
  });

  testWidgets(
      'loading respects reduced motion and determinate values remain real',
      (tester) async {
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await showComponent(tester, const KaripaProgress(label: 'Loading routes'),
        reduceMotion: true);
    expect(find.byType(LinearProgressIndicator), findsNothing);
    expect(find.byIcon(Icons.hourglass_top), findsOneWidget);
    await showComponent(
        tester, const KaripaProgress(label: 'Distance progress', value: 0.4),
        reduceMotion: true);
    expect(
        tester
            .widget<LinearProgressIndicator>(
                find.byType(LinearProgressIndicator))
            .value,
        0.4);
  });

  testWidgets('primary action passes target-size and label guidelines',
      (tester) async {
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final semantics = tester.ensureSemantics();
    try {
      await showComponent(
          tester, KaripaButton(label: 'Choose activity', onPressed: () {}));
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));
    } finally {
      semantics.dispose();
    }
  });
}
