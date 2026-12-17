import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:karipa/models/activity_model.dart';
import 'package:karipa/screens/home_screen.dart';
import 'package:karipa/services/auth_service.dart';
import 'package:karipa/services/unit_preferences.dart';
import 'package:karipa/theme/app_theme.dart';
import 'package:karipa/theme/design_tokens.dart';
import 'package:karipa/widgets/home_dashboard.dart';
import 'package:karipa/widgets/home/home_activity_icon.dart';
import 'package:karipa/widgets/green_accent_icon.dart';
import 'package:karipa/widgets/karipa_feedback.dart';
import 'package:karipa/widgets/karipa_logo.dart';

// Test-only data. Production Home continues to fetch through ApiService.
final records = [
  {
    'id': 'walk',
    'activityType': 'walking',
    'distanceKm': 1.5,
    'durationSeconds': 900,
    'calories': 120
  },
  {
    'id': 'cycle',
    'activityType': 'cycling',
    'distanceKm': 10.0,
    'durationSeconds': 1800,
    'calories': 250
  },
  {
    'id': 'jog',
    'activityType': 'jogging',
    'distanceKm': 3.0,
    'durationSeconds': 1200,
    'calories': null
  },
  {
    'id': 'run',
    'activityType': 'running',
    'distanceKm': 2.5,
    'durationSeconds': 900,
    'calories': 200
  },
]
    .map((data) => {
          ...data,
          'startedAt': '2026-10-09T08:00:00',
          'completedAt': '2026-10-09T08:30:00'
        })
    .toList();

class RouteRecorder extends NavigatorObserver {
  final pushes = <RouteSettings>[];
  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      pushes.add(route.settings);
}

Future<void> mountHome(
  WidgetTester tester, {
  double width = 360,
  double scale = 1,
  double height = 900,
  RouteRecorder? observer,
  bool guest = false,
  bool imperial = false,
  Brightness brightness = Brightness.light,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, height);
  SharedPreferences.setMockInitialValues({
    if (imperial) 'unitSystem': 'imperial',
    if (guest)
      'isGuest': true
    else ...{
      'token': 'test-only-token',
      'name': 'Alexandria Long Family Name',
      'userId': 'test-only-user'
    },
  });
  await tester.pumpWidget(MultiProvider(
    providers: [
      ChangeNotifierProvider(create: (_) => AuthService()),
      ChangeNotifierProvider(create: (_) => UnitPreferences()),
    ],
    child: MaterialApp(
      theme: AppTheme.buildTheme(useGoogleFonts: false, brightness: brightness),
      navigatorObservers: [if (observer != null) observer],
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(scale), disableAnimations: true),
        child: child!,
      ),
      home: const HomeScreen(),
      onGenerateRoute: (settings) => MaterialPageRoute<void>(
        settings: settings,
        builder: (context) => Scaffold(
            body: Center(
                child: TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Return to Home'),
        ))),
      ),
    ),
  ));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
}

Future<void> scrollThroughHome(WidgetTester tester) async {
  final scroll = find.descendant(
      of: find.byKey(const ValueKey('home-scroll')),
      matching: find.byType(Scrollable));
  final position = tester.state<ScrollableState>(scroll).position;
  for (double offset = 0; offset < position.maxScrollExtent; offset += 400) {
    position.jumpTo(offset);
    await tester.pump();
    expect(tester.takeException(), isNull);
  }
  position.jumpTo(position.maxScrollExtent);
  await tester.pump();
  expect(tester.takeException(), isNull);
}

void resetView(WidgetTester tester) {
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

void main() {
  for (final (width, leftInset, rightInset) in [
    (320.0, 0.0, 0.0),
    (390.0, 12.0, 8.0),
    (820.0, 20.0, 28.0),
  ]) {
    testWidgets('Home header and hero align across themes at $width',
        (tester) async {
      resetView(tester);
      tester.view.padding =
          FakeViewPadding(top: 24, left: leftInset, right: rightInset);
      addTearDown(tester.view.resetPadding);
      Future<List<Rect>> layout(Brightness brightness) async {
        await mountHome(tester,
            width: width, guest: true, brightness: brightness);
        await tester.pumpAndSettle();

        final header = find.byType(AppBar);
        final scheme = Theme.of(tester.element(header)).colorScheme;
        final light = brightness == Brightness.light;
        final divider = find.descendant(
          of: header,
          matching: find.byWidgetPredicate((widget) =>
              widget is ColoredBox &&
              widget.color ==
                  (light
                      ? KaripaLightSurfaces.homeHeaderDivider
                      : scheme.outlineVariant)),
        );
        final hero = find
            .ancestor(
              of: find.text('Start activity'),
              matching: find.byWidgetPredicate((widget) =>
                  widget is DecoratedBox &&
                  widget.decoration is BoxDecoration &&
                  (widget.decoration as BoxDecoration).color ==
                      (light
                          ? KaripaLightSurfaces.homeHero
                          : scheme.primaryContainer)),
            )
            .first;
        final line = tester.getRect(divider);
        final headerRect = tester.getRect(header);
        final heroRect = tester.getRect(hero);
        expect(
            tester.widget<AppBar>(header).preferredSize.height, kToolbarHeight);
        expect(line.height, 1);
        expect(line.bottom, closeTo(headerRect.bottom, 0.01));
        expect(line.left, closeTo(heroRect.left, 0.01));
        expect(line.right, closeTo(heroRect.right, 0.01));
        expect(heroRect.top - headerRect.bottom, closeTo(AppSpacing.lg, 0.01));
        expect(tester.getSize(find.byTooltip('Open profile')).shortestSide,
            greaterThanOrEqualTo(AppSizes.touchTarget));
        final logo = find.byType(KaripaLogo);
        final artwork = find.descendant(of: logo, matching: find.byType(Image));
        expect(
          tester
              .widgetList<Image>(artwork)
              .map((image) => (image.image as AssetImage).assetName),
          [
            KaripaLogo.symbolAsset,
            light ? KaripaLogo.lightWordmarkAsset : KaripaLogo.darkWordmarkAsset
          ],
        );
        expect(find.descendant(of: logo, matching: find.byType(DecoratedBox)),
            findsNothing);
        expect(find.descendant(of: logo, matching: find.byType(ShaderMask)),
            findsNothing);
        return [
          line,
          headerRect,
          heroRect,
          for (final finder in [
            logo,
            artwork.first,
            find.byTooltip('Open profile'),
            find.text('Make your next move.'),
            find.widgetWithText(FilledButton, 'Start activity'),
            find.widgetWithText(TextButton, 'Saved routes'),
            find.text('Your progress'),
            find.text('Distance'),
            find.text('Recent activities'),
          ])
            tester.getRect(finder),
        ];
      }

      final light = await layout(Brightness.light);
      expect(await layout(Brightness.dark), light);
    });
  }

  for (final brightness in Brightness.values) {
    testWidgets(
        'Saved routes is a quiet shortcut inside Start activity ($brightness)',
        (tester) async {
      resetView(tester);
      final observer = RouteRecorder();
      await mountHome(tester,
          guest: true, observer: observer, brightness: brightness);
      await tester.pumpAndSettle();
      final shortcut = find.widgetWithText(TextButton, 'Saved routes');
      final theme = Theme.of(tester.element(shortcut));
      final panel = find
          .ancestor(
              of: find.text('Start activity'),
              matching: find.byWidgetPredicate((widget) =>
                  widget is DecoratedBox &&
                  widget.decoration is BoxDecoration &&
                  (widget.decoration as BoxDecoration).color ==
                      (brightness == Brightness.light
                          ? KaripaPalette.veniceBlue
                          : KaripaPalette.darkFeature)))
          .first;
      expect(find.descendant(of: panel, matching: shortcut), findsOneWidget);
      expect(find.byIcon(Icons.favorite_border), findsOneWidget);
      expect(tester.getSize(shortcut).shortestSide, greaterThanOrEqualTo(48));
      expect(tester.getRect(shortcut).top,
          greaterThan(tester.getRect(find.text('Start activity')).bottom));
      expect(tester.getRect(shortcut).bottom,
          lessThan(tester.getRect(find.text('Your progress')).top));
      expect(tester.getRect(find.text('Your progress')).top,
          lessThan(tester.getRect(find.text('Recent activities')).top));
      final shortcutStyle = tester.widget<TextButton>(shortcut).style!;
      final shortcutForeground = shortcutStyle.foregroundColor?.resolve({}) ??
          theme.textButtonTheme.style?.foregroundColor?.resolve({});
      expect(
          shortcutForeground,
          brightness == Brightness.light
              ? KaripaPalette.paleBlue
              : KaripaPalette.rockBlue);
      final heroFill =
          (tester.widget<DecoratedBox>(panel).decoration as BoxDecoration)
              .color!;
      final heart = tester.widget<Icon>(find.byIcon(Icons.favorite_border));
      expect(heart.color, KaripaGreenAccent.savedRoutesIcon(brightness));
      for (final states in [
        <WidgetState>{},
        {WidgetState.hovered},
        {WidgetState.focused},
        {WidgetState.pressed},
      ]) {
        final layer = shortcutStyle.overlayColor?.resolve(states) ??
            theme.textButtonTheme.style?.overlayColor?.resolve(states) ??
            Colors.transparent;
        final background = Color.alphaBlend(layer, heroFill);
        expect(
            (heart.color!.computeLuminance() + 0.05) /
                (background.computeLuminance() + 0.05),
            greaterThanOrEqualTo(3));
      }
      final start = find.widgetWithText(FilledButton, 'Start activity');
      final startStyle = FilledButtonTheme.of(tester.element(start)).style!;
      if (brightness == Brightness.light) {
        expect(startStyle.backgroundColor!.resolve({}), KaripaPalette.paleBlue);
        expect(
            startStyle.foregroundColor!.resolve({}), KaripaPalette.veniceBlue);
        expect(tester.getSize(start).height,
            greaterThanOrEqualTo(AppSizes.buttonHeight));
        expect(startStyle.side!.resolve({WidgetState.focused})!.width, 3);
        for (final state in [
          WidgetState.hovered,
          WidgetState.focused,
          WidgetState.pressed,
          WidgetState.disabled,
        ]) {
          final layer = startStyle.overlayColor!.resolve({state});
          if (state != WidgetState.disabled) expect(layer, isNotNull);
          final fill = Color.alphaBlend(layer ?? Colors.transparent,
              startStyle.backgroundColor!.resolve({state})!);
          final text = startStyle.foregroundColor!.resolve({state})!;
          final ratio = (fill.computeLuminance() + 0.05) /
              (text.computeLuminance() + 0.05);
          expect(ratio, greaterThanOrEqualTo(4.5), reason: state.name);
        }
      } else {
        expect(startStyle.backgroundColor!.resolve({}), KaripaPalette.rockBlue);
        expect(startStyle.foregroundColor!.resolve({}), KaripaPalette.ink);
      }
      await tester.tap(shortcut);
      await tester.pumpAndSettle();
      expect(observer.pushes.last.name, '/favorites');
    });
  }
  for (final width in [320.0, 360.0, 390.0, 430.0]) {
    for (final scale in [1.0, 1.5, 2.0]) {
      for (final state in ['populated', 'empty', 'loading']) {
        testWidgets(
            'Home ${width.toInt()}px ${scale * 100}% $state has no overflow',
            (tester) async {
          resetView(tester);
          final pending = Completer<http.Response>();
          await http.runWithClient(() async {
            await mountHome(tester, width: width, scale: scale);
            if (state != 'loading') await tester.pumpAndSettle();
            await scrollThroughHome(tester);
            expect(find.text('Make your next move.'), findsOneWidget);
            expect(find.text('Hello, Alexandria Long Family Name'),
                findsOneWidget);
            final home =
                tester.widget<HomeDashboard>(find.byType(HomeDashboard));
            expect(home.isLoading, state == 'loading');
            if (state == 'empty') {
              expect(find.text('Your first activity starts here.'),
                  findsOneWidget);
            }
            if (state == 'populated') {
              expect(find.byType(HomeRecentActivityRow), findsNWidgets(3));
            }
            if (state == 'loading') {
              expect(find.byType(KaripaProgress), findsNWidgets(2));
              pending.complete(http.Response(
                  jsonEncode({'success': true, 'activities': []}), 200));
              await tester.pumpAndSettle();
            }
          },
              () => MockClient((request) async => state == 'loading'
                  ? await pending.future
                  : http.Response(
                      jsonEncode({
                        'success': true,
                        'activities': state == 'populated' ? records : []
                      }),
                      200)));
        });
      }
    }
  }

  for (final brightness in Brightness.values) {
    testWidgets(
        'real screen binds totals and recent records with global $brightness theme',
        (tester) async {
      resetView(tester);
      await http.runWithClient(() async {
        await mountHome(tester, brightness: brightness);
        await tester.pumpAndSettle();
        final home = tester.widget<HomeDashboard>(find.byType(HomeDashboard));
        expect(home.distance, '17.0');
        expect(home.activityCount, '4');
        expect(home.activeTime, '1h 20m');
        expect(home.calories, '570');
        final cards = tester
            .widgetList<HomeRecentActivityRow>(
                find.byType(HomeRecentActivityRow))
            .toList();
        expect(cards.map((card) => card.activity),
            ['WALKING', 'CYCLING', 'JOGGING']);
        expect(cards.first.date, '9 Oct 2026');
        expect(cards.first.duration, '15:00');
        expect(find.text('Calorie estimate unavailable'), findsNothing);
        expect(find.textContaining(RegExp(r'^Est\. \d+ kcal')), findsNothing);
        expect(Theme.of(tester.element(find.byType(HomeDashboard))).brightness,
            brightness);
        expect(
            tester
                .widget<MaterialApp>(find.byType(MaterialApp))
                .theme!
                .brightness,
            brightness);
      },
          () => MockClient((request) async {
                expect(request.method, 'GET');
                expect(request.url.path, '/api/activities');
                return http.Response(
                    jsonEncode({'success': true, 'activities': records}), 200);
              }));
    });
  }

  for (final brightness in Brightness.values) {
    for (final (width, scale, activities) in [
      (390.0, 1.0, records.take(3).toList()),
      (320.0, 2.0, records.skip(1).toList()),
    ]) {
      testWidgets(
          'Recent activity icon accents fit $width at $scale ($brightness)',
          (tester) async {
        resetView(tester);
        const glyphs = {
          'WALKING': Icons.directions_walk,
          'JOGGING': Icons.directions_run_outlined,
          'RUNNING': Icons.directions_run,
          'CYCLING': Icons.directions_bike,
        };
        await http.runWithClient(() async {
          await mountHome(tester,
              width: width, scale: scale, brightness: brightness);
          await tester.pumpAndSettle();
          await scrollThroughHome(tester);

          final rows = find.byType(HomeRecentActivityRow);
          expect(rows, findsNWidgets(3));
          for (final row in rows.evaluate()) {
            final card = row.widget as HomeRecentActivityRow;
            final rowFinder = find.byWidget(card);
            final tile = find.descendant(
                of: rowFinder, matching: find.byType(GreenAccentIcon));
            final icon = tester.widget<Icon>(find.descendant(
              of: tile,
              matching: find.byIcon(glyphs[card.activity]!),
            ));
            final background =
                Theme.of(tester.element(rowFinder)).colorScheme.surface;
            final fill = tester.widget<GreenAccentIcon>(tile).accent.surface;
            expect(
                find.descendant(of: rowFinder, matching: find.byType(Material)),
                findsNothing);
            final light = brightness == Brightness.light;
            expect(
                fill,
                Color.alphaBlend(
                  KaripaPalette.sageGreen
                      .withValues(alpha: light ? 0.36 : 0.32),
                  background,
                ));
            expect(
                icon.color, light ? KaripaPalette.ink : KaripaPalette.paleBlue);
            final foregroundLuminance = icon.color!.computeLuminance();
            final fillLuminance = fill.computeLuminance();
            final ratio = (foregroundLuminance + 0.05) / (fillLuminance + 0.05);
            expect(light ? 1 / ratio : ratio, greaterThanOrEqualTo(3));
            expect(tester.getSize(tile), const Size.square(36));
            expect(icon.size, AppSizes.compactIcon);
            final activityName =
                card.activity[0] + card.activity.substring(1).toLowerCase();
            expect(
              tester.getTopLeft(find.text(activityName)).dx -
                  tester.getTopLeft(rowFinder).dx,
              AppSpacing.md + 36,
            );
          }
        },
            () => MockClient((_) async => http.Response(
                  jsonEncode({'success': true, 'activities': activities}),
                  200,
                )));
      });
    }
  }

  for (final brightness in Brightness.values) {
    testWidgets(
        'guest keeps existing empty data flow without authenticated requests ($brightness)',
        (tester) async {
      resetView(tester);
      var requests = 0;
      await http.runWithClient(() async {
        await mountHome(tester,
            guest: true, width: 320, scale: 2, brightness: brightness);
        await tester.pumpAndSettle();
        await scrollThroughHome(tester);
        expect(find.text('Hello, Guest'), findsOneWidget);
        expect(find.text('Your first activity starts here.'), findsOneWidget);
        expect(find.byType(HomeRecentActivityRow), findsNothing);
        final emptyIcon =
            tester.widget<HomeActivityIcon>(find.byType(HomeActivityIcon));
        expect(emptyIcon.icon, Icons.history);
        expect(
            emptyIcon.background,
            Theme.of(tester.element(find.byType(HomeActivityIcon)))
                .colorScheme
                .surface);
        expect(requests, 0);
      },
          () => MockClient((request) async {
                requests++;
                return http.Response('{}', 500);
              }));
    });
  }

  testWidgets(
      'original destinations, arguments and refresh-on-return behavior are preserved',
      (tester) async {
    resetView(tester);
    final observer = RouteRecorder();
    var requests = 0;
    await http.runWithClient(() async {
      await mountHome(tester, observer: observer);
      await tester.pumpAndSettle();
      expect(requests, 1);
      await tester.tap(find.text('Start activity'));
      await tester.pumpAndSettle();
      expect(observer.pushes.last.name, '/activity_selection');
      await tester.tap(find.text('Return to Home'));
      await tester.pumpAndSettle();
      expect(requests, 1);
      await tester.tap(find.byTooltip('Open profile'));
      await tester.pumpAndSettle();
      expect(observer.pushes.last.name, '/profile');
      await tester.tap(find.text('Return to Home'));
      await tester.pumpAndSettle();
      expect(requests, 2);
      await tester.tap(find.text('History'));
      await tester.pumpAndSettle();
      expect(observer.pushes.last.name, '/activity_history');
      await tester.tap(find.text('Return to Home'));
      await tester.pumpAndSettle();
      expect(requests, 3);
      await tester.tap(find.text('Profile'));
      await tester.pumpAndSettle();
      expect(observer.pushes.last.name, '/profile');
      await tester.tap(find.text('Return to Home'));
      await tester.pumpAndSettle();
      expect(requests, 4);
      await tester.tap(find.text('Leaderboard'));
      await tester.pumpAndSettle();
      expect(observer.pushes.last.name, '/leaderboard');
      await tester.tap(find.text('Return to Home'));
      await tester.pumpAndSettle();
      expect(requests, 5);
      final count = observer.pushes.length;
      await tester.tap(find.text('Home'));
      await tester.pumpAndSettle();
      expect(observer.pushes.length, count);
      await tester.ensureVisible(find.text('View all'));
      await tester.tap(find.text('View all'));
      await tester.pumpAndSettle();
      expect(observer.pushes.last.name, '/activity_history');
      await tester.tap(find.text('Return to Home'));
      await tester.pumpAndSettle();
      expect(requests, 5); // View all did not refresh in the original screen.
      await tester.ensureVisible(find.byType(HomeRecentActivityRow).first);
      await tester.tap(find.byType(HomeRecentActivityRow).first);
      await tester.pumpAndSettle();
      expect(observer.pushes.last.name, '/activity_details');
      final args = observer.pushes.last.arguments! as Map<String, dynamic>;
      expect(args.keys, ['activity']);
      expect((args['activity'] as ActivityModel).id, 'walk');
      await tester.tap(find.text('Return to Home'));
      await tester.pumpAndSettle();
      expect(requests, 5);
      final refresh = tester
          .state<RefreshIndicatorState>(find.byType(RefreshIndicator))
          .show();
      await tester.pumpAndSettle();
      await refresh;
      expect(requests, 6);
    },
        () => MockClient((request) async {
              requests++;
              return http.Response(
                  jsonEncode({'success': true, 'activities': records}), 200);
            }));
  });

  testWidgets('fetch exception preserves the existing empty-state fallback',
      (tester) async {
    resetView(tester);
    await http.runWithClient(() async {
      await mountHome(tester);
      await tester.pumpAndSettle();
      expect(tester.widget<HomeDashboard>(find.byType(HomeDashboard)).isLoading,
          false);
      expect(find.text('Your first activity starts here.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
        () => MockClient(
            (request) async => throw Exception('Test-only network failure')));
  });

  testWidgets('landscape at enlarged text remains scrollable', (tester) async {
    resetView(tester);
    await http.runWithClient(() async {
      await mountHome(tester, width: 640, height: 360, scale: 2, guest: true);
      await tester.pumpAndSettle();
      await scrollThroughHome(tester);
    }, () => MockClient((request) async => http.Response('{}', 500)));
  });

  for (final brightness in Brightness.values) {
    testWidgets(
        'Home controls have labelled 48px targets and readable contrast ($brightness)',
        (tester) async {
      resetView(tester);
      final semantics = tester.ensureSemantics();
      try {
        await mountHome(tester, guest: true, brightness: brightness);
        await tester.pumpAndSettle();
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        expect(tester.getSize(find.byTooltip('Open profile')).shortestSide,
            greaterThanOrEqualTo(AppSizes.touchTarget));
      } finally {
        semantics.dispose();
      }
    });
  }

  testWidgets('large imperial totals, calorie disclosure and bottom inset fit',
      (tester) async {
    resetView(tester);
    tester.view.padding = const FakeViewPadding(bottom: 34);
    tester.view.viewPadding = const FakeViewPadding(bottom: 34);
    addTearDown(tester.view.resetPadding);
    addTearDown(tester.view.resetViewPadding);
    final semantics = tester.ensureSemantics();
    try {
      await http.runWithClient(() async {
        await mountHome(tester,
            width: 320, height: 650, scale: 2, imperial: true);
        await tester.pumpAndSettle();
        expect(find.text('123456.0 mi', findRichText: true), findsOneWidget);
        expect(find.text('10000h 0m', findRichText: true), findsOneWidget);
        final calories = find.text('Est. calories');
        await tester.ensureVisible(calories);
        expect(find.bySemanticsLabel(RegExp('Estimated calories unavailable')),
            findsWidgets);
        await tester.tap(calories);
        await tester.pumpAndSettle();
        expect(
            find.textContaining('adviser review is pending'), findsOneWidget);
        await scrollThroughHome(tester);
        expect(tester.getRect(find.text('Leaderboard')).bottom,
            lessThan(650 - 34));
        expect(
            find.bySemanticsLabel('Leaderboard').hitTestable(), findsOneWidget);
        expect(find.text('123456.00 mi'), findsOneWidget);
      },
          () => MockClient((request) async => http.Response(
              jsonEncode({
                'success': true,
                'activities': [
                  {
                    ...records.first,
                    'distanceKm': 123456 * 1.609344,
                    'durationSeconds': 36000000,
                    'calories': null
                  },
                ],
              }),
              200)));
    } finally {
      semantics.dispose();
    }
  });
}
