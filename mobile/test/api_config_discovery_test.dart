import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:karipa/config/api_config.dart';
import 'package:shared_preferences/shared_preferences.dart';

const discoveryEndpoint = String.fromEnvironment('API_DISCOVERY_URL',
    defaultValue: ApiConfig.defaultDiscoveryUrl);
String get cachedBaseUrlKey =>
    'discoveredApiBaseUrl:${Uri.encodeComponent(discoveryEndpoint)}';
const karipaHealth = '{"status":"ok","service":"karipa-backend"}';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    ApiConfig.resetForTesting();
  });

  test('discovers and caches the current tunnel before API requests',
      skip: discoveryEndpoint.isEmpty
          ? 'Run with --dart-define=API_DISCOVERY_URL to test discovery'
          : false, () async {
    final apiHosts = <String>[];
    var discoveryRequests = 0;

    await http.runWithClient(
      () async {
        final response = await ApiConfig.send(
          '/auth/login',
          (uri) async {
            apiHosts.add(uri.host);
            return http.Response('{"success":true}', 200);
          },
        );
        expect(response.statusCode, 200);
        final cachedResponse = await ApiConfig.send(
          '/auth/profile',
          (uri) async {
            apiHosts.add(uri.host);
            return http.Response('{"success":true}', 200);
          },
        );
        expect(cachedResponse.statusCode, 200);
      },
      () => MockClient((request) async {
        if (request.url.path == '/api/health') {
          return request.url.host == 'first-tunnel.trycloudflare.com'
              ? http.Response(karipaHealth, 200)
              : http.Response('{"success":true}', 200);
        }
        discoveryRequests++;
        expect(request.url.toString(), discoveryEndpoint);
        return http.Response(
          jsonEncode({
            'success': true,
            'url': 'https://first-tunnel.trycloudflare.com',
          }),
          200,
        );
      }),
    );

    expect(discoveryRequests, 1);
    expect(apiHosts, [
      'first-tunnel.trycloudflare.com',
      'first-tunnel.trycloudflare.com',
    ]);
    final preferences = await SharedPreferences.getInstance();
    expect(
      preferences.getString(cachedBaseUrlKey),
      'https://first-tunnel.trycloudflare.com/api',
    );
  });

  test('refreshes a stale cached tunnel and retries the same API request',
      skip: discoveryEndpoint.isEmpty
          ? 'Run with --dart-define=API_DISCOVERY_URL to test discovery'
          : false, () async {
    SharedPreferences.setMockInitialValues({
      cachedBaseUrlKey: 'https://old-tunnel.trycloudflare.com/api',
    });
    ApiConfig.resetForTesting();
    final apiHosts = <String>[];
    var discoveryRequests = 0;

    await http.runWithClient(
      () async {
        final response = await ApiConfig.send(
          '/activities',
          (uri) async {
            apiHosts.add(uri.host);
            return uri.host == 'old-tunnel.trycloudflare.com'
                ? http.Response('Tunnel unavailable', 530)
                : http.Response('{"success":true}', 200);
          },
        );
        expect(response.statusCode, 200);
      },
      () => MockClient((request) async {
        if (request.url.path == '/api/health') {
          return request.url.host.endsWith('.trycloudflare.com')
              ? http.Response(karipaHealth, 200)
              : http.Response('', 404);
        }
        discoveryRequests++;
        expect(request.url.toString(), discoveryEndpoint);
        return http.Response(
          jsonEncode({
            'success': true,
            'url': 'https://new-tunnel.trycloudflare.com',
          }),
          200,
        );
      }),
    );

    expect(discoveryRequests, 1);
    expect(apiHosts, [
      'old-tunnel.trycloudflare.com',
      'new-tunnel.trycloudflare.com',
    ]);
    final preferences = await SharedPreferences.getInstance();
    expect(
      preferences.getString(cachedBaseUrlKey),
      'https://new-tunnel.trycloudflare.com/api',
    );
  });

  test('re-discovers after a cached tunnel connection fails',
      skip: discoveryEndpoint.isEmpty
          ? 'Run with --dart-define=API_DISCOVERY_URL to test discovery'
          : false, () async {
    SharedPreferences.setMockInitialValues({
      cachedBaseUrlKey: 'https://old-tunnel.trycloudflare.com/api',
    });
    ApiConfig.resetForTesting();
    final apiHosts = <String>[];

    await http.runWithClient(
      () async {
        final response = await ApiConfig.send(
          '/auth/register',
          (uri) async {
            apiHosts.add(uri.host);
            if (uri.host == 'old-tunnel.trycloudflare.com') {
              throw http.ClientException('Tunnel is gone', uri);
            }
            return http.Response('{"success":true}', 200);
          },
        );
        expect(response.statusCode, 200);
      },
      () => MockClient((request) async {
        if (request.url.path == '/api/health') {
          return request.url.host.endsWith('.trycloudflare.com')
              ? http.Response(karipaHealth, 200)
              : http.Response('', 404);
        }
        return http.Response(
            jsonEncode({
              'success': true,
              'url': 'https://restarted-tunnel.trycloudflare.com',
            }),
            200);
      }),
    );

    expect(apiHosts, [
      'old-tunnel.trycloudflare.com',
      'restarted-tunnel.trycloudflare.com',
    ]);
  });

  test('reports discovery service outages without sending to a fallback host',
      skip: discoveryEndpoint.isEmpty
          ? 'Run with --dart-define=API_DISCOVERY_URL to test discovery'
          : false, () async {
    final apiRequests = <Uri>[];

    await http.runWithClient(
      () async {
        await expectLater(
          ApiConfig.send(
            '/auth/login',
            (uri) async {
              apiRequests.add(uri);
              return http.Response('unexpected', 200);
            },
          ),
          throwsA(isA<ApiDiscoveryException>()),
        );
      },
      () => MockClient((request) async => http.Response(
            '{"success":false,"message":"No active tunnel"}',
            503,
          )),
    );

    expect(apiRequests, isEmpty);
  });
  test(
      'rejects an unreachable persisted tunnel before sending application data',
      skip: discoveryEndpoint.isEmpty ? 'Requires discovery define' : false,
      () async {
    SharedPreferences.setMockInitialValues({
      cachedBaseUrlKey: 'https://dead.trycloudflare.com/api',
    });
    final hosts = <String>[];
    await http.runWithClient(() async {
      await ApiConfig.send('/routes/generate', (uri) async {
        hosts.add(uri.host);
        return http.Response('{}', 200);
      });
    },
        () => MockClient((request) async {
              if (request.url.path == '/api/health') {
                if (request.url.host == 'fresh.trycloudflare.com') {
                  return http.Response(karipaHealth, 200);
                }
                throw http.ClientException('DNS ENOTFOUND');
              }
              expect(
                  (await SharedPreferences.getInstance())
                      .getString(cachedBaseUrlKey),
                  isNull);
              return http.Response(
                  jsonEncode({
                    'success': true,
                    'url': 'https://fresh.trycloudflare.com',
                  }),
                  200);
            }));
    expect(hosts, ['fresh.trycloudflare.com']);
  });
  test('uses a healthy local backend when discovery is unavailable',
      skip: discoveryEndpoint.isEmpty ? 'Requires discovery define' : false,
      () async {
    Uri? destination;
    await http.runWithClient(() async {
      await ApiConfig.send('/routes/generate', (uri) async {
        destination = uri;
        return http.Response('{}', 200);
      });
    },
        () => MockClient((request) async {
              if (request.url.path == '/api/health') {
                return request.url.host == Uri.parse(ApiConfig.baseUrl).host
                    ? http.Response(karipaHealth, 200)
                    : http.Response('', 404);
              }
              return http.Response('Discovery unavailable', 503);
            }));
    expect(destination.toString(), '${ApiConfig.baseUrl}/routes/generate');
  });

  test('uses a healthy local backend while the Worker is still pending',
      skip: discoveryEndpoint.isEmpty ? 'Requires discovery define' : false,
      () async {
    final worker = Completer<http.Response>();
    var workerRequests = 0;
    try {
      await http.runWithClient(
        () => ApiConfig.send('/auth/profile', (uri) async {
          expect(uri.toString(), '${ApiConfig.baseUrl}/auth/profile');
          expect(worker.isCompleted, isFalse);
          return http.Response('{}', 200);
        }),
        () => MockClient((request) async {
          if (request.url.toString() == discoveryEndpoint) {
            workerRequests++;
            return worker.future;
          }
          return request.url.host == Uri.parse(ApiConfig.baseUrl).host
              ? http.Response(karipaHealth, 200)
              : http.Response('{}', 404);
        }),
      );
      expect(workerRequests, 1);
    } finally {
      worker.complete(http.Response('{}', 503));
    }
  });
}
