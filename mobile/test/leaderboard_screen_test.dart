import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:karipa/screens/leaderboard_screen.dart';
import 'package:karipa/screens/main_navigation_shell.dart';
import 'package:karipa/services/api_service.dart';
import 'package:karipa/services/auth_service.dart';
import 'package:karipa/services/theme_service.dart';
import 'package:karipa/services/unit_preferences.dart';
import 'package:karipa/theme/app_theme.dart';
import 'package:karipa/widgets/main_navigation_bar.dart';
import 'package:karipa/widgets/main_tab_scope.dart';

const avatar =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+aD1sAAAAASUVORK5CYII=';
Map<String, dynamic> entry(int rank, String name,
        {bool current = false, String? photo}) =>
    {
      'rank': rank,
      'userId': '$rank',
      'name': name,
      'profilePhoto': photo,
      'totalDistanceKm': rank == 1 ? 12 : 9,
      'activityCount': 2,
      'isCurrentUser': current,
      'qualifies': true,
      'distanceToNextRankKm': rank == 1 ? null : 3.00001,
    };
Map<String, dynamic> board({bool empty = false, bool below50 = false}) => {
      'success': true,
      'weekStart': '2026-06-13T16:00:00Z',
      'nextResetAt': '2026-06-20T16:00:00Z',
      'timezone': 'Asia/Manila',
      'entries': empty
          ? []
          : [
              entry(1, 'Alex Member',
                  current: !below50, photo: 'data:image/png;base64,$avatar'),
              entry(2, 'Jordan Athlete', photo: 'invalid-photo')
            ],
      'currentUser': empty
          ? {
              'rank': null,
              'name': 'Alex Member',
              'totalDistanceKm': 0,
              'activityCount': 0,
              'qualifies': false,
            }
          : entry(below50 ? 73 : 1, 'Alex Member', current: true),
    };
http.Response response(Map<String, dynamic> data) =>
    http.Response(jsonEncode(data), 200);

Map<String, dynamic> fullBoard({bool longNames = false}) {
  final now = DateTime.now().toUtc().add(const Duration(hours: 8));
  final start = DateTime.utc(now.year, now.month, now.day)
      .subtract(Duration(days: now.weekday % 7, hours: 8));
  return {
    ...board(),
    'weekStart': start.toIso8601String(),
    'nextResetAt': start.add(const Duration(days: 7)).toIso8601String(),
    'entries': [
      ...board()['entries'] as List,
      entry(3, longNames ? 'Alexandra Marie de los Santos Bautista' : 'Carlo'),
      for (var i = 4; i < 17; i++) entry(i, 'Member $i', current: i == 16),
    ],
    'currentUser': entry(16, 'Member 16', current: true),
  };
}

Future<void> mount(WidgetTester tester,
    {bool guest = false,
    bool imperial = false,
    bool verified = true,
    bool throughHome = false,
    Brightness brightness = Brightness.light,
    bool settle = true,
    double width = 412,
    double height = 1000,
    double textScale = 1,
    DateTime Function()? now,
    ValueNotifier<int>? tab}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, height);
  tester.view.padding = const FakeViewPadding(top: 24, bottom: 24);
  tester.view.viewPadding = const FakeViewPadding(top: 24, bottom: 24);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPadding);
  addTearDown(tester.view.resetViewPadding);
  SharedPreferences.setMockInitialValues({
    if (!guest) 'token': 'test-token',
    if (!guest) 'userId': '1',
    'isGuest': guest,
    'name': 'Alex Member',
    'user_email': 'alex@example.test',
    'is_verified': verified,
    'unitSystem': imperial ? 'imperial' : 'metric',
  });
  final screen = LeaderboardScreen(
      now: now ?? () => DateTime.utc(2026, 6, 20, 15, 59, 59));
  await tester.pumpWidget(MultiProvider(
    providers: [
      ChangeNotifierProvider(create: (_) => AuthService()),
      ChangeNotifierProvider(create: (_) => UnitPreferences()),
      ChangeNotifierProvider(create: (_) => ThemeService()),
    ],
    child: MaterialApp(
        theme:
            AppTheme.buildTheme(brightness: brightness, useGoogleFonts: false),
        routes: {
          '/login': (_) => const Scaffold(body: Text('Login destination')),
          '/activity_selection': (_) =>
              const Scaffold(body: Text('Activity selection destination')),
          '/otp': (context) {
            final args = ModalRoute.of(context)!.settings.arguments as Map;
            return Scaffold(body: Text('Verify ${args['email']}'));
          },
        },
        builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!),
        home: throughHome
            ? const MainNavigationShell()
            : tab == null
                ? screen
                : ValueListenableBuilder<int>(
                    valueListenable: tab,
                    builder: (_, index, child) => MainTabScope(
                        index: index,
                        routeIsCurrent: true,
                        select: (index) => tab.value = index,
                        child: screen))),
  ));
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
  }
}

Future<void> chooseActivity(WidgetTester tester, String from, String to) async {
  await tester.tap(find.widgetWithText(OutlinedButton, from));
  await tester.pumpAndSettle();
  final selected = find.widgetWithText(MenuItemButton, from);
  expect(find.descendant(of: selected, matching: find.byIcon(Icons.check)),
      findsOneWidget);
  await tester.tap(find.widgetWithText(MenuItemButton, to));
  await tester.pumpAndSettle();
  expect(find.byType(MenuItemButton), findsNothing);
}

void main() {
  for (final brightness in Brightness.values) {
    testWidgets('Home opens the full leaders section in ${brightness.name}',
        (tester) async {
      final data = fullBoard();
      final entries = data['entries'] as List;
      entries[0]['name'] = 'Alex';
      entries[0]['isCurrentUser'] = false;
      entries[1]['name'] = 'Bea';
      await http.runWithClient(() async {
        await mount(tester,
            throughHome: true, brightness: brightness, width: 650, height: 750);
        final navigation = find.byType(MainNavigationBar);
        final glassBounds = tester.getRect(navigation);
        await tester.tap(find.descendant(
            of: navigation, matching: find.text('Leaderboard')));
        await tester.pumpAndSettle();
        expect(find.text('Weekly Leaderboard'), findsOneWidget);
        expect(tester.getRect(navigation), glassBounds);
        expect(
            find.byKey(const ValueKey('leader-places-inline')), findsOneWidget);
        final strip = find.byKey(const ValueKey('weekly-rank-strip'));
        for (var rank = 1; rank <= 3; rank++) {
          final place = find.byKey(ValueKey('leaderboard-member-$rank'));
          expect(tester.getBottomRight(place).dy,
              lessThan(tester.getTopLeft(strip).dy));
        }
        expect(tester.getCenter(find.text('Bea')).dx,
            lessThan(tester.getCenter(find.text('Carlo')).dx));
        expect(tester.getCenter(find.text('Alex')).dy,
            lessThan(tester.getCenter(find.text('Bea')).dy));
        expect(find.text('#16 · 9.00 km'), findsOneWidget);
        final lastRow = find.byKey(const ValueKey('leaderboard-member-16'));
        await tester.scrollUntilVisible(lastRow, 250);
        await Scrollable.ensureVisible(tester.element(lastRow), alignment: 1);
        await tester.pumpAndSettle();
        expect(tester.getTopLeft(lastRow).dy,
            greaterThanOrEqualTo(tester.getTopLeft(find.byType(ListView)).dy));
        expect(tester.getBottomRight(lastRow).dy,
            lessThan(tester.getTopLeft(strip).dy));
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      },
          () => MockClient((request) async => response(
              request.url.path.endsWith('/leaderboard/weekly')
                  ? data
                  : {'success': true, 'activities': [], 'profile': {}})));
    });
  }

  testWidgets('the activity menu anchors to its control and closes outside',
      (tester) async {
    var requests = 0;
    await http.runWithClient(() async {
      await mount(tester, width: 390, height: 750);
      final filter = find.byKey(const ValueKey('leaderboard-activity'));
      final anchor = tester.getRect(filter);
      await tester.tap(filter);
      await tester.pumpAndSettle();
      final first =
          tester.getRect(find.widgetWithText(MenuItemButton, 'All activities'));
      final last =
          tester.getRect(find.widgetWithText(MenuItemButton, 'Cycling'));
      expect(first.top, inInclusiveRange(anchor.bottom, anchor.bottom + 24));
      expect(first.left, lessThanOrEqualTo(anchor.right));
      expect(first.right, lessThanOrEqualTo(390));
      expect(last.bottom, lessThanOrEqualTo(750));
      await tester.tapAt(const Offset(20, 40));
      await tester.pumpAndSettle();
      expect(find.byType(MenuItemButton), findsNothing);
      expect(find.widgetWithText(OutlinedButton, 'All activities'),
          findsOneWidget);
      expect(requests, 1);
      await tester.pumpWidget(const SizedBox());
    },
        () => MockClient((_) async {
              requests++;
              return response(board());
            }));
  });

  testWidgets('shared first rank gets equal feature rows in server order',
      (tester) async {
    final data = board();
    data['entries'] = [
      entry(1, 'Alex'),
      {...entry(2, 'Bea'), 'rank': 1, 'totalDistanceKm': 12},
      entry(3, 'Carlo'),
    ];
    await http.runWithClient(() async {
      await mount(tester);
      final alex = find.byKey(const ValueKey('leaderboard-member-1'));
      final bea = find.byKey(const ValueKey('leaderboard-member-2'));
      final carlo = find.byKey(const ValueKey('leaderboard-member-3'));
      expect(
          tester.getBottomLeft(alex).dy, lessThan(tester.getTopLeft(bea).dy));
      expect(
          tester.getBottomLeft(bea).dy, lessThan(tester.getTopLeft(carlo).dy));
      final firstDistance =
          find.descendant(of: alex, matching: find.text('12.00 km'));
      final secondDistance =
          find.descendant(of: bea, matching: find.text('12.00 km'));
      expect(tester.widget<Text>(firstDistance).textSpan?.style,
          tester.widget<Text>(secondDistance).textSpan?.style);
      expect(find.text('#1'), findsNWidgets(2));
      expect(find.text('#2'), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    }, () => MockClient((_) async => response(data)));
  });

  testWidgets('long names and distances fit ranked rows at 320 with 200% text',
      (tester) async {
    final data = fullBoard(longNames: true);
    (data['entries'] as List)[2]['totalDistanceKm'] = 123456.78;
    await http.runWithClient(() async {
      await mount(tester,
          width: 320, height: 950, textScale: 2, brightness: Brightness.dark);
      final title =
          tester.renderObject<RenderParagraph>(find.text('Weekly Leaderboard'));
      expect(title.didExceedMaxLines, isFalse);
      expect(
          tester
              .getTopLeft(find.byKey(const ValueKey('leaderboard-activity')))
              .dy,
          greaterThan(tester
              .getBottomLeft(find.byKey(const ValueKey('leaderboard-week')))
              .dy));
      await tester.tap(find.byKey(const ValueKey('leaderboard-activity')));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(MenuItemButton, 'Cycling').hitTestable(),
          findsOneWidget);
      final menu =
          tester.getRect(find.widgetWithText(MenuItemButton, 'Cycling'));
      expect(menu.left, greaterThanOrEqualTo(0));
      expect(menu.right, lessThanOrEqualTo(320));
      expect(menu.bottom, lessThanOrEqualTo(950));
      await tester.tapAt(const Offset(10, 32));
      await tester.pumpAndSettle();
      expect(find.byType(MenuItemButton), findsNothing);
      final places = find.byKey(const ValueKey('leader-places-stacked'));
      await tester.scrollUntilVisible(places, 160);
      expect(places, findsOneWidget);
      final lastRow = find.byKey(const ValueKey('leaderboard-member-16'));
      await tester.scrollUntilVisible(lastRow, 260);
      await Scrollable.ensureVisible(tester.element(lastRow), alignment: 1);
      await tester.pumpAndSettle();
      final strip = find.byKey(const ValueKey('weekly-rank-strip'));
      expect(tester.getBottomRight(lastRow).dy,
          lessThan(tester.getTopLeft(strip).dy));
      final privacy = find.textContaining('Activity details are private.');
      await tester.scrollUntilVisible(privacy, 120);
      await Scrollable.ensureVisible(tester.element(privacy), alignment: 1);
      await tester.pumpAndSettle();
      expect(tester.getBottomRight(privacy).dy,
          lessThan(tester.getTopLeft(strip).dy));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    }, () => MockClient((_) async => response(data)));
  });

  testWidgets('week sheet ticks and refresh keeps the board on its filter',
      (tester) async {
    final filters = <String?>[];
    var now = DateTime.utc(2026, 6, 20, 15, 59, 51);
    final pending = Completer<http.Response>();
    final runningBoard = board(below50: true);
    await http.runWithClient(() async {
      await mount(tester, now: () => now);
      await chooseActivity(tester, 'All activities', 'Running');
      expect(find.text('#73 · 9.00 km'), findsOneWidget);
      await tester.tap(find.text('Jun 14 – Jun 20'));
      await tester.pumpAndSettle();
      expect(find.text('Week details'), findsOneWidget);
      expect(find.text('Move together this week'), findsOneWidget);
      expect(find.text('Sun, Jun 14 – Sat, Jun 20 (PHT)'), findsOneWidget);
      expect(find.textContaining('Sun 12:00 AM PHT'), findsOneWidget);
      expect(find.text('Resets in 0d 0h 0m 9s'), findsOneWidget);
      now = now.add(const Duration(seconds: 2));
      await tester.pump(const Duration(seconds: 2));
      expect(find.text('Resets in 0d 0h 0m 7s'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(filters, [null, 'running']);
      await tester.tap(find.byTooltip('Refresh leaderboard'));
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.text('#73 · 9.00 km'), findsNothing);
      expect(find.widgetWithText(OutlinedButton, 'Running'), findsOneWidget);
      pending.complete(response(runningBoard));
      await tester.pumpAndSettle();
      expect(find.text('#73 · 9.00 km'), findsOneWidget);
      expect(filters, [null, 'running', 'running']);
      await tester.pumpWidget(const SizedBox());
    },
        () => MockClient((request) async {
              filters.add(request.url.queryParameters['activityType']);
              if (filters.length == 3) return pending.future;
              return response(
                  filters.last == 'running' ? runningBoard : board());
            }));
  });

  testWidgets('an unverified member can open their existing verification route',
      (tester) async {
    await http.runWithClient(() async {
      await mount(tester, verified: false);
      expect(find.text('Could not load the leaderboard'), findsOneWidget);
      await tester.tap(find.text('Verify your email'));
      await tester.pumpAndSettle();
      expect(find.text('Verify alex@example.test'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
        () => MockClient((_) async => http.Response(
            jsonEncode({'message': 'Invalid or expired token'}), 401)));
  });

  testWidgets('initial loading shows no fabricated places or user rank',
      (tester) async {
    final pending = Completer<http.Response>();
    await http.runWithClient(() async {
      await mount(tester, settle: false);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.text('Your weekly rank'), findsNothing);
      expect(find.text('This week’s leaders'), findsNothing);
      pending.complete(response(board()));
      await tester.pumpAndSettle();
      expect(find.text('This week’s leaders'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    }, () => MockClient((_) => pending.future));
  });

  testWidgets('rejected authentication keeps the leaderboard in the app',
      (tester) async {
    final paths = <String>[];
    await http.runWithClient(() async {
      await mount(tester);
      expect(find.text('Could not load the leaderboard'), findsOneWidget);
      expect(find.textContaining('still signed in'), findsOneWidget);
      expect(find.text('Sign in'), findsNothing);
      expect(find.text('Login destination'), findsNothing);
      expect(
          paths, ['/api/activities/leaderboard/weekly', '/api/auth/refresh']);
      await tester.pumpWidget(const SizedBox());
    },
        () => MockClient((request) async {
              paths.add(request.url.path);
              return http.Response(
                  jsonEncode({'message': 'Invalid or expired token'}), 401);
            }));
  });

  testWidgets(
      'activity sheet requests separate rankings and shows filtered empty states',
      (tester) async {
    final filters = <String?>[];
    await http.runWithClient(() async {
      await mount(tester);
      var selected = 'All activities';
      for (final label in [
        'Walking',
        'Jogging',
        'Running',
        'Cycling',
        'All activities'
      ]) {
        await chooseActivity(tester, selected, label);
        selected = label;
        expect(
            find.textContaining('Your chance to be up here!'), findsOneWidget);
        if (label != 'All activities') {
          expect(find.textContaining('No ${label.toLowerCase()} distances yet'),
              findsOneWidget);
        }
      }
      expect(filters, [null, 'walking', 'jogging', 'running', 'cycling', null]);
      await tester.pumpWidget(const SizedBox());
    },
        () => MockClient((request) async {
              filters.add(request.url.queryParameters['activityType']);
              return response(board(empty: true));
            }));
  });

  testWidgets('landscape summary scrolls without overflowing', (tester) async {
    await http.runWithClient(() async {
      await mount(tester, width: 740, height: 360, textScale: 1.5);
      final list = find.byType(ListView);
      final scroll =
          find.descendant(of: list, matching: find.byType(Scrollable));
      await tester.dragFrom(tester.getTopLeft(list) + const Offset(320, 30),
          const Offset(0, -500));
      await tester.pumpAndSettle();
      expect(tester.state<ScrollableState>(scroll).position.pixels,
          greaterThan(0));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    }, () => MockClient((_) async => response(board())));
  });

  testWidgets('pull to refresh reloads the active board', (tester) async {
    var requests = 0;
    await http.runWithClient(() async {
      await mount(tester);
      await tester.drag(find.byType(ListView), const Offset(0, 400));
      await tester.pumpAndSettle();
      expect(requests, 2);
      await tester.pumpWidget(const SizedBox());
    },
        () => MockClient((_) async {
              requests++;
              return response(board());
            }));
  });

  testWidgets('unreadable image bytes fall back to initials', (tester) async {
    final data = board();
    (data['entries'] as List)[0]['profilePhoto'] = base64Encode([1, 2, 3]);
    await http.runWithClient(() async {
      await mount(tester);
      expect(find.text('AM'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    }, () => MockClient((_) async => response(data)));
  });

  testWidgets(
      'podium shows profile pictures, initials, counts, preferred metric distances and pinned rank',
      (tester) async {
    await http.runWithClient(() async {
      await mount(tester);
      expect(find.text('Weekly Leaderboard'), findsOneWidget);
      expect(find.text('Your weekly rank'), findsOneWidget);
      expect(find.textContaining('12.00 km'), findsWidgets);
      expect(find.text('Jordan Athlete'), findsOneWidget);
      expect(find.text('JA'), findsOneWidget);
      expect(find.byType(Image), findsOneWidget);
      expect(find.text('2 activities'), findsOneWidget);
      expect(find.byKey(const ValueKey('leaderboard-member-3')), findsNothing);
      expect(find.text('Top members'), findsNothing);
      expect(find.text('Jun 14 – Jun 20'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    }, () => MockClient((_) async => response(board())));
  });

  testWidgets(
      'imperial preference and rank below 50 remain visible on narrow enlarged layout',
      (tester) async {
    await http.runWithClient(() async {
      await mount(tester, imperial: true, width: 320, textScale: 1.5);
      expect(find.textContaining('5.59 mi'), findsWidgets);
      expect(find.textContaining('#73'), findsOneWidget);
      expect(find.textContaining('to move ahead'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('weekly-rank-strip')));
      await tester.pumpAndSettle();
      expect(
          find.text('1.87 mi to move ahead of the next rank'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    }, () => MockClient((_) async => response(board(below50: true))));
  });

  testWidgets('fresh empty week encourages all activity types', (tester) async {
    await http.runWithClient(() async {
      await mount(tester);
      expect(find.text('A fresh week starts here'), findsOneWidget);
      expect(find.text('Log an activity to join'), findsOneWidget);
      expect(find.text('Your weekly rank'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('weekly-rank-strip')));
      await tester.pumpAndSettle();
      expect(find.text('Activity selection destination'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    }, () => MockClient((_) async => response(board(empty: true))));
  });

  testWidgets('guest gets sign-in prompt without an authenticated API call',
      (tester) async {
    var requests = 0;
    await http.runWithClient(() async {
      await mount(tester, guest: true);
      expect(find.text('Join the weekly leaderboard'), findsOneWidget);
      expect(find.text('Sign in'), findsOneWidget);
      expect(requests, 0);
      await tester.pumpWidget(const SizedBox());
    },
        () => MockClient((_) async {
              requests++;
              return response(board());
            }));
  });

  testWidgets('network error Retry reloads successfully', (tester) async {
    var requests = 0;
    await http.runWithClient(() async {
      await mount(tester);
      expect(find.text('Could not load the leaderboard'), findsOneWidget);
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(find.text('Your weekly rank'), findsOneWidget);
      expect(requests, 2);
      await tester.pumpWidget(const SizedBox());
    },
        () => MockClient((_) async => ++requests == 1
            ? http.Response(
                jsonEncode({'message': 'Leaderboard unavailable'}), 503)
            : response(board())));
  });

  testWidgets('Sunday midnight reload removes previous week immediately',
      (tester) async {
    var now = DateTime.utc(2026, 6, 20, 15, 59, 59);
    var requests = 0;
    await http.runWithClient(() async {
      await mount(tester, now: () => now);
      now = DateTime.utc(2026, 6, 20, 16);
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(requests, 2);
      expect(find.text('A fresh week starts here'), findsOneWidget);
      expect(find.textContaining('12.00 km'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    },
        () => MockClient((_) async {
              final data = board(empty: ++requests > 1);
              if (requests > 1) {
                data['weekStart'] = '2026-06-20T16:00:00Z';
                data['nextResetAt'] = '2026-06-27T16:00:00Z';
              }
              return response(data);
            }));
  });

  testWidgets(
      'activity mutations, tab activation and foreground resume refresh',
      (tester) async {
    var requests = 0;
    final tab = ValueNotifier(1);
    await http.runWithClient(() async {
      await mount(tester, tab: tab);
      expect(requests, 1);
      ApiService.activityRevision.value++;
      await tester.pumpAndSettle();
      expect(requests, 2);
      tab.value = 0;
      await tester.pumpAndSettle();
      tab.value = 1;
      await tester.pumpAndSettle();
      expect(requests, 3);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(requests, 4);
      await tester.pumpWidget(const SizedBox());
    },
        () => MockClient((_) async {
              requests++;
              return response(board());
            }));
    tab.dispose();
  });

  testWidgets('in-flight response after disposal is ignored', (tester) async {
    final pending = Completer<http.Response>();
    await http.runWithClient(() async {
      await mount(tester, guest: true);
      // Mount an authenticated screen with its request still in flight.
      await tester.pumpWidget(const SizedBox());
      SharedPreferences.setMockInitialValues({'token': 'test', 'userId': '1'});
      await tester.pumpWidget(MultiProvider(
          providers: [
            ChangeNotifierProvider(create: (_) => AuthService()),
            ChangeNotifierProvider(create: (_) => UnitPreferences()),
          ],
          child: MaterialApp(
              home: LeaderboardScreen(now: () => DateTime.utc(2026, 6, 20)))));
      await tester.pump();
      await tester.pump();
      await tester.pumpWidget(const SizedBox());
      pending.complete(response(board()));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }, () => MockClient((_) => pending.future));
  });
}
