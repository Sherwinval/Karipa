import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:karipa/models/route_model.dart';
import 'package:karipa/services/auth_service.dart';
import 'package:karipa/services/favorite_routes_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

PathRoute route([String id = 'generated']) => PathRoute.fromJson({
      'id': id,
      'name': 'Park loop',
      'activityType': 'walking',
      'distanceKm': 2.5,
      'durationSeconds': 1800,
      'targetDistanceKm': 2.5,
      'geometry': {
        'type': 'LineString',
        'coordinates': [
          [121.0, 25.0],
          [121.01, 25.01]
        ]
      },
      'features': {'isLoop': true},
    });

Future<FavoriteRoutesProvider> ready(AuthService auth,
    {http.Client? client}) async {
  await auth.initialized;
  final provider = FavoriteRoutesProvider(auth, client: client);
  await Future<void>.delayed(Duration.zero);
  return provider;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test(
      'guest toggle persists complete geometry, survives reload, renames and removes',
      () async {
    final auth = AuthService();
    final provider = await ready(auth);
    await provider.toggleFavorite(route());
    expect(provider.isFavorite(route('different-id')), isTrue);
    final prefs = await SharedPreferences.getInstance();
    final json = jsonDecode(
        prefs.getStringList(FavoriteRoutesProvider.storageKey)!.single);
    expect(json['geometry']['coordinates'], [
      [121.0, 25.0],
      [121.01, 25.01]
    ]);
    final restored = await ready(auth);
    expect(restored.favorites.single.coordinates.length, 2);
    await restored.renameFavorite('generated', 'Morning walk');
    await restored.loadFavorites();
    expect(restored.favorites.single.name, 'Morning walk');
    await restored.toggleFavorite(route('different-id'));
    expect(restored.favorites, isEmpty);
    expect(prefs.getStringList(FavoriteRoutesProvider.storageKey), isEmpty);
    provider.dispose();
    restored.dispose();
    auth.dispose();
  });

  test(
      'authenticated storage sends JWT and complete route, uses returned ID for rename/delete',
      () async {
    SharedPreferences.setMockInitialValues({'token': 'jwt', 'userId': '7'});
    final calls = <http.Request>[];
    final client = MockClient((request) async {
      calls.add(request);
      expect(request.headers['Authorization'], 'Bearer jwt');
      switch (request.method) {
        case 'GET':
          return http.Response(
              jsonEncode({'success': true, 'routes': []}), 200);
        case 'POST':
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          expect(body['geometry']['coordinates'], hasLength(2));
          return http.Response(
              jsonEncode({
                'success': true,
                'route': {...body, 'id': '42'}
              }),
              201);
        default:
          return http.Response('{"success":true}', 200);
      }
    });
    final auth = AuthService();
    final provider = await ready(auth, client: client);
    await provider.toggleFavorite(route());
    expect(provider.favorites.single.id, '42');
    expect(provider.isFavorite(route()), isTrue);
    await provider.renameFavorite('42', 'River walk');
    await provider.removeFavorite('42');
    expect(calls.map((r) => r.method), ['GET', 'POST', 'PATCH', 'DELETE']);
    expect(calls.last.url.path, '/api/routes/42');
    expect(
        (await SharedPreferences.getInstance())
            .containsKey(FavoriteRoutesProvider.storageKey),
        isFalse);
    provider.dispose();
    auth.dispose();
  });

  test('optimistic add rolls back on API failure', () async {
    SharedPreferences.setMockInitialValues({'token': 'jwt', 'userId': '7'});
    final result = Completer<http.Response>();
    final auth = AuthService();
    final provider = await ready(auth,
        client: MockClient((r) => r.method == 'GET'
            ? Future.value(http.Response('{"success":true,"routes":[]}', 200))
            : result.future));
    final pending = provider.toggleFavorite(route());
    expect(provider.isFavorite(route()), isTrue);
    final failure = expectLater(pending, throwsException);
    result.complete(
        http.Response('{"success":false,"message":"Unavailable"}', 503));
    await failure;
    expect(provider.favorites, isEmpty);
    expect(provider.saving, isFalse);
    expect(provider.error, isNotNull);
    provider.dispose();
    auth.dispose();
  });

  test(
      'account change discards a late authenticated response and loads guest storage',
      () async {
    SharedPreferences.setMockInitialValues({
      'token': 'jwt',
      'userId': '7',
      FavoriteRoutesProvider.storageKey: [
        jsonEncode(route('guest-route').toJson())
      ]
    });
    final response = Completer<http.Response>();
    final auth = AuthService();
    await auth.initialized;
    final provider = FavoriteRoutesProvider(auth,
        client: MockClient((_) => response.future));
    await Future<void>.delayed(Duration.zero);
    await auth.logout();
    await auth.continueAsGuest();
    await Future<void>.delayed(Duration.zero);
    expect(provider.favorites.single.id, 'guest-route');
    response.complete(http.Response(
        jsonEncode({
          'success': true,
          'routes': [route('account-route').toJson()]
        }),
        200));
    await Future<void>.delayed(Duration.zero);
    expect(provider.favorites.single.id, 'guest-route');
    provider.dispose();
    auth.dispose();
  });
  test('failed authenticated removal restores the saved favorite', () async {
    SharedPreferences.setMockInitialValues({'token': 'jwt', 'userId': '7'});
    final response = Completer<http.Response>();
    final auth = AuthService();
    final provider = await ready(auth, client: MockClient((request) async {
      if (request.method == 'GET') {
        return http.Response(
            jsonEncode({
              'success': true,
              'routes': [route('42').toJson()]
            }),
            200);
      }
      return response.future;
    }));
    final pending = provider.removeFavorite('42');
    expect(provider.favorites, isEmpty);
    final failure = expectLater(pending, throwsException);
    response.complete(http.Response('{"success":false}', 500));
    await failure;
    expect(provider.favorites.single.id, '42');
    provider.dispose();
    auth.dispose();
  });

  test('legacy favorites without geometry can be removed independently',
      () async {
    SharedPreferences.setMockInitialValues({
      FavoriteRoutesProvider.storageKey: [
        jsonEncode({'id': 'legacy-one', 'name': 'Old route'}),
        jsonEncode({'id': 'legacy-two', 'name': 'Another old route'}),
      ]
    });
    final auth = AuthService();
    final provider = await ready(auth);
    expect(
        provider.isFavorite(PathRoute.fromJson({'id': 'unrelated'})), isFalse);
    await provider.toggleFavorite(provider.favorites.first);
    expect(provider.favorites.single.id, 'legacy-two');
    provider.dispose();
    auth.dispose();
  });
}
