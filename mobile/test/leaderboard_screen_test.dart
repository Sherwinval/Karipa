import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:karipa/screens/leaderboard_screen.dart';
import 'package:karipa/services/api_service.dart';
import 'package:karipa/services/auth_service.dart';
import 'package:karipa/services/unit_preferences.dart';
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

Future<void> mount(WidgetTester tester,
    {bool guest = false,
    bool imperial = false,
    double width = 412,
    double height = 1000,
    double textScale = 1,
    DateTime Function()? now,
    ValueNotifier<int>? tab}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, height);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  SharedPreferences.setMockInitialValues({
    if (!guest) 'token': 'test-token',
    if (!guest) 'userId': '1',
    'isGuest': guest,
    'name': 'Alex Member',
    'unitSystem': imperial ? 'imperial' : 'metric',
  });
  final screen = LeaderboardScreen(
      now: now ?? () => DateTime.utc(2026, 6, 20, 15, 59, 59));
  await tester.pumpWidget(MultiProvider(
    providers: [
      ChangeNotifierProvider(create: (_) => AuthService()),
      ChangeNotifierProvider(create: (_) => UnitPreferences())
    ],
    child: MaterialApp(
        routes: {
          '/login': (_) => const Scaffold(body: Text('Login destination'))
        },
        builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!),
        home: tab == null
            ? screen
            : ValueListenableBuilder<int>(
                valueListenable: tab,
                builder: (_, index, child) => MainTabScope(
                    index: index,
                    routeIsCurrent: true,
                    select: (index) => tab.value = index,
                    child: screen))),
  ));
  await tester.pumpAndSettle();
}

void main() {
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
      'activity tabs request separate rankings and show encouraging empty states',
      (tester) async {
    final filters = <String?>[];
    await http.runWithClient(() async {
      await mount(tester);
      for (final label in ['Walking', 'Jogging', 'Running', 'Cycling', 'All']) {
        final chip = find.widgetWithText(ChoiceChip, label);
        await tester.ensureVisible(chip);
        await tester.tap(chip);
        await tester.pumpAndSettle();
        expect(tester.widget<ChoiceChip>(chip).selected, isTrue);
        expect(
            find.textContaining('Your chance to be up here!'), findsOneWidget);
        if (label != 'All') {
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
      await tester.drag(find.byType(ListView), const Offset(0, -500));
      await tester.pumpAndSettle();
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
      expect(find.text('2 activities'), findsNWidgets(2));
      expect(find.textContaining('Sun, Jun 14'), findsOneWidget);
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
      expect(find.textContaining('to move ahead'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    }, () => MockClient((_) async => response(board(below50: true))));
  });

  testWidgets('fresh empty week encourages all activity types', (tester) async {
    await http.runWithClient(() async {
      await mount(tester);
      expect(find.text('A fresh week starts here'), findsOneWidget);
      expect(find.textContaining('Complete an activity'), findsWidgets);
      expect(find.text('Your weekly rank'), findsOneWidget);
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
