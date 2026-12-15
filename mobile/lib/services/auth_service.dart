import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'active_recording_draft_store.dart';
import 'api_service.dart';
import 'api_transport.dart';
import '../config/api_config.dart';
import 'device_session.dart';

class AuthService extends ChangeNotifier implements ApiSession {
  static const profileSyncInterval = Duration(seconds: 15);

  DeviceSession _device = DeviceSession();
  late SharedPreferences _prefs;
  bool _remoteSyncPaused = false;
  String? _rejectedBackend;
  String? _rejectedInstance;
  bool _isSyncingProfile = false;
  bool _disposed = false;
  DateTime? _lastProfileSyncAttempt;
  final _renewals = <(String, String), Future<String?>>{};
  late final Future<void> initialized;

  bool get isAuthenticated => token?.isNotEmpty == true;
  bool get isGuest => _device.isGuest;
  bool get remoteSyncPaused => _remoteSyncPaused;
  @override
  String? get rejectedBackend => _rejectedBackend;
  @override
  String? get token => _device.token;
  String? get userId => _device.userId;
  String get recordingOwner => isAuthenticated
      ? 'account-${ApiTransport.accountId(token!) ?? userId ?? email}'
      : 'guest';
  String? get name => _device.name;
  String? get email => _device.email;
  bool get isVerified => _device.isVerified;
  Map<String, dynamic> get cachedProfile => Map.unmodifiable(_device.profile);
  int _sessionGeneration = 0;
  @override
  int get sessionGeneration => _sessionGeneration;

  AuthService() {
    initialized = _loadAuthStatus();
    ApiConfig.session = this;
  }

  Future<void> _loadAuthStatus() async {
    _prefs = await SharedPreferences.getInstance();
    _device = DeviceSession.restore(_prefs);
    if (!_disposed) notifyListeners();
  }

  Future<void> _startSession(Map<dynamic, dynamic> data, String email) async {
    final newToken = data['token'];
    if (newToken is! String || newToken.isEmpty) throw const FormatException();
    await initialized;
    _replaceDeviceSession(DeviceSession()
      ..token = newToken
      ..userId = data['userId'] as String?
      ..email = data['email'] as String? ?? email
      ..name = data['name'] as String?
      ..isVerified = data['isVerified'] as bool? ?? true
      ..updateProfile(data['profile'] is Map ? data['profile'] as Map : {}));
    await _device.save(_prefs);
    if (!_disposed) notifyListeners();
  }

  void _replaceDeviceSession(DeviceSession next) {
    _sessionGeneration++;
    _device = next;
    _renewals.clear();
    resumeRemoteSync();
    _lastProfileSyncAttempt = null;
    ApiService.clearProfileCache();
  }

  Future<void> cacheProfile(Map<String, dynamic> profile) async {
    if (_disposed || !isAuthenticated) return;
    final previousName = name;
    _device.updateProfile(profile);
    await _device.save(_prefs);
    if (!_disposed && previousName != name) notifyListeners();
  }

  @override
  void pauseRemoteSync(String baseUrl, String? instance) {
    final wasPaused = _remoteSyncPaused;
    _rejectedBackend = baseUrl;
    _rejectedInstance = instance;
    _remoteSyncPaused = true;
    if (!wasPaused) {
      debugPrint(
          'Remote profile sync paused because the backend rejected the session.');
    }
  }

  @override
  void resumeRemoteSync() {
    if (!_remoteSyncPaused) return;
    _remoteSyncPaused = false;
    _rejectedBackend = null;
    _rejectedInstance = null;
    _lastProfileSyncAttempt = null;
  }

  @override
  Future<String?> renewSession(String baseUrl, String rejectedToken) {
    if (token != rejectedToken) return Future.value(token);
    final key = (baseUrl, rejectedToken);
    final generation = sessionGeneration;
    return _renewals[key] ??=
        _renewSession(baseUrl, rejectedToken, generation).whenComplete(() {
      if (sessionGeneration == generation) _renewals.remove(key);
    });
  }

  Future<String?> _renewSession(
      String baseUrl, String rejectedToken, int generation) async {
    final response = await http
        .post(Uri.parse('$baseUrl/auth/refresh'),
            headers: ApiTransport.headers(rejectedToken))
        .timeout(const Duration(seconds: 3));
    if (_disposed || generation != sessionGeneration) return null;
    if (token != rejectedToken) return token;
    if (response.statusCode != 200) return null;

    final dynamic data;
    try {
      data = jsonDecode(response.body);
    } on FormatException {
      return null;
    }
    if (data is! Map || data['success'] != true) return null;
    final renewed = data['token'];
    if (renewed is! String || renewed.isEmpty) return null;
    _device.token = renewed;
    final userId = data['userId'];
    final email = data['email'];
    if (userId is String) _device.userId = userId;
    if (email is String) _device.email = email;
    await _device.save(_prefs);
    return renewed;
  }

  @override
  Future<void> validateBackend(String baseUrl) async {
    await initialized;
    ApiService.clearProfileCache();
    final currentToken = token;
    if (_disposed || currentToken == null || currentToken.isEmpty) return;
    try {
      await ApiConfig.validateSession(baseUrl, currentToken);
    } on Exception {
      // Keep local features available while backend validation is unavailable.
    }
  }

  Future<Map<String, dynamic>?> syncProfileUpdates() async {
    if (_disposed ||
        !isAuthenticated ||
        _isSyncingProfile ||
        ActiveRecordingDraftStore.isRecording.value) {
      return null;
    }
    final now = DateTime.now();
    final lastAttempt = _lastProfileSyncAttempt;
    if (lastAttempt != null &&
        now.difference(lastAttempt) < profileSyncInterval) {
      return null;
    }
    _isSyncingProfile = true;
    _lastProfileSyncAttempt = now;
    final generation = sessionGeneration;
    try {
      final rejectedBackend = _rejectedBackend;
      if (_remoteSyncPaused && rejectedBackend != null) {
        await ApiConfig.checkForCompatibleBackend(
            rejectedBackend, _rejectedInstance);
        if (_remoteSyncPaused) return null;
      }
      if (_disposed || sessionGeneration != generation) return null;
      return await ApiService.refreshProfileIfChanged();
    } on SessionExpiredException {
      return null;
    } finally {
      _isSyncingProfile = false;
    }
  }

  Future<Map<String, dynamic>> login(String email, String password) async {
    try {
      final response = await ApiConfig.send(
        '/auth/login',
        (uri) => http.post(
          uri,
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({'email': email, 'password': password}),
        ),
        timeout: const Duration(seconds: 15),
      );

      final dynamic data;
      try {
        data = jsonDecode(response.body);
      } on FormatException {
        return {
          'success': false,
          'message':
              'The login service returned an unexpected response (HTTP ${response.statusCode}). Check that the API URL and backend are available.',
        };
      }

      if (data is! Map) {
        return {
          'success': false,
          'message': 'The login service returned an invalid response.',
        };
      }

      if (response.statusCode == 200 && data['success'] == true) {
        await _startSession(data, email);
        return {'success': true};
      }
      return {
        'success': false,
        'message': data['message'],
        'needsVerification': data['needsVerification']
      };
    } on ApiDiscoveryException catch (error) {
      return {'success': false, 'message': error.message};
    } on TimeoutException {
      return {
        'success': false,
        'message':
            'Login timed out. Check your Wi-Fi or tunnel connection and confirm the Karipa backend is running.',
      };
    } catch (e) {
      return {'success': false, 'message': 'Network error occurred'};
    }
  }

  /// Recovery never changes the current session or persists reset credentials.
  Future<Map<String, dynamic>> recoverPassword(
      String operation, Map<String, String> payload) async {
    if (!const {'request', 'resend', 'verify', 'reset'}.contains(operation)) {
      throw ArgumentError.value(operation, 'operation');
    }
    try {
      final response = await ApiConfig.send(
        '/auth/password/$operation',
        (uri) => http.post(uri,
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode(payload)),
      );
      final data = jsonDecode(response.body);
      if (data is! Map<String, dynamic>) throw const FormatException();
      if (response.statusCode == 200 && data['success'] == true) {
        final valid = switch (operation) {
          'request' || 'resend' => data['challengeId'] is String &&
              data['expiresIn'] is num &&
              data['resendAfter'] is num,
          'verify' =>
            data['authorization'] is String && data['expiresIn'] is num,
          _ => true,
        };
        if (!valid) throw const FormatException();
      }
      return {
        ...data,
        if (data['message'] is! String)
          'message':
              'Password recovery is temporarily unavailable. Please try again later.',
        'success': response.statusCode == 200 && data['success'] == true,
      };
    } on ApiDiscoveryException catch (error) {
      return {'success': false, 'message': error.message};
    } on TimeoutException {
      return {
        'success': false,
        'message':
            'The request timed out. Check your connection and try again. If you requested a code, check your inbox before resending.'
      };
    } on FormatException {
      return {
        'success': false,
        'message':
            'Password recovery is temporarily unavailable. Please try again later.'
      };
    } catch (_) {
      return {
        'success': false,
        'message':
            'Could not connect. Check your internet connection and try again.'
      };
    }
  }

  Future<Map<String, dynamic>> register(
    String name,
    String email,
    String password, {
    double? heightCm,
    double? weightKg,
  }) async {
    try {
      final response = await ApiConfig.send(
        '/auth/register',
        (uri) => http.post(
          uri,
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({
            'name': name,
            'email': email,
            'password': password,
            if (heightCm != null) 'heightCm': heightCm,
            if (weightKg != null) 'weightKg': weightKg,
          }),
        ),
      );

      final data = jsonDecode(response.body);
      return {
        'success': data['success'],
        'message': data['message'] ?? 'Registration failed'
      };
    } on ApiDiscoveryException catch (error) {
      return {'success': false, 'message': error.message};
    } catch (e) {
      return {'success': false, 'message': 'Network error occurred'};
    }
  }

  Future<Map<String, dynamic>> verifyOtp(String email, String otp) async {
    try {
      final response = await ApiConfig.send(
        '/auth/verify-otp',
        (uri) => http.post(
          uri,
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({'email': email, 'otp': otp}),
        ),
      );

      final data = jsonDecode(response.body);

      if (response.statusCode == 200 && data['success']) {
        await _startSession(data, email);
        return {'success': true};
      }
      return {
        'success': false,
        'message': data['message'] ?? 'Verification failed'
      };
    } on ApiDiscoveryException catch (error) {
      return {'success': false, 'message': error.message};
    } catch (e) {
      return {'success': false, 'message': 'Network error occurred'};
    }
  }

  Future<Map<String, dynamic>> resendOtp(String email) async {
    try {
      final response = await ApiConfig.send(
        '/auth/resend-otp',
        (uri) => http.post(
          uri,
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({'email': email}),
        ),
      );
      final data = jsonDecode(response.body);
      return {
        'success': data['success'],
        'message': data['message'] ?? 'Failed to resend OTP'
      };
    } on ApiDiscoveryException catch (error) {
      return {'success': false, 'message': error.message};
    } catch (e) {
      return {'success': false, 'message': 'Network error occurred'};
    }
  }

  Future<void> continueAsGuest() async {
    await initialized;
    if (isAuthenticated) return;
    _replaceDeviceSession(DeviceSession()
      ..isGuest = true
      ..name = 'Guest');
    await _device.save(_prefs);
    if (!_disposed) notifyListeners();
  }

  Future<void> logout() async {
    await initialized;
    _replaceDeviceSession(DeviceSession());
    await _device.save(_prefs);
    if (!_disposed) notifyListeners();
  }

  Future<void> updateProfileName(String name) async {
    final profile = await ApiService.updateProfileName(name);
    final savedName = profile['name'];
    if (savedName is! String || savedName.trim().isEmpty) {
      throw Exception('The server returned an invalid profile name');
    }
  }

  @override
  void dispose() {
    _disposed = true;
    if (identical(ApiConfig.session, this)) ApiConfig.session = null;
    super.dispose();
  }
}
