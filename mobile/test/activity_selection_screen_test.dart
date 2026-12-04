import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:karipa/screens/activity_selection_screen.dart';
import 'package:karipa/theme/app_theme.dart';
import 'package:karipa/widgets/activity_selection_card.dart';

void main() {
  Finder category(String label) => find.byWidgetPredicate(
      (widget) => widget is ActivitySelectionCard && widget.label == label);
  Finder runType(String label) => find.descendant(
      of: find.byType(SegmentedButton<String>), matching: find.text(label));
  String selectedCategory(WidgetTester tester) => tester
      .widgetList<ActivitySelectionCard>(find.byType(ActivitySelectionCard))
      .singleWhere((card) => card.selected)
      .label;
  Set<String> selectedRunType(WidgetTester tester) => tester
      .widget<SegmentedButton<String>>(find.byType(SegmentedButton<String>))
      .selected;

  Future<void> mount(
    WidgetTester tester,
    void Function(RouteSettings) onRoute, {
    bool reduceMotion = false,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(412, 900);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(disableAnimations: reduceMotion),
            child: child!),
        home: const ActivitySelectionScreen(),
        onGenerateRoute: (settings) {
          onRoute(settings);
          return MaterialPageRoute<void>(
            builder: (_) => const Scaffold(body: Text('Recording destination')),
          );
        },
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('defaults to Running in both controls and Plan a route',
      (tester) async {
    await mount(tester, (_) {});
    expect(
        tester
            .widgetList<ActivitySelectionCard>(
                find.byType(ActivitySelectionCard))
            .map((card) => card.label),
        ['Walking', 'Running', 'Cycling']);
    expect(selectedCategory(tester), 'Running');
    expect(selectedRunType(tester), {'running'});
    expect(tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNotNull);
    expect(find.text('Continue to route planning'), findsOneWidget);
    expect(tester.getRect(find.text('Run type')).top,
        greaterThan(tester.getRect(category('Running')).bottom));
    expect(tester.getRect(find.byType(SegmentedButton<String>)).bottom,
        lessThan(tester.getRect(find.text('Recording mode')).top));
  });

  testWidgets('run type transitions respect reduced motion', (tester) async {
    await mount(tester, (_) {}, reduceMotion: true);
    final control = tester
        .widget<SegmentedButton<String>>(find.byType(SegmentedButton<String>));
    expect(control.style?.animationDuration, Duration.zero);
    await tester.tap(runType('Jogging'));
    await tester.pumpAndSettle();
    expect(selectedRunType(tester), {'jogging'});
    expect(tester.takeException(), isNull);
  });

  for (final type in ['Jogging', 'Running']) {
    for (final free in [false, true]) {
      testWidgets('$type and recording mode survive category switches ($free)',
          (tester) async {
        await mount(tester, (_) {});
        if (free) {
          await tester.ensureVisible(find.text('Free recording'));
          await tester.tap(find.text('Free recording'));
          await tester.pumpAndSettle();
        }
        await tester.ensureVisible(runType(type));
        await tester.tap(runType(type));
        await tester.tap(runType(type));
        await tester.pumpAndSettle();
        expect(selectedCategory(tester), 'Running');
        expect(selectedRunType(tester), {type.toLowerCase()});
        for (final other in ['Walking', 'Cycling']) {
          await tester.ensureVisible(category(other));
          await tester.tap(category(other));
          await tester.pumpAndSettle();
          expect(selectedCategory(tester), other);
          expect(find.text('Run type'), findsNothing);
          expect(find.byType(SegmentedButton<String>), findsNothing);
          await tester.tap(category('Running'));
          await tester.pumpAndSettle();
          expect(selectedRunType(tester), {type.toLowerCase()});
          expect(
              find.text(free
                  ? 'Continue to free recording'
                  : 'Continue to route planning'),
              findsOneWidget);
        }
      });
    }
  }

  testWidgets(
      'run types expose labels, exclusive selected states and tap actions',
      (tester) async {
    final semantics = tester.ensureSemantics();
    await mount(tester, (_) {});
    final jogging = find.bySemanticsLabel('Run type: Jogging');
    final running = find.bySemanticsLabel('Run type: Running');
    expect(
        tester.getSemantics(running),
        isSemantics(
            label: 'Run type: Running',
            hasSelectedState: true,
            isSelected: true,
            isButton: true,
            isInMutuallyExclusiveGroup: true,
            isEnabled: true,
            hasTapAction: true));
    expect(
        tester.getSemantics(jogging),
        isSemantics(
            label: 'Run type: Jogging',
            hasSelectedState: true,
            isSelected: false,
            isButton: true,
            isInMutuallyExclusiveGroup: true,
            isEnabled: true,
            hasTapAction: true));
    await tester.tap(runType('Jogging'));
    await tester.pumpAndSettle();
    expect(tester.getSemantics(jogging), isSemantics(isSelected: true));
    expect(tester.getSemantics(running), isSemantics(isSelected: false));
    expect(
        tester
            .widget<SegmentedButton<String>>(
                find.byType(SegmentedButton<String>))
            .showSelectedIcon,
        isTrue);
    semantics.dispose();
  });

  testWidgets('Free Recording navigates directly without route-planning data',
      (tester) async {
    RouteSettings? requested;
    await mount(tester, (settings) => requested = settings);

    await tester.ensureVisible(find.text('Free recording'));
    await tester.tap(find.text('Free recording'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue to free recording'));
    await tester.pumpAndSettle();

    expect(requested?.name, '/active_tracking');
    expect(requested?.arguments, {
      'activity': 'running',
      'recordingMode': 'free_recording',
    });
  });

  testWidgets('Plan a Route preserves the existing route-planning destination',
      (tester) async {
    RouteSettings? requested;
    await mount(tester, (settings) => requested = settings);

    await tester.tap(find.text('Continue to route planning'));
    await tester.pumpAndSettle();

    expect(requested?.name, '/route_planning');
    expect(requested?.arguments, {'activity': 'running'});
  });

  testWidgets('recording modes expose exclusive checked states and tap actions',
      (tester) async {
    final semantics = tester.ensureSemantics();
    await mount(tester, (_) {});
    final free = find.bySemanticsLabel(
        'Free recording. Track freely without a planned route.');
    await tester.ensureVisible(find.text('Free recording'));
    await tester.pumpAndSettle();
    expect(
        tester.getSemantics(free),
        matchesSemantics(
            label: 'Free recording. Track freely without a planned route.',
            hasCheckedState: true,
            isChecked: false,
            isInMutuallyExclusiveGroup: true,
            hasEnabledState: true,
            isEnabled: true,
            hasTapAction: true));
    await tester.tap(find.text('Free recording'));
    await tester.pumpAndSettle();
    expect(
        tester.getSemantics(free),
        matchesSemantics(
            label: 'Free recording. Track freely without a planned route.',
            hasCheckedState: true,
            isChecked: true,
            isInMutuallyExclusiveGroup: true,
            hasEnabledState: true,
            isEnabled: true,
            hasTapAction: true));
    await tester.ensureVisible(find.text('Plan a route'));
    expect(
        tester.getSemantics(find.bySemanticsLabel(
            'Plan a route. Generate a route around your target distance.')),
        matchesSemantics(
            label:
                'Plan a route. Generate a route around your target distance.',
            hasCheckedState: true,
            isChecked: false,
            isInMutuallyExclusiveGroup: true,
            hasEnabledState: true,
            isEnabled: true,
            hasTapAction: true));
    semantics.dispose();
  });

  for (final activity in ['Walking', 'Jogging', 'Running', 'Cycling']) {
    for (final free in [false, true]) {
      testWidgets(
          '$activity reaches ${free ? 'free recording' : 'planning'} and retains selection on return',
          (tester) async {
        final routes = <RouteSettings>[];
        await mount(tester, routes.add);
        await tester
            .tap(category(activity == 'Jogging' ? 'Running' : activity));
        await tester.pumpAndSettle();
        if (activity == 'Jogging' || activity == 'Running') {
          await tester.tap(runType(activity));
          await tester.pumpAndSettle();
        }
        if (free) {
          await tester.ensureVisible(find.text('Free recording'));
          await tester.tap(find.text('Free recording'));
        }
        await tester.pumpAndSettle();
        final cta = find.text(
            free ? 'Continue to free recording' : 'Continue to route planning');
        await tester.tap(cta);
        await tester.tap(cta,
            warnIfMissed: false); // Same-frame duplicate intent.
        await tester.pumpAndSettle();
        expect(routes.length, 1);
        if (activity == 'Jogging' || activity == 'Running') {
          expect(
              tester
                  .widget<SegmentedButton<String>>(
                      find.byType(SegmentedButton<String>, skipOffstage: false))
                  .onSelectionChanged,
              isNull);
        }
        expect(
            routes.single.name, free ? '/active_tracking' : '/route_planning');
        expect(routes.single.arguments, {
          'activity': activity.toLowerCase(),
          if (free) 'recordingMode': 'free_recording',
        });
        Navigator.pop(tester.element(find.text('Recording destination')));
        await tester.pumpAndSettle();
        final selected = tester
            .widgetList<ActivitySelectionCard>(
                find.byType(ActivitySelectionCard))
            .where((card) => card.selected);
        expect(selected.single.label,
            activity == 'Jogging' ? 'Running' : activity);
        if (activity == 'Jogging' || activity == 'Running') {
          expect(selectedRunType(tester), {activity.toLowerCase()});
        }
        expect(cta, findsOneWidget);
        expect(tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
            isNotNull);
      });
    }
  }

  for (final size in [
    const Size(320, 740),
    const Size(360, 740),
    const Size(375, 740),
    const Size(390, 740),
    const Size(414, 740),
    const Size(430, 740),
    const Size(320, 480),
    const Size(640, 360),
    const Size(740, 320),
  ]) {
    for (final scale in [1.0, 1.3, 2.0]) {
      for (final brightness in Brightness.values) {
        testWidgets(
            'layout $size text $scale $brightness exposes every option above a safe CTA',
            (tester) async {
          tester.view.devicePixelRatio = 1;
          tester.view.physicalSize = size;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          await tester.pumpWidget(MaterialApp(
            theme: AppTheme.buildTheme(
                brightness: brightness, useGoogleFonts: false),
            builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(
                    textScaler: TextScaler.linear(scale),
                    padding: const EdgeInsets.only(top: 24, bottom: 34)),
                child: child!),
            home: const ActivitySelectionScreen(),
          ));
          await tester.pumpAndSettle();
          final walking =
              tester.getRect(find.byType(ActivitySelectionCard).at(0));
          for (final tile in find.byType(ActivitySelectionCard).evaluate()) {
            expect(tester.getSize(find.byWidget(tile.widget)), walking.size);
            if (tester.getRect(category('Running')).top == walking.top) {
              expect(
                  tester.getRect(find.byWidget(tile.widget)).top, walking.top);
            }
          }
          for (final option in [
            category('Walking'),
            category('Running'),
            category('Cycling'),
            runType('Jogging'),
            runType('Running'),
            find.text('Plan a route'),
            find.text('Free recording'),
          ]) {
            await tester.ensureVisible(option);
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);
          }
          for (final label in ['Jogging', 'Running']) {
            await tester.ensureVisible(runType(label));
            await tester.pumpAndSettle();
            final segment = find
                .ancestor(of: runType(label), matching: find.byType(TextButton))
                .first;
            expect(
                tester.getSize(segment).shortestSide, greaterThanOrEqualTo(48));
            await tester.tap(runType(label));
            await tester.pumpAndSettle();
            expect(selectedRunType(tester), {label.toLowerCase()});
          }
          await tester.ensureVisible(find.text('Free recording'));
          await tester.tap(find.text('Free recording'));
          await tester.pumpAndSettle();
          // At large text on short screens a label can exceed the viewport.
          // Its end must still scroll fully clear of the anchored action.
          await Scrollable.ensureVisible(
              tester.element(find.text('Free recording')),
              alignment: 1);
          await tester.pumpAndSettle();
          expect(tester.getRect(find.text('Free recording')).bottom,
              lessThan(tester.getRect(find.byType(FilledButton)).top));
          expect(find.text('Continue to free recording'), findsOneWidget);
          expect(find.text('Continue to route planning'), findsNothing);
          final semantics = tester.ensureSemantics();
          // A scrolled viewport clips semantics bounds for partially visible
          // tiles. Measure their full interactive surfaces instead.
          for (final surface
              in find.byType(ActivitySelectionSurface).evaluate()) {
            expect(tester.getSize(find.byWidget(surface.widget)).shortestSide,
                greaterThanOrEqualTo(48));
          }
          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
          semantics.dispose();
          expect(tester.takeException(), isNull);
        });
      }
    }
  }

  testWidgets('navigation failure shows feedback and permits retry',
      (tester) async {
    var fail = true;
    await tester.pumpWidget(MaterialApp(
      home: const ActivitySelectionScreen(),
      onGenerateRoute: (_) {
        if (fail) throw StateError('Test navigation failure');
        return MaterialPageRoute<void>(
            builder: (_) =>
                const Scaffold(body: Text('Recovered destination')));
      },
    ));
    await tester.tap(find.text('Continue to route planning'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Unable to continue'));
    expect(find.text('Could not open the next screen. Please try again.'),
        findsOneWidget);
    fail = false;
    await tester.tap(find.text('Continue to route planning'));
    await tester.pumpAndSettle();
    expect(find.text('Recovered destination'), findsOneWidget);
  });
}
