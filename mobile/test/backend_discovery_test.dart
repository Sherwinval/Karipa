import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:karipa/config/backend_discovery.dart';

void main() {
  test('ignores unrelated services and stops after the first healthy host',
      () async {
    final hosts = <String>[];
    final waitingProbe = Completer<http.Response>();
    final result = await http.runWithClient(
      () => scanWifiSubnet('192.168.1.3', Completer<void>()),
      () => MockClient((request) async {
        expect(request.url.path, '/api/health');
        expect(request.url.port, 3000);
        hosts.add(request.url.host);
        if (request.url.host == '192.168.1.2') return waitingProbe.future;
        if (request.url.host == '192.168.1.25') {
          return http.Response(
              '{"status":"ok","service":"karipa-backend"}', 200);
        }
        return http.Response('{"status":"ok","service":"other"}', 200);
      }),
    );

    expect(result, 'http://192.168.1.25:3000/api');
    expect(waitingProbe.isCompleted, isFalse);
    expect(hosts, hasLength(32));
    expect(hosts, isNot(contains('192.168.1.3')));
    expect(hosts.last, '192.168.1.34');
    waitingProbe.complete(http.Response('', 404));
  });

  test('times out a wave and prioritizes both DHCP ranges', () async {
    final hosts = <String>[];
    final stalledProbe = Completer<http.Response>();
    final result = await http.runWithClient(
      () => scanWifiSubnet('192.168.1.42', Completer<void>()),
      () => MockClient((request) async {
        hosts.add(request.url.host);
        if (request.url.host == '192.168.1.2') return stalledProbe.future;
        if (request.url.host == '192.168.1.100') {
          return http.Response(
              '{"status":"ok","service":"karipa-backend"}', 200);
        }
        return http.Response('', 404);
      }),
    );

    expect(result, 'http://192.168.1.100:3000/api');
    expect(hosts, hasLength(64));
    expect(hosts, isNot(contains('192.168.1.1')));
    expect(hosts, isNot(contains('192.168.1.61')));
    stalledProbe.complete(http.Response('', 404));
  });
}
