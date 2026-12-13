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
const _savedSession = {'token': 'saved-jwt', 'userId': '7', 'name': 'Runner'};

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

  test(
      'the first unauthorized profile sync clears the session and ends polling',
      () async {
    final auth = AuthService();
    addTearDown(auth.dispose);
    await auth.initialized;
    var notices = 0;
    auth.addListener(() => notices++);
    var requests = 0;

    await http.runWithClient(() async {
      expect(await auth.syncProfileUpdates(), isNull);
      final prefs = await SharedPreferences.getInstance();
      for (final key in _savedSession.keys) {
        expect(prefs.containsKey(key), isFalse);
      }
      expect(auth.sessionExpired, isTrue);
      expect(auth.isAuthenticated, isFalse);
      expect(auth.token, isNull);
      expect(await auth.syncProfileUpdates(), isNull);
      expect(await auth.syncProfileUpdates(), isNull);
      await expectLater(
          ApiService.updateProfileName('New name'), throwsException);
    },
        () => MockClient((request) async {
              if (request.url.path == '/api/health') return _health();
              if (request.url.toString() == _worker) {
                return http.Response('{}', 503);
              }
              expect(request.url.path, '/api/auth/profile');
              expect(request.headers['authorization'], 'Bearer saved-jwt');
              requests++;
              return _unauthorized();
            }));

    expect(requests, 1);
    expect(notices, 1);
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
            expectLater(first, throwsA(isA<SessionExpiredException>())),
            expectLater(second, throwsA(isA<SessionExpiredException>())),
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
                return http.Response('{"success":true,"profile":{}}', 200);
              }));

      final onReplacement =
          requests.where((request) => request.startsWith(_newHost));
      expect(onReplacement, [
        '$_newHost/api/auth/me',
        if (!rejectsSession) ...List.filled(2, '$_newHost/api/auth/profile'),
      ]);
      expect(auth.sessionExpired, rejectsSession);
      expect((await SharedPreferences.getInstance()).getString('token'),
          rejectsSession ? isNull : 'saved-jwt');
    });
  }
}
