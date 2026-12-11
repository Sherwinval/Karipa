import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:karipa/screens/main_navigation_shell.dart';
import 'package:karipa/screens/profile_screen.dart';
import 'package:karipa/services/auth_service.dart';
import 'package:karipa/services/theme_service.dart';
import 'package:karipa/services/unit_preferences.dart';
import 'package:karipa/theme/app_theme.dart';
import 'package:karipa/widgets/karipa_logo.dart';
import 'package:karipa/widgets/main_navigation_bar.dart';

class _Routes extends NavigatorObserver {
  int pushes = 0;
  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    pushes++;
  }
}

class _Fixture {
  final routes = _Routes();
  int activities = 0;
  int profiles = 0;
  int leaderboard = 0;
  final navigator = GlobalKey<NavigatorState>();
}

Future<void> _mount(
  WidgetTester tester,
  _Fixture fixture, {
  bool guest = false,
  double width = 390,
  double height = 844,
  double scale = 1,
  Future<http.Response> Function(http.Request)? respond,
  bool settle = true,
  required Future<void> Function() run,
}) async {
  SharedPreferences.setMockInitialValues(guest
      ? {'isGuest': true}
      : {
          'token': 'fixture-token',
          'userId': 'fixture',
          'name': 'Alex Long Family Name',
        });
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, height);
  tester.view.padding = const FakeViewPadding(top: 24, bottom: 24);
  tester.view.viewPadding = const FakeViewPadding(top: 24, bottom: 24);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPadding);
  addTearDown(tester.view.resetViewPadding);
  await http.runWithClient(() async {
    await tester.pumpWidget(MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => AuthService()),
          ChangeNotifierProvider(create: (_) => UnitPreferences()),
          ChangeNotifierProvider(create: (_) => ThemeService()),
        ],
        child: Consumer<ThemeService>(
            builder: (context, theme, _) => MaterialApp(
                  navigatorKey: fixture.navigator,
                  navigatorObservers: [fixture.routes],
                  theme: AppTheme.buildTheme(useGoogleFonts: false),
                  darkTheme: AppTheme.buildTheme(
                      useGoogleFonts: false, brightness: Brightness.dark),
                  themeMode: theme.themeMode,
                  builder: (context, child) => MediaQuery(
                      data: MediaQuery.of(context).copyWith(
                          textScaler: TextScaler.linear(scale),
                          disableAnimations: true),
                      child: child!),
                  home: const MainNavigationShell(),
                  onGenerateRoute: (settings) => MaterialPageRoute<void>(
                      settings: settings,
                      builder: (_) => Scaffold(
                          appBar: AppBar(title: Text(settings.name!)),
                          body: const Text('Secondary screen'))),
                ))));
    if (settle) {
      await tester.pumpAndSettle();
    } else {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
    }
    try {
      await run();
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
    }
  },
      () => MockClient((request) async {
            if (request.url.path.endsWith('/auth/profile')) {
              fixture.profiles++;
            } else if (request.url.path.endsWith('/leaderboard/weekly')) {
              fixture.leaderboard++;
            } else if (request.url.path.endsWith('/activities')) {
              fixture.activities++;
            }
            if (respond != null) return respond(request);
            if (request.url.path.endsWith('/auth/profile')) {
              return http.Response(
                  '{"success":true,"profile":{"heightCm":176,"weightKg":72}}',
                  200);
            }
            if (request.url.path.endsWith('/leaderboard/weekly')) {
              return http.Response('{"success":true,"entries":[]}', 200);
            }
            return http.Response('{"success":true,"activities":[]}', 200);
          }));
}

Future<void> _tab(WidgetTester tester, int index) async {
  final labels = ['Home', 'Leaderboard', 'History', 'Profile'];
  await tester.tap(find.descendant(
      of: find.byType(MainNavigationBar), matching: find.text(labels[index])));
  await tester.pumpAndSettle();
  expect(find.byType(MainNavigationBar), findsOneWidget);
  expect(
      tester
          .widget<MainNavigationBar>(find.byType(MainNavigationBar))
          .currentIndex,
      index);
}

Finder _glass() => find
    .descendant(
        of: find.byType(MainNavigationBar), matching: find.byType(ClipRRect))
    .first;

void main() {
  testWidgets('Theme toggle swaps the Home wordmark within the pinned lockup',
      (tester) async {
    await _mount(tester, _Fixture(), guest: true, width: 320, scale: 2,
        run: () async {
      final logo = find.byType(KaripaLogo);
      final artwork = find.descendant(of: logo, matching: find.byType(Image));
      List<String> assets() => tester
          .widgetList<Image>(artwork)
          .map((image) => (image.image as AssetImage).assetName)
          .toList();
      final bounds = tester.getRect(logo);
      final symbolBounds = tester.getRect(artwork.first);
      expect(assets(), [KaripaLogo.symbolAsset, KaripaLogo.lightWordmarkAsset]);

      await _tab(tester, 3);
      final toggle = find.byType(SwitchListTile);
      await Scrollable.ensureVisible(tester.element(toggle), alignment: 0.25);
      await tester.pumpAndSettle();
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      await _tab(tester, 0);

      expect(assets(), [KaripaLogo.symbolAsset, KaripaLogo.darkWordmarkAsset]);
      expect(tester.getRect(logo), bounds);
      expect(tester.getRect(artwork.first), symbolBounds);
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('Home keeps its complete lockup pinned while scrolling',
      (tester) async {
    await _mount(tester, _Fixture(), guest: true, height: 640, scale: 2,
        run: () async {
      final header = find.byType(AppBar);
      final logo =
          find.descendant(of: header, matching: find.byType(KaripaLogo));
      final bounds = tester.getRect(logo);
      final artwork = find.descendant(of: logo, matching: find.byType(Image));
      expect(artwork, findsNWidgets(2));
      for (var index = 0; index < 2; index++) {
        final image = tester.getRect(artwork.at(index));
        expect(image.top, greaterThanOrEqualTo(bounds.top));
        expect(image.bottom, lessThanOrEqualTo(bounds.bottom));
      }
      final home = find.byKey(const ValueKey('home-scroll'));
      await tester.drag(home, const Offset(0, -180));
      await tester.pumpAndSettle();
      final scroll =
          find.descendant(of: home, matching: find.byType(Scrollable));
      expect(tester.state<ScrollableState>(scroll).position.pixels,
          greaterThan(0));
      expect(tester.getRect(logo), bounds);
      expect(find.byTooltip('Open profile').hitTestable(), findsOneWidget);
    });
  });

  testWidgets('glass overlays History while the last card can clear it',
      (tester) async {
    final activities = List.generate(
        12,
        (index) => {
              'id': 'record-$index',
              'activityType': index == 11 ? 'cycling' : 'walking',
              'distanceKm': 1.5,
              'durationSeconds': 900,
              'startedAt': DateTime.utc(2026, 11, 27 - index).toIso8601String(),
            });
    await _mount(tester, _Fixture(),
        respond: (_) async => http.Response(
            jsonEncode({'success': true, 'activities': activities}), 200),
        run: () async {
          await _tab(tester, 2);
          final glass = _glass();
          expect(
              find.descendant(of: glass, matching: find.byType(BackdropFilter)),
              findsOneWidget);
          final scrollable = find.descendant(
              of: find.byType(ListView), matching: find.byType(Scrollable));
          expect(tester.getRect(scrollable).bottom,
              greaterThan(tester.getRect(glass).top));
          final last = find.text('CYCLING');
          await tester.scrollUntilVisible(last, 340, scrollable: scrollable);
          final position = tester.state<ScrollableState>(scrollable).position;
          position.jumpTo(position.maxScrollExtent);
          await tester.pumpAndSettle();
          final card =
              find.ancestor(of: last, matching: find.byType(Card)).first;
          expect(tester.getRect(card).bottom,
              lessThanOrEqualTo(tester.getRect(glass).top));
          expect(last.hitTestable(), findsOneWidget);
        });
  });

  testWidgets('high-contrast glass keeps its targets and intercepts taps',
      (tester) async {
    var bodyTaps = 0;
    int? selected;
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.buildTheme(useGoogleFonts: false),
      builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(highContrast: true),
          child: child!),
      home: Scaffold(
        extendBody: true,
        body: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => bodyTaps++,
            child: const SizedBox.expand()),
        bottomNavigationBar: MainNavigationBar(
            currentIndex: 0, onTap: (index) => selected = index),
      ),
    ));
    expect(find.byType(BackdropFilter), findsNothing);
    final glass = tester.getRect(_glass());
    await tester.tapAt(Offset(glass.left + 2, glass.center.dy));
    expect(bodyTaps, 0);
    await tester.tap(find.text('History'));
    expect(selected, 2);
    expect(bodyTaps, 0);
    await tester.tapAt(const Offset(100, 100));
    expect(bodyTaps, 1);
  });

  testWidgets('loading and failures keep the shared bar available',
      (tester) async {
    final fixture = _Fixture();
    final pending = Completer<http.Response>();
    await _mount(tester, fixture, settle: false, respond: (request) async {
      if (request.url.path.endsWith('/activities')) return pending.future;
      return http.Response('{"message":"Access restricted"}', 403);
    }, run: () async {
      expect(find.byType(MainNavigationBar), findsOneWidget);
      await _tab(tester, 1);
      expect(find.text('Could not load the leaderboard'), findsOneWidget);
      await _tab(tester, 0);
      expect(fixture.activities, 1);
      pending.complete(http.Response('{"message":"History unavailable"}', 503));
      await tester.pumpAndSettle();
      await _tab(tester, 2);
      expect(find.text('Try Again'), findsOneWidget);
      await _tab(tester, 0);
      expect(fixture.navigator.currentState!.canPop(), false);
    });
  });

  testWidgets(
      'populated History retains detail arguments and refreshes on return',
      (tester) async {
    final fixture = _Fixture();
    await _mount(tester, fixture,
        respond: (_) async => http.Response(
            '{"success":true,"activities":[{"id":"walk","activityType":"walking","distanceKm":1.5,"durationSeconds":900,"startedAt":"2026-11-27T08:00:00Z","calories":null}]}',
            200),
        run: () async {
          await _tab(tester, 2);
          final before = fixture.activities;
          await tester.tap(find.text('WALKING'));
          await tester.pumpAndSettle();
          expect(find.byType(MainNavigationBar), findsNothing);
          fixture.navigator.currentState!.pop(true);
          await tester.pumpAndSettle();
          expect(fixture.activities, before + 1);
          expect(
              tester
                  .widget<MainNavigationBar>(find.byType(MainNavigationBar))
                  .currentIndex,
              2);
          expect(tester.takeException(), isNull);
        });
  });

  testWidgets('one bar and one root route across repeated tab switches',
      (tester) async {
    final fixture = _Fixture();
    await _mount(tester, fixture, run: () async {
      expect(fixture.activities, 1);
      expect(fixture.profiles, 0);
      expect(fixture.leaderboard, 0);
      final barState = tester.element(find.byType(MainNavigationBar));
      for (var pass = 0; pass < 2; pass++) {
        for (final index in [1, 0, 2, 0, 3, 0]) {
          await _tab(tester, index);
          expect(
              tester.element(find.byType(MainNavigationBar)), same(barState));
          expect(find.byType(Scaffold), findsOneWidget);
          expect(find.byTooltip('Back'), findsNothing);
          expect(fixture.navigator.currentState!.canPop(), false);
        }
      }
      expect(fixture.routes.pushes, 1);
      final requests = fixture.activities;
      await _tab(tester, 0);
      expect(fixture.activities, requests);
      expect(fixture.routes.pushes, 1);
      await tester.tap(find.byTooltip('Open profile'));
      await tester.pumpAndSettle();
      expect(
          tester
              .widget<MainNavigationBar>(find.byType(MainNavigationBar))
              .currentIndex,
          3);
      await _tab(tester, 0);
      await tester.ensureVisible(find.text('View all'));
      await tester.tap(find.text('View all'));
      await tester.pumpAndSettle();
      expect(
          tester
              .widget<MainNavigationBar>(find.byType(MainNavigationBar))
              .currentIndex,
          2);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(
          tester
              .widget<MainNavigationBar>(find.byType(MainNavigationBar))
              .currentIndex,
          0);
      expect(fixture.routes.pushes, 1);
    });
  });

  testWidgets('Profile drafts survive switching and inactive polling pauses',
      (tester) async {
    final fixture = _Fixture();
    await _mount(tester, fixture, run: () async {
      await _tab(tester, 3);
      await tester.ensureVisible(find.text('Edit'));
      await tester.tap(find.text('Edit'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField).first, '181');
      final state = tester.state(find.byType(ProfileScreen));
      await _tab(tester, 0);
      final requests = fixture.profiles;
      await tester.pump(const Duration(seconds: 15));
      expect(fixture.profiles, requests);
      await _tab(tester, 3);
      expect(tester.state(find.byType(ProfileScreen)), same(state));
      expect(
          tester
              .widget<TextFormField>(find.byType(TextFormField).first)
              .controller!
              .text,
          '181');
      await tester.ensureVisible(find.text('Imperial'));
      await tester.tap(find.text('Imperial'));
      await tester.pumpAndSettle();
      expect(
          tester
              .widget<TextFormField>(find.byType(TextFormField).first)
              .controller!
              .text,
          '5.94');
      await tester.ensureVisible(find.text('Dark mode'));
      await tester.tap(find.text('Dark mode'));
      await tester.pumpAndSettle();
      expect(
          Theme.of(tester.element(find.byType(MainNavigationBar))).brightness,
          Brightness.dark);
      await _tab(tester, 0);
      await _tab(tester, 3);
      expect(
          tester
              .widget<TextFormField>(find.byType(TextFormField).first)
              .controller!
              .text,
          '5.94');
      await tester.ensureVisible(find.text('Cancel'));
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      final beforePoll = fixture.profiles;
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(fixture.profiles, beforePoll + 1);
    });
  });

  for (final (width, scale) in [(320.0, 2.0), (390.0, 1.0)]) {
    testWidgets(
        'Profile keeps open sections and scroll position when toggled at $width',
        (tester) async {
      final fixture = _Fixture();
      await _mount(tester, fixture, width: width, scale: scale, run: () async {
        await _tab(tester, 3);
        final profile = find.byType(ProfileScreen);
        final bar = find.byType(MainNavigationBar);
        final state = tester.state(profile);
        final scrollable = find.descendant(
          of: profile,
          matching: find.byType(Scrollable),
        );
        ScrollPosition scroll() =>
            tester.state<ScrollableState>(scrollable).position;
        final toggle = find.byType(SwitchListTile);
        final signOut = find.widgetWithText(OutlinedButton, 'Sign Out');
        for (final label in [
          'How measurements are used',
          'About display units'
        ]) {
          final row = find.text(label);
          await Scrollable.ensureVisible(tester.element(row), alignment: 0.25);
          await tester.pumpAndSettle();
          await tester.tap(row);
          await tester.pumpAndSettle();
        }
        await Scrollable.ensureVisible(tester.element(toggle), alignment: 0.35);
        await tester.pumpAndSettle();

        List<Rect> layout() => [
              for (final finder in [
                find.byType(AppBar),
                find.byTooltip('Change profile photo'),
                find.text('Alex Long Family Name'),
                find.text('Edit name'),
                find.text('Body measurements'),
                find.text('Edit'),
                find.text('176 cm'),
                find.text('72 kg'),
                find.textContaining('published MET examples'),
                find.byType(SegmentedButton<UnitSystem>),
                find.textContaining('Imperial height'),
                toggle,
                find.text('Activity History'),
                signOut,
                bar,
              ])
                tester.getRect(finder),
            ];

        expect(toggle.hitTestable(), findsOneWidget);
        final lightLayout = layout();
        final offset = scroll().pixels;
        final extent = scroll().maxScrollExtent;
        for (final brightness in [Brightness.dark, Brightness.light]) {
          await tester.tap(toggle);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 80));
          expect(layout(), lightLayout);
          await tester.pumpAndSettle();
          expect(Theme.of(tester.element(profile)).brightness, brightness);
          expect(tester.state(profile), same(state));
          expect(scroll().pixels, offset);
          expect(scroll().maxScrollExtent, extent);
          expect(layout(), lightLayout);
          scroll().jumpTo(extent);
          await tester.pumpAndSettle();
          expect(tester.getRect(signOut).bottom,
              lessThan(tester.getRect(bar).top));
          expect(signOut.hitTestable(), findsOneWidget);
          scroll().jumpTo(offset);
          await tester.pumpAndSettle();
        }
        expect(tester.takeException(), isNull);
      });
    });
  }

  testWidgets('nested routes hide the bar and return to the selected tab',
      (tester) async {
    final fixture = _Fixture();
    await _mount(tester, fixture, run: () async {
      await _tab(tester, 2);
      fixture.navigator.currentState!.pushNamed('/activity_details');
      await tester.pumpAndSettle();
      expect(find.byType(MainNavigationBar), findsNothing);
      fixture.navigator.currentState!.pop(true);
      await tester.pumpAndSettle();
      expect(
          tester
              .widget<MainNavigationBar>(find.byType(MainNavigationBar))
              .currentIndex,
          2);
      await _tab(tester, 3);
      await tester.ensureVisible(find.text('Sign Out'));
      await tester.tap(find.text('Sign Out'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Log Out'));
      await tester.pumpAndSettle();
      expect(find.byType(MainNavigationShell), findsNothing);
      expect(fixture.navigator.currentState!.canPop(), false);
      expect(find.text('/login'), findsOneWidget);
    });
  });

  for (final (width, height, scale) in [
    (320.0, 640.0, 2.0),
    (390.0, 844.0, 1.0),
    (640.0, 360.0, 2.0)
  ]) {
    testWidgets('guest shell fits $width x $height at $scale', (tester) async {
      final fixture = _Fixture();
      await _mount(tester, fixture,
          guest: true,
          width: width,
          height: height,
          scale: scale, run: () async {
        for (final index in [1, 2, 3, 0]) {
          await _tab(tester, index);
          expect(
              tester.getRect(_glass()).bottom, lessThanOrEqualTo(height - 24));
          final targets =
              find.descendant(of: _glass(), matching: find.byType(InkWell));
          expect(targets, findsNWidgets(4));
          for (var index = 0; index < 4; index++) {
            expect(tester.getSize(targets.at(index)).shortestSide,
                greaterThanOrEqualTo(48));
          }
          expect(
              find
                  .descendant(
                      of: find.byType(MainNavigationBar),
                      matching: find.text('Home'))
                  .hitTestable(),
              findsOneWidget);
          expect(tester.takeException(), isNull);
        }
        await _tab(tester, 3);
        if (height > 500) {
          tester.view.viewInsets = const FakeViewPadding(bottom: 260);
          addTearDown(tester.view.resetViewInsets);
          await tester.pumpAndSettle();
        }
        await tester.ensureVisible(find.text('Exit Guest Mode'));
        expect(find.text('Exit Guest Mode').hitTestable(), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    });
  }
}
