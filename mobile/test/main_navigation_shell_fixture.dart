part of 'main_navigation_shell_test.dart';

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
  bool dark = false,
  bool favorites = false,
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
          if (favorites)
            ChangeNotifierProvider(
                create: (context) =>
                    FavoriteRoutesProvider(context.read<AuthService>())),
          ChangeNotifierProvider(create: (_) => UnitPreferences()),
          ChangeNotifierProvider(
              create: (_) => ThemeService()..toggleTheme(dark)),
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
                      builder: (_) {
                        if (settings
                            case RouteSettings(
                              name: '/activity_details',
                              arguments: {
                                'activity': final ActivityModel activity
                              },
                            )) {
                          return ActivityDetailsScreen(activity: activity);
                        }
                        return Scaffold(
                            appBar: AppBar(title: Text(settings.name!)),
                            body: const Text('Secondary screen'));
                      }),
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
