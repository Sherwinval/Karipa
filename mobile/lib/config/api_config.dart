import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'backend_discovery.dart';

abstract interface class ApiSession {
  String? get token;
  Future<void> validateBackend(Uri uri);
  Future<void> expireSession(String rejectedToken);
}

class SessionExpiredException implements Exception {
  const SessionExpiredException();

  static const message =
      'Your session expired or belongs to another server. Please sign in again.';

  @override
  String toString() => message;
}

class ApiConfig {
  static ApiSession? session;
  static const _configuredBaseUrl = String.fromEnvironment('API_BASE_URL');
  static const defaultDiscoveryUrl =
      'https://karipa-tunnel-discovery.valugaaaaa.workers.dev/api/tunnel';
  static const _discoveryUrl = String.fromEnvironment('API_DISCOVERY_URL',
      defaultValue: defaultDiscoveryUrl);
  static String get _cachedBaseUrlKey =>
      'discoveredApiBaseUrl:${Uri.encodeComponent(_discoveryUrl.trim())}';
  static const _discoveryTimeout = Duration(seconds: 6);
  static const _healthTimeout = Duration(milliseconds: 1500);
  static String? _cachedBaseUrl;
  static String? _activeBaseUrl;
  static Future<String>? _resolutionInFlight;

  static String get baseUrl {
    final configuredBaseUrl = _configuredBaseUrl.trim();
    if (configuredBaseUrl.isNotEmpty) {
      return normalizeBaseUrl(configuredBaseUrl);
    }

    if (kIsWeb) return normalizeBaseUrl('http://localhost:3000');
    if (Platform.isAndroid) return normalizeBaseUrl('http://10.0.2.2:3000');
    return normalizeBaseUrl('http://localhost:3000');
  }

  static bool get _hasDiscovery =>
      _configuredBaseUrl.trim().isEmpty &&
      (!kIsWeb || _discoveryUrl.trim().isNotEmpty);

  static Future<void> initialize() async {
    if (!_hasDiscovery) return;
    try {
      await _resolveBaseUrl();
    } on ApiDiscoveryException catch (error) {
      debugPrint(error.message);
    }
  }

  static Future<http.Response> send(
    String path,
    Future<http.Response> Function(Uri uri) request, {
    Duration timeout = const Duration(seconds: 30),
    String? token,
  }) {
    final deadline = DateTime.now().add(timeout);
    return _sendWithinBudget(path, request, deadline, token).timeout(timeout);
  }

  static Duration _remaining(DateTime deadline) {
    final remaining = deadline.difference(DateTime.now());
    if (remaining <= Duration.zero) {
      throw TimeoutException('API request timed out');
    }
    return remaining;
  }

  static Future<http.Response> _sendWithinBudget(
    String path,
    Future<http.Response> Function(Uri uri) request,
    DateTime deadline,
    String? token,
  ) async {
    final baseUrl = await _resolveBaseUrl();
    late final http.Response response;
    try {
      response =
          await _sendOnce(baseUrl, path, request, _remaining(deadline), token);
    } on IOException catch (error, stackTrace) {
      return _retryAfterConnectionFailure(
        baseUrl,
        path,
        request,
        deadline,
        token,
        error,
        stackTrace,
      );
    } on http.ClientException catch (error, stackTrace) {
      return _retryAfterConnectionFailure(
        baseUrl,
        path,
        request,
        deadline,
        token,
        error,
        stackTrace,
      );
    } on TimeoutException catch (error, stackTrace) {
      return _retryAfterConnectionFailure(
        baseUrl,
        path,
        request,
        deadline,
        token,
        error,
        stackTrace,
      );
    }
    if (!_hasDiscovery || response.statusCode < 502) return response;

    final String refreshedBaseUrl;
    try {
      refreshedBaseUrl = await _resolveBaseUrl(failedBaseUrl: baseUrl);
    } on ApiDiscoveryException {
      return response;
    }
    return _sendOnce(
        refreshedBaseUrl, path, request, _remaining(deadline), token);
  }

  static Future<http.Response> _retryAfterConnectionFailure(
    String baseUrl,
    String path,
    Future<http.Response> Function(Uri uri) request,
    DateTime deadline,
    String? token,
    Object error,
    StackTrace stackTrace,
  ) async {
    if (!_hasDiscovery) Error.throwWithStackTrace(error, stackTrace);
    final refreshedBaseUrl = await _resolveBaseUrl(failedBaseUrl: baseUrl);
    return _sendOnce(
        refreshedBaseUrl, path, request, _remaining(deadline), token);
  }

  static Future<String> _resolveBaseUrl({String? failedBaseUrl}) async {
    if (!_hasDiscovery) return baseUrl;
    if (failedBaseUrl != null && _cachedBaseUrl == failedBaseUrl) {
      _cachedBaseUrl = null;
    }
    final cached = _cachedBaseUrl;
    if (cached != null) return cached;

    return _resolutionInFlight ??=
        _loadOrDiscover(failedBaseUrl).whenComplete(() {
      _resolutionInFlight = null;
    });
  }

  static Future<String> _loadOrDiscover(String? failedBaseUrl) async {
    final preferences = await SharedPreferences.getInstance();
    final client = http.Client();
    final stop = Completer<void>();
    try {
      final saved = preferences.getString(_cachedBaseUrlKey);
      if (saved != null) {
        final candidate = _savedBaseUrl(saved);
        _activeBaseUrl ??= candidate;
        if (candidate != null &&
            candidate != failedBaseUrl &&
            await isKaripaBackend(client, candidate, _healthTimeout)) {
          return await _activateBackend(candidate);
        }
        await preferences.remove(_cachedBaseUrlKey);
      }
      final localBaseUrl = baseUrl;
      final discovered = await firstDiscoveredBackend([
        if (_discoveryUrl.trim().isNotEmpty)
          _discoverFromWorker(client, failedBaseUrl),
        if (!kIsWeb) discoverWifiBackend(stop, excludedBaseUrl: failedBaseUrl),
        if (localBaseUrl != failedBaseUrl)
          isKaripaBackend(client, localBaseUrl, _healthTimeout)
              .then((healthy) => healthy ? localBaseUrl : null),
      ]);
      stop.complete();
      if (discovered == null) {
        throw const ApiDiscoveryException(
          'Could not find a running Karipa backend on Wi-Fi or through the tunnel. Check that the backend is running and try again.',
        );
      }
      await preferences.setString(_cachedBaseUrlKey, discovered);
      return await _activateBackend(discovered);
    } finally {
      if (!stop.isCompleted) stop.complete();
      client.close();
    }
  }

  static Future<String> _activateBackend(String url) async {
    final previous = _activeBaseUrl;
    _activeBaseUrl = url;
    if (previous != null && previous != url) {
      await session?.validateBackend(Uri.parse('$url/auth/me'));
    }
    return _cachedBaseUrl = url;
  }

  static String? _savedBaseUrl(String saved) {
    try {
      final normalized = normalizeBaseUrl(saved);
      final uri = Uri.parse(normalized);
      if (_isQuickTunnel(uri) || normalized == baseUrl) return normalized;
      if (!kIsWeb &&
          uri.scheme == 'http' &&
          uri.port == 3000 &&
          uri.path == '/api' &&
          uri.userInfo.isEmpty &&
          InternetAddress.tryParse(uri.host)?.type ==
              InternetAddressType.IPv4) {
        return normalized;
      }
    } on FormatException {
      return null;
    } on ArgumentError {
      return null;
    }
    return null;
  }

  static bool _isQuickTunnel(Uri uri) =>
      uri.scheme == 'https' &&
      uri.host.endsWith('.trycloudflare.com') &&
      uri.port == 443 &&
      uri.userInfo.isEmpty &&
      uri.path == '/api';

  static Future<String?> _discoverFromWorker(
    http.Client client,
    String? failedBaseUrl,
  ) async {
    final endpoint = Uri.tryParse(_discoveryUrl.trim());
    if (endpoint == null ||
        endpoint.scheme != 'https' ||
        endpoint.host.isEmpty ||
        endpoint.hasQuery ||
        endpoint.hasFragment) {
      return null;
    }

    try {
      final response = await client.get(
        endpoint,
        headers: const {
          'Accept': 'application/json',
          'Cache-Control': 'no-cache'
        },
      ).timeout(_discoveryTimeout);
      if (response.statusCode != 200) return null;

      final payload = jsonDecode(response.body);
      if (payload is! Map ||
          payload['success'] != true ||
          payload['url'] is! String) {
        return null;
      }
      final candidate = normalizeBaseUrl(payload['url'] as String);
      if (candidate == failedBaseUrl || !_isQuickTunnel(Uri.parse(candidate))) {
        return null;
      }
      return await isKaripaBackend(client, candidate, _healthTimeout)
          ? candidate
          : null;
    } on IOException {
      return null;
    } on http.ClientException {
      return null;
    } on TimeoutException {
      return null;
    } on FormatException {
      return null;
    } on ArgumentError {
      return null;
    }
  }

  static Future<http.Response> _sendOnce(
    String baseUrl,
    String path,
    Future<http.Response> Function(Uri uri) request,
    Duration timeout,
    String? token,
  ) async {
    final auth = session;
    if (token != null && auth != null && auth.token != token) {
      throw const SessionExpiredException();
    }
    final uri = Uri.parse('$baseUrl$path');
    final response = await request(uri).timeout(timeout);
    if (token != null) {
      if (isUnauthorized(response)) {
        if (_activeBaseUrl == null || _activeBaseUrl == baseUrl) {
          await auth?.expireSession(token);
        }
        throw const SessionExpiredException();
      }
      if (auth != null && auth.token != token) {
        throw const SessionExpiredException();
      }
    }
    return response;
  }

  static bool isUnauthorized(http.Response response) {
    if (response.statusCode == 401) return true;
    if (response.statusCode < 400) return false;
    try {
      final body = jsonDecode(response.body);
      return body is Map && body['message'] == 'Invalid or expired token';
    } on FormatException {
      return false;
    }
  }

  @visibleForTesting
  static void resetForTesting() {
    _cachedBaseUrl = null;
    _activeBaseUrl = null;
    _resolutionInFlight = null;
  }

  static String normalizeBaseUrl(String value) {
    final uri = Uri.parse(value.trim());
    if (!uri.hasAuthority ||
        uri.host.isEmpty ||
        (uri.scheme != 'http' && uri.scheme != 'https') ||
        uri.hasQuery ||
        uri.hasFragment) {
      throw ArgumentError.value(
        value,
        'API_BASE_URL',
        'Expected an HTTP(S) origin with an optional /api path.',
      );
    }

    final path = uri.path.replaceFirst(RegExp(r'/+$'), '');
    final pathWithoutApiSuffix =
        path.replaceFirst(RegExp(r'(?:/api)+$', caseSensitive: false), '');
    return uri.replace(path: '$pathWithoutApiSuffix/api').toString();
  }
}

class ApiDiscoveryException implements Exception {
  final String message;

  const ApiDiscoveryException(this.message);

  @override
  String toString() => message;
}
