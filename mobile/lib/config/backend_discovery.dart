import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

Future<bool> isKaripaBackend(
  http.Client client,
  String baseUrl,
  Duration timeout,
) async =>
    await karipaBackendHealth(client, baseUrl, timeout) != null;

Future<http.Response?> karipaBackendHealth(
  http.Client client,
  String baseUrl,
  Duration timeout,
) async {
  try {
    final response = await (() async {
      final request = http.Request('GET', Uri.parse('$baseUrl/health'))
        ..followRedirects = false;
      return http.Response.fromStream(await client.send(request));
    })()
        .timeout(timeout);
    if (response.statusCode != 200) return null;
    final body = jsonDecode(response.body);
    return body is Map &&
            body['status'] == 'ok' &&
            body['service'] == 'karipa-backend'
        ? response
        : null;
  } on IOException {
    return null;
  } on http.ClientException {
    return null;
  } on TimeoutException {
    return null;
  } on FormatException {
    return null;
  }
}

Future<String?> firstDiscoveredBackend(List<Future<String?>> sources) {
  if (sources.isEmpty) return Future.value();
  final result = Completer<String?>();
  var remaining = sources.length;
  for (final source in sources) {
    source.then((url) {
      remaining--;
      if (!result.isCompleted && (url != null || remaining == 0)) {
        result.complete(url);
      }
    }, onError: (Object error, StackTrace stackTrace) {
      if (!result.isCompleted) result.completeError(error, stackTrace);
    });
  }
  return result.future;
}

Future<String?> discoverWifiBackend(
  Completer<void> stop, {
  String? excludedBaseUrl,
}) async {
  if (kIsWeb) return null;
  final List<NetworkInterface> interfaces;
  try {
    interfaces = await NetworkInterface.list(type: InternetAddressType.IPv4);
  } on SocketException {
    return null;
  }

  final wifiName =
      RegExp(r'^(wlan|wlp|wlx|wi-fi|wifi|wireless|en0$)', caseSensitive: false);
  for (final interface in interfaces) {
    if (!wifiName.hasMatch(interface.name)) continue;
    for (final address in interface.addresses) {
      if (address.address.startsWith('169.254.')) continue;
      final baseUrl = await scanWifiSubnet(
        address.address,
        stop,
        excludedBaseUrl: excludedBaseUrl,
      );
      if (baseUrl != null || stop.isCompleted) return baseUrl;
    }
  }
  return null;
}

@visibleForTesting
Future<String?> scanWifiSubnet(
  String deviceAddress,
  Completer<void> stop, {
  String? excludedBaseUrl,
}) async {
  const waveSize = 32;
  const timeout = Duration(milliseconds: 700);
  final lastDot = deviceAddress.lastIndexOf('.');
  final prefix = deviceAddress.substring(0, lastDot + 1);
  final ownHost = int.parse(deviceAddress.substring(lastDot + 1));
  final hosts = [
    for (var host = 2; host <= 60; host++) host,
    for (var host = 100; host <= 160; host++) host,
    1,
    for (var host = 61; host <= 99; host++) host,
    for (var host = 161; host <= 254; host++) host,
  ];
  final candidates = [
    for (final host in hosts)
      if (host != ownHost) 'http://$prefix$host:3000/api',
  ]..remove(excludedBaseUrl);

  for (var start = 0;
      start < candidates.length && !stop.isCompleted;
      start += waveSize) {
    final client = http.Client();
    try {
      final match = firstDiscoveredBackend([
        for (final baseUrl in candidates.sublist(
            start, min(start + waveSize, candidates.length)))
          isKaripaBackend(client, baseUrl, timeout)
              .then((healthy) => healthy ? baseUrl : null),
      ]);
      final baseUrl = await Future.any<String?>([
        match,
        stop.future.then((_) => null),
      ]);
      if (baseUrl != null) return baseUrl;
    } finally {
      client.close();
    }
  }
  return null;
}
