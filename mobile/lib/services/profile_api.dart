import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../config/api_config.dart';
import 'api_transport.dart';
import 'auth_service.dart';

class ProfileApi {
  static String? _profileEtag;

  static void clearProfileCache() {
    _profileEtag = null;
  }

  static AuthService? get _auth {
    final session = ApiConfig.session;
    return session is AuthService ? session : null;
  }

  static Future<Map<String, dynamic>> getProfile() async {
    final auth = _auth;
    final cached = auth?.cachedProfile ?? const <String, dynamic>{};
    if (auth?.remoteSyncPaused == true) return cached;
    try {
      return await _request() ?? {'heightCm': null, 'weightKg': null};
    } on SessionExpiredException {
      return auth?.cachedProfile ?? cached;
    } on ApiDiscoveryException {
      if (cached.isNotEmpty) return cached;
      rethrow;
    } on IOException {
      if (cached.isNotEmpty) return cached;
      rethrow;
    } on http.ClientException {
      if (cached.isNotEmpty) return cached;
      rethrow;
    } on TimeoutException {
      if (cached.isNotEmpty) return cached;
      rethrow;
    }
  }

  static Future<Map<String, dynamic>?> refreshProfileIfChanged() =>
      _request(conditional: true);

  static Future<Map<String, dynamic>> updateProfile({
    required double? heightCm,
    required double? weightKg,
  }) =>
      _update({'heightCm': heightCm, 'weightKg': weightKg}, 'measurements');

  static Future<Map<String, dynamic>> updateProfileName(String name) =>
      _update({'name': name}, 'name');

  static Future<Map<String, dynamic>> updateProfilePhoto(String photoData) =>
      _update({'photoData': photoData}, 'photo');

  static Future<Map<String, dynamic>> _update(
      Map<String, dynamic> body, String field) async {
    final profile = await _request(
      body: body,
      failure: 'Failed to save profile $field',
      timeout: field == 'photo'
          ? const Duration(seconds: 30)
          : const Duration(seconds: 20),
    );
    if (profile == null) {
      throw Exception('Sign in to save your profile $field.');
    }
    return profile;
  }

  static Future<Map<String, dynamic>?> _request({
    bool conditional = false,
    Map<String, dynamic>? body,
    String failure = 'Failed to load profile measurements',
    Duration timeout = const Duration(seconds: 20),
  }) async {
    final auth = _auth;
    final generation = auth?.sessionGeneration;
    final token = await ApiTransport.getToken();
    if (token == null || token.isEmpty) return null;

    final response = await ApiConfig.sendAuthenticated(
      '/auth/profile',
      (uri, token) => body == null
          ? http.get(uri, headers: {
              ...ApiTransport.headers(token),
              if (conditional && _profileEtag != null)
                'If-None-Match': _profileEtag!,
            })
          : http.patch(uri,
              headers: ApiTransport.headers(token), body: jsonEncode(body)),
      timeout: timeout,
      token: token,
    );
    if (conditional && response.statusCode == 304) return null;
    if (response.statusCode != 200) {
      throw Exception(ApiTransport.responseMessage(response, failure));
    }
    final data = jsonDecode(response.body);
    if (data is! Map || data['success'] != true || data['profile'] is! Map) {
      throw Exception('The server returned an invalid profile response');
    }
    final profile = Map<String, dynamic>.from(data['profile'] as Map);
    if (!identical(auth, _auth) || generation != auth?.sessionGeneration) {
      throw const SessionExpiredException();
    }
    _profileEtag = response.headers['etag'] ?? _profileEtag;
    await auth?.cacheProfile(profile);
    return profile;
  }
}
