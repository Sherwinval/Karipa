part of 'profile_measurements_display_test.dart';

Future<void> _profileFixture(
  WidgetTester tester, {
  bool guest = false,
  double scale = 1,
  Brightness brightness = Brightness.light,
  bool settle = true,
  Future<http.Response> Function()? get,
  Future<http.Response> Function(http.Request)? patch,
  required Future<void> Function() run,
}) async {
  SharedPreferences.setMockInitialValues(guest
      ? {'isGuest': true}
      : {
          'token': 'test-token',
          'userId': 'fixture',
          'name': 'Alexandria A Very Long Family Name',
        });
  await http.runWithClient(() async {
    await tester.pumpWidget(MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => AuthService()),
          ChangeNotifierProvider(create: (_) => UnitPreferences()),
          ChangeNotifierProvider(create: (_) => ThemeService()),
        ],
        child: MaterialApp(
          theme: AppTheme.buildTheme(
              brightness: brightness, useGoogleFonts: false),
          builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                  textScaler: TextScaler.linear(scale),
                  disableAnimations: true),
              child: child!),
          home: const ProfileScreen(),
        )));
    if (settle) {
      await tester.pumpAndSettle();
    } else {
      await tester.pump();
      await tester.pump();
    }
    try {
      await run();
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
    }
  },
      () => MockClient((request) async {
            if (request.method == 'PATCH' && patch != null) {
              return patch(request);
            }
            if (request.url.path == '/api/health') {
              return http.Response(
                  '{"status":"ok","service":"karipa-backend"}', 200);
            }
            if (request.url.path == '/api/auth/refresh') {
              return http.Response('{}', 401);
            }
            if (get != null) return get();
            return http.Response('{"success":true,"profile":{}}', 200);
          }));
}
