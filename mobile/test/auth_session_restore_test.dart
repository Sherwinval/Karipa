import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:karipa/screens/splash_screen.dart';
import 'package:karipa/services/auth_service.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('restores a saved login before routing from the splash screen',
      (tester) async {
    SharedPreferences.setMockInitialValues({
      'jwt_token': 'saved-jwt',
      'user_id': 'user-123',
      'user_name': 'Karipa User',
      'user_email': 'runner@example.com',
      'is_verified': true,
      'height': 173.0,
      'weight': 65.0,
      'profilePhoto': 'data:image/png;base64,aGVsbG8=',
      'isGuest': false,
    });

    final auth = AuthService();
    addTearDown(auth.dispose);
    await tester.pumpWidget(
      ChangeNotifierProvider<AuthService>.value(
        value: auth,
        child: MaterialApp(
          home: const SplashScreen(),
          routes: {
            '/home': (_) => const Scaffold(body: Text('Home screen')),
            '/login': (_) => const Scaffold(body: Text('Login screen')),
          },
        ),
      ),
    );

    await tester.pump(const Duration(milliseconds: 1600));
    await tester.pumpAndSettle();

    expect(auth.isAuthenticated, isTrue);
    expect(auth.token, 'saved-jwt');
    expect(auth.userId, 'user-123');
    expect(auth.name, 'Karipa User');
    expect(auth.email, 'runner@example.com');
    expect(auth.isVerified, isTrue);
    expect(auth.cachedProfile, {
      'heightCm': 173.0,
      'weightKg': 65.0,
      'photoData': 'data:image/png;base64,aGVsbG8=',
    });
    expect(find.text('Home screen'), findsOneWidget);
    expect(find.text('Login screen'), findsNothing);
  });
}
