import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:karipa/config/api_config.dart';
import 'package:karipa/services/api_service.dart';
import 'package:karipa/services/auth_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _worker = String.fromEnvironment('API_DISCOVERY_URL',
    defaultValue: ApiConfig.defaultDiscoveryUrl);
const _explicitApi = String.fromEnvironment('API_BASE_URL');
const _oldHost = 'old-karipa.trycloudflare.com';
const _newHost = 'new-karipa.trycloudflare.com';
const _savedSession = {
  'jwt_token': 'saved-jwt',
  'user_id': '7',
  'user_name': 'Runner',
  'user_email': 'runner@example.com',
  'is_verified': true,
  'height': 175.0,
  'weight': 70.0,
  'profilePhoto': 'data:image/png;base64,aGVsbG8=',
};

http.Response _unauthorized() =>
    http.Response('{"message":"Invalid or expired token"}', 401);

http.Response _health() =>
    http.Response('{"status":"ok","service":"karipa-backend"}', 200);

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(_savedSession);
    ApiConfig.resetForTesting();
    ApiService.clearProfileCache();
  });

  test('a rejected session stays signed in and pauses background requests',
      () async {
    final auth = AuthService();
    addTearDown(auth.dispose);
    await auth.initialized;
    final requests = <String>[];

    await http.runWithClient(() async {
      expect(await auth.syncProfileUpdates(), isNull);
      expect(auth.remoteSyncPaused, isTrue);
      expect(auth.isAuthenticated, isTrue);
      expect(auth.token, 'saved-jwt');
      expect(await auth.syncProfileUpdates(), isNull);
      expect(await auth.syncProfileUpdates(), isNull);
      expect((await ApiService.getProfile())['heightCm'], 175.0);
      final prefs = await SharedPreferences.getInstance();
      for (final entry in _savedSession.entries) {
        expect(prefs.get(entry.key), entry.value);
      }
    },
        () => MockClient((request) async {
              if (request.url.path == '/api/health') return _health();
              if (request.url.toString() == _worker) {
                return http.Response('{}', 503);
              }
              requests.add(request.url.path);
              expect(request.headers['authorization'], 'Bearer saved-jwt');
              return _unauthorized();
            }));

    expect(requests, ['/api/auth/profile', '/api/auth/refresh']);
  });

  test('a successful silent renewal retries with the new token and saves it',
      () async {
    final auth = AuthService();
    addTearDown(auth.dispose);
    await auth.initialized;
    final requests = <(String, String?)>[];

    await http.runWithClient(() async {
      expect((await auth.syncProfileUpdates())?['heightCm'], 180);
    },
        () => MockClient((request) async {
              if (request.url.path == '/api/health') return _health();
              if (request.url.toString() == _worker) {
                return http.Response('{}', 503);
              }
              final bearer = request.headers['authorization'];
              final path = request.url.path;
              requests.add((path, bearer));
              if (path == '/api/auth/refresh') {
                return http.Response(
                    '{"success":true,"token":"renewed-jwt","userId":"99"}',
                    200);
              }
              if (bearer == 'Bearer saved-jwt') return _unauthorized();
              return http.Response(
                  '{"success":true,"profile":{"heightCm":180}}', 200);
            }));

    expect(requests, [
      ('/api/auth/profile', 'Bearer saved-jwt'),
      ('/api/auth/refresh', 'Bearer saved-jwt'),
      ('/api/auth/profile', 'Bearer renewed-jwt'),
    ]);
    expect(auth.remoteSyncPaused, isFalse);
    expect(auth.userId, '99');
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('jwt_token'), 'renewed-jwt');
    expect(prefs.getDouble('height'), 180);
    expect(prefs.getDouble('weight'), 70);
  });

  test(
      'profile sync resumes after a compatible backend takes over the same URL',
      () async {
    final auth = AuthService();
    addTearDown(auth.dispose);
    await auth.initialized;
    var replacement = false;
    final requests = <String>[];
    await http.runWithClient(() async {
      expect(await auth.syncProfileUpdates(), isNull);
      expect(auth.remoteSyncPaused, isTrue);
      final backend = auth.rejectedBackend!;
      await ApiConfig.checkForCompatibleBackend(backend, 'old');
      expect(auth.remoteSyncPaused, isTrue);
      replacement = true;
      await ApiConfig.checkForCompatibleBackend(backend, 'old');
      expect(auth.remoteSyncPaused, isFalse);
      expect((await auth.syncProfileUpdates())?['weightKg'], 72);
    },
        () => MockClient((request) async {
              final headers = {
                'x-karipa-instance': replacement ? 'new' : 'old'
              };
              if (request.url.toString() == _worker) {
                return http.Response('{}', 503);
              }
              final path = request.url.path;
              if (path == '/api/health') {
                return http.Response(_health().body, 200, headers: headers);
              }
              requests.add(path);
              if (!replacement) {
                return http.Response('{}', 401, headers: headers);
              }
              if (path == '/api/auth/me') return http.Response('{}', 200);
              return http.Response(
                  '{"success":true,"profile":{"weightKg":72}}', 200);
            }));
    expect(requests, [
      '/api/auth/profile',
      '/api/auth/refresh',
      '/api/auth/me',
      '/api/auth/profile',
    ]);
  });

  test('explicit logout clears the session and cached profile across restart',
      () async {
    final auth = AuthService();
    await auth.initialized;
    await auth.logout();
    expect(auth.isAuthenticated, isFalse);
    expect(auth.cachedProfile, isEmpty);
    final prefs = await SharedPreferences.getInstance();
    for (final key in _savedSession.keys) {
      expect(prefs.containsKey(key), isFalse);
    }
    auth.dispose();

    final restarted = AuthService();
    addTearDown(restarted.dispose);
    await restarted.initialized;
    expect(restarted.isAuthenticated, isFalse);
    expect(restarted.token, isNull);
  });

  test('a refresh finishing after sign-out cannot restore the session',
      () async {
    final auth = AuthService();
    addTearDown(auth.dispose);
    await auth.initialized;
    final refreshStarted = Completer<void>();
    final refreshResponse = Completer<http.Response>();
    var profileRequests = 0;
    await http.runWithClient(() async {
      final sync = auth.syncProfileUpdates();
      await refreshStarted.future;
      await auth.logout();
      refreshResponse.complete(
          http.Response('{"success":true,"token":"late-token"}', 200));
      expect(await sync, isNull);
    },
        () => MockClient((request) async {
              if (request.url.path == '/api/health') return _health();
              if (request.url.toString() == _worker) {
                return http.Response('{}', 503);
              }
              if (request.url.path == '/api/auth/refresh') {
                refreshStarted.complete();
                return refreshResponse.future;
              }
              profileRequests++;
              return _unauthorized();
            }));
    expect(profileRequests, 1);
    expect(auth.isAuthenticated, isFalse);
    expect(
        (await SharedPreferences.getInstance()).getString('jwt_token'), isNull);
  });

  test('profile sync deduplicates concurrent calls and enforces the cooldown',
      () async {
    final auth = AuthService();
    addTearDown(auth.dispose);
    await auth.initialized;
    final started = Completer<void>();
    final response = Completer<http.Response>();
    var requests = 0;

    await http.runWithClient(() async {
      final first = auth.syncProfileUpdates();
      await started.future;
      expect(await auth.syncProfileUpdates(), isNull);
      response.complete(http.Response('', 304));
      expect(await first, isNull);
      expect(await auth.syncProfileUpdates(), isNull);
      await auth.continueAsGuest();
      expect(await auth.syncProfileUpdates(), isNull);
    },
        () => MockClient((request) async {
              if (request.url.path == '/api/health') return _health();
              if (request.url.toString() == _worker) {
                return http.Response('{}', 503);
              }
              expect(request.url.path, '/api/auth/profile');
              requests++;
              if (!started.isCompleted) started.complete();
              return response.future;
            }));

    expect(requests, 1);
  });

  for (final rejectsSession in [true, false]) {
    test('a backend switch checks /auth/me once (rejects: $rejectsSession)',
        skip: _worker.isEmpty || _explicitApi.isNotEmpty, () async {
      final key = 'discoveredApiBaseUrl:${Uri.encodeComponent(_worker)}';
      SharedPreferences.setMockInitialValues({
        ..._savedSession,
        key: 'https://$_oldHost/api',
      });
      final auth = AuthService();
      addTearDown(auth.dispose);
      await auth.initialized;
      final requests = <String>[];

      await http.runWithClient(() async {
        final first = ApiService.getProfile();
        final second = ApiService.getProfile();
        if (rejectsSession) {
          await Future.wait([
            expectLater(first, completion(containsPair('heightCm', 175.0))),
            expectLater(second, completion(containsPair('heightCm', 175.0))),
          ]);
        } else {
          expect(await first, isEmpty);
          expect(await second, isEmpty);
        }
      },
          () => MockClient((request) async {
                if (request.url.toString() == _worker) {
                  return http.Response(
                      jsonEncode({
                        'success': true,
                        'url': 'https://$_newHost',
                      }),
                      200);
                }
                final host = request.url.host;
                if (request.url.path == '/api/health') {
                  return host == _oldHost || host == _newHost
                      ? _health()
                      : http.Response('', 404);
                }
                requests.add('$host${request.url.path}');
                expect(request.headers['authorization'], 'Bearer saved-jwt');
                if (host == _oldHost) return http.Response('', 530);
                if (request.url.path == '/api/auth/me') {
                  return rejectsSession
                      ? _unauthorized()
                      : http.Response('{}', 200);
                }
                if (request.url.path == '/api/auth/refresh') {
                  return _unauthorized();
                }
                return http.Response('{"success":true,"profile":{}}', 200);
              }));

      final onReplacement =
          requests.where((request) => request.startsWith(_newHost));
      expect(onReplacement, [
        '$_newHost/api/auth/me',
        if (rejectsSession)
          '$_newHost/api/auth/refresh'
        else
          ...List.filled(2, '$_newHost/api/auth/profile'),
      ]);
      expect(auth.remoteSyncPaused, rejectsSession);
      expect(auth.isAuthenticated, isTrue);
      expect((await SharedPreferences.getInstance()).getString('jwt_token'),
          'saved-jwt');
    });
  }
}
