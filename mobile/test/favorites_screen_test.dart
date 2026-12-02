import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:karipa/screens/favorites_screen.dart';
import 'package:karipa/services/auth_service.dart';
import 'package:karipa/services/favorite_routes_provider.dart';
import 'package:karipa/services/unit_preferences.dart';
import 'package:karipa/widgets/route_map_widget.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'favorite_routes_provider_test.dart' show route;

void main() {
  late BuiltInMapCachingProvider cache;
  setUpAll(() {
    cache = BuiltInMapCachingProvider.getOrCreateInstance(
        cacheDirectory: Directory('build/favorites-test-cache').absolute.path,
        maxCacheSize: null,
        readOnly: true);
  });
  tearDownAll(() => cache.destroy());

  Future<FavoriteRoutesProvider> pump(WidgetTester tester,
      {bool populated = false, bool imperial = false, double scale = 1}) async {
    SharedPreferences.setMockInitialValues({
      if (populated)
        FavoriteRoutesProvider.storageKey: [jsonEncode(route().toJson())],
      if (imperial) 'unitSystem': 'imperial',
    });
    final auth = AuthService();
    await auth.initialized;
    final favorites = FavoriteRoutesProvider(auth);
    final units = UnitPreferences();
    await units.initialized;
    await favorites.loadFavorites();
    addTearDown(() {
      favorites.dispose();
      units.dispose();
      auth.dispose();
    });
    await tester.pumpWidget(MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: favorites),
          ChangeNotifierProvider.value(value: units),
        ],
        child: MaterialApp(
          builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(scale)),
              child: child!),
          home: const FavoritesScreen(),
          onGenerateRoute: (settings) => MaterialPageRoute(
              settings: settings,
              builder: (_) => Scaffold(body: Text(settings.name!))),
        )));
    await tester.pumpAndSettle();
    return favorites;
  }

  testWidgets('empty state offers route planning', (tester) async {
    await pump(tester);
    expect(find.text('Your favorite routes belong here'), findsOneWidget);
    await tester.tap(find.text('Plan a new route'));
    await tester.pumpAndSettle();
    expect(find.text('/activity_selection'), findsOneWidget);
  });

  testWidgets(
      'lists geometry, unit preference, preview and starts the saved route',
      (tester) async {
    final tile = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+aEOQAAAAASUVORK5CYII=');
    await http.runWithClient(() async {
      await pump(tester, populated: true, imperial: true);
      expect(find.text('Park loop'), findsOneWidget);
      expect(find.textContaining('1.55 mi'), findsOneWidget);
      expect(find.text('walking'), findsOneWidget);
      final map = tester.widget<RouteMapWidget>(find.byType(RouteMapWidget));
      expect(map.routePoints.length, 2);
      await tester.tap(find.text('Park loop'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Start This Route'));
      await tester.tap(find.text('Start This Route'));
      await tester.pumpAndSettle();
      final context = tester.element(find.text('/ready_to_start'));
      final args =
          ModalRoute.of(context)!.settings.arguments! as Map<String, dynamic>;
      expect(args['activity'], 'walking');
      expect(args['route'].coordinates.length, 2);
      await tester.pumpWidget(const SizedBox.shrink());
    },
        () => MockClient((_) async => http.Response.bytes(tile, 200,
            headers: {'content-type': 'image/png'})));
  });

  testWidgets('remove heart persists and shows confirmation', (tester) async {
    final tile = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+aEOQAAAAASUVORK5CYII=');
    await http.runWithClient(() async {
      final favorites = await pump(tester, populated: true);
      await tester.tap(find.byTooltip('Remove from favorites'));
      await tester.pumpAndSettle();
      expect(favorites.favorites, isEmpty);
      expect(find.text('Route removed from favorites'), findsOneWidget);
      expect(find.text('Your favorite routes belong here'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
        () => MockClient((_) async => http.Response.bytes(tile, 200,
            headers: {'content-type': 'image/png'})));
  });

  testWidgets('empty state fits narrow screen with enlarged text',
      (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await pump(tester, scale: 2);
    await tester.ensureVisible(find.text('Plan a new route'));
    expect(tester.takeException(), isNull);
  });
}
