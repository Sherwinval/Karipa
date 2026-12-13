import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:karipa/config/api_config.dart';
import 'package:karipa/main.dart';
import 'package:karipa/services/auth_service.dart';
import 'package:karipa/services/theme_service.dart';
import 'package:karipa/services/unit_preferences.dart';
import 'package:karipa/widgets/karipa_logo.dart';

void main() {
  testWidgets('Karipa app launches smoke test', (WidgetTester tester) async {
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => AuthService()),
          ChangeNotifierProvider(create: (_) => ThemeService()),
          ChangeNotifierProvider(create: (_) => UnitPreferences()),
        ],
        child: const KaripaApp(),
      ),
    );

    expect(find.byType(KaripaLogo), findsOneWidget);
    expect(find.byType(Image), findsNWidgets(2));
    expect(tester.takeException(), isNull);

    // Dispose before draining the existing splash delay to avoid navigation.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1600));
  });

  testWidgets('an expired session shows one sign-in prompt', (tester) async {
    SharedPreferences.setMockInitialValues({'token': 'expired-jwt'});
    final auth = AuthService();
    addTearDown(auth.dispose);
    await auth.initialized;
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: auth),
          ChangeNotifierProvider(create: (_) => ThemeService()),
          ChangeNotifierProvider(create: (_) => UnitPreferences()),
        ],
        child: const KaripaApp(),
      ),
    );

    await Future.wait([
      auth.expireSession('expired-jwt'),
      auth.expireSession('expired-jwt'),
    ]);
    await tester.pumpAndSettle();
    expect(find.text(SessionExpiredException.message), findsOneWidget);
    expect(
        tester.state<NavigatorState>(find.byType(Navigator)).canPop(), isFalse);
    await tester.pump(const Duration(seconds: 2));
    expect(find.text(SessionExpiredException.message), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
