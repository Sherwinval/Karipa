import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'backend_discovery.dart';

abstract interface class ApiSession {
  String? get token;
  int get sessionGeneration;
  String? get rejectedBackend;
  Future<void> validateBackend(String baseUrl);
  Future<String?> renewSession(String baseUrl, String rejectedToken);
  void pauseRemoteSync(String baseUrl, String? instance);
  void resumeRemoteSync();
}

class SessionExpiredException implements Exception {
  const SessionExpiredException();

  static const message =
      'This backend could not verify your session. You are still signed in on this device.';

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
  }) {
    final deadline = DateTime.now().add(timeout);
    return _sendWithinBudget(path, request, deadline).timeout(timeout);
  }

  static Future<http.Response> sendAuthenticated(
    String path,
    Future<http.Response> Function(Uri uri, String token) request, {
    Duration timeout = const Duration(seconds: 30),
    required String token,
  }) {
    final sendRequest = _authenticated(path, request, token);
    return send(path, sendRequest, timeout: timeout);
  }

  static Future<http.Response> Function(Uri) _authenticated(
    String path,
    Future<http.Response> Function(Uri, String) request,
    String token, {
    bool validation = false,
  }) {
    final auth = session;
    final generation = auth?.sessionGeneration;
    final matched = auth == null || auth.token == token;
    final targetAtStart = _activeBaseUrl;
    bool current() =>
        matched &&
        identical(auth, session) &&
        auth?.sessionGeneration == generation;

    return (uri) async {
      if (!current()) throw const SessionExpiredException();
      final url = uri.toString();
      final base = url.substring(0, url.length - path.length);
      // Backend activation already renewed and checked the replacement.
      if (!validation &&
          targetAtStart != base &&
          auth?.rejectedBackend == base) {
        throw const SessionExpiredException();
      }
      final sentToken = auth?.token ?? token;
      var response = await request(uri, sentToken);
      if (!current()) throw const SessionExpiredException();
      if (isUnauthorized(response) && auth != null) {
        final renewed = await auth.renewSession(base, sentToken);
        if (!current()) throw const SessionExpiredException();
        if (renewed != null) response = await request(uri, renewed);
      }
      if (!current()) throw const SessionExpiredException();
      if (isUnauthorized(response)) {
        if (_activeBaseUrl == null || _activeBaseUrl == base) {
          auth?.pauseRemoteSync(base, response.headers['x-karipa-instance']);
        }
        throw const SessionExpiredException();
      }
      if (response.statusCode < 400 &&
          (_activeBaseUrl == null || _activeBaseUrl == base)) {
        auth?.resumeRemoteSync();
      }
      return response;
    };
  }

  static Future<http.Response> validateSession(String base, String token) =>
      _authenticated(
        '/auth/me',
        (uri, token) =>
            http.get(uri, headers: {'Authorization': 'Bearer $token'}),
        token,
        validation: true,
      )(Uri.parse('$base/auth/me'))
          .timeout(const Duration(seconds: 6));

  static Future<void> checkForCompatibleBackend(
      String base, String? instance) async {
    final auth = session;
    final active = _activeBaseUrl;
    if (active != null && active != base) {
      await auth?.validateBackend(active);
      return;
    }
    final client = http.Client();
    try {
      final health = await karipaBackendHealth(client, base, _healthTimeout);
      if (!identical(auth, session) || auth?.rejectedBackend != base) return;
      if (health != null && health.headers['x-karipa-instance'] != instance) {
        await auth?.validateBackend(base);
        return;
      }
      if (!_hasDiscovery) return;
      if (health != null) {
        final discovered = await _discoverFromWorker(client, base);
        if (discovered != null &&
            _cachedBaseUrl == base &&
            _resolutionInFlight == null) {
          _cachedBaseUrl = null;
          await (_resolutionInFlight =
              _rememberBackend(discovered).whenComplete(() {
            _resolutionInFlight = null;
          }));
        }
      } else {
        await _resolveBaseUrl(failedBaseUrl: base);
      }
    } on ApiDiscoveryException {
      // Keep the local session while discovery is unavailable.
    } finally {
      client.close();
    }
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
  ) async {
    final baseUrl = await _resolveBaseUrl();
    late final http.Response response;
    try {
      response = await _sendOnce(baseUrl, path, request, _remaining(deadline));
    } on IOException catch (error, stackTrace) {
      return _retryAfterConnectionFailure(
        baseUrl,
        path,
        request,
        deadline,
        error,
        stackTrace,
      );
    } on http.ClientException catch (error, stackTrace) {
      return _retryAfterConnectionFailure(
        baseUrl,
        path,
        request,
        deadline,
        error,
        stackTrace,
      );
    } on TimeoutException catch (error, stackTrace) {
      return _retryAfterConnectionFailure(
        baseUrl,
        path,
        request,
        deadline,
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
    return _sendOnce(refreshedBaseUrl, path, request, _remaining(deadline));
  }

  static Future<http.Response> _retryAfterConnectionFailure(
    String baseUrl,
    String path,
    Future<http.Response> Function(Uri uri) request,
    DateTime deadline,
    Object error,
    StackTrace stackTrace,
  ) async {
    if (!_hasDiscovery) Error.throwWithStackTrace(error, stackTrace);
    final refreshedBaseUrl = await _resolveBaseUrl(failedBaseUrl: baseUrl);
    return _sendOnce(refreshedBaseUrl, path, request, _remaining(deadline));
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
      return await _rememberBackend(discovered);
    } finally {
      if (!stop.isCompleted) stop.complete();
      client.close();
    }
  }

  static Future<String> _rememberBackend(String url) async {
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString(_cachedBaseUrlKey, url);
    return _activateBackend(url);
  }

  static Future<String> _activateBackend(String url) async {
    final previous = _activeBaseUrl;
    _activeBaseUrl = url;
    if (previous != null && previous != url) {
      await session?.validateBackend(url);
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
  ) =>
      request(Uri.parse('$baseUrl$path')).timeout(timeout);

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
