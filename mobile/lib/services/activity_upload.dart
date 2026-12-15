import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../config/api_config.dart';
import '../models/activity_model.dart';
import 'active_recording_draft_store.dart';
import 'api_transport.dart';
import 'auth_service.dart';
import 'device_connectivity.dart';
import 'pending_activity_sync_store.dart';

class ActivityUpload {
  static const _queue = PendingActivitySyncStore();
  static Future<void>? _syncing;

  static Future<String?> _owner(String token) async {
    final session = ApiConfig.session;
    if (session is AuthService && session.token == token) {
      return session.recordingOwner;
    }
    final prefs = await SharedPreferences.getInstance();
    final id = ApiTransport.accountId(token) ??
        prefs.getString('user_id') ??
        prefs.getString('userId') ??
        prefs.getString('user_email');
    return id == null ? null : 'account-$id';
  }

  static bool isNetworkFailure(Object error) =>
      error is IOException ||
      error is http.ClientException ||
      error is TimeoutException ||
      error is ApiDiscoveryException;

  static Map<String, dynamic> localActivity(
    Map<String, dynamic> payload, {
    required String id,
  }) {
    final targetMeters = payload['targetDistanceMeters'] as num?;
    final paceSeconds = payload['averagePaceSecondsPerKm'] as num?;
    return {
      ...payload,
      'id': id,
      'distanceKm': (payload['distanceMeters'] as num) / 1000,
      'targetDistanceKm': targetMeters == null ? null : targetMeters / 1000,
      'averagePaceMinPerKm': paceSeconds == null ? null : paceSeconds / 60,
    };
  }

  static Future<Map<String, dynamic>> save(
    Map<String, dynamic> payload,
    String token,
    void Function() changed,
  ) async {
    final owner = await _owner(token);
    if (!await DeviceConnectivity.isOffline()) {
      try {
        final result = await _post(payload, token);
        if (result['success'] == true) {
          if (owner != null) {
            final key = payload['idempotencyKey'] as String;
            if ((await _queue.load(owner))
                .any((item) => item['idempotencyKey'] == key)) {
              await _queue.remove(owner, key);
            }
          }
          changed();
        }
        return result;
      } catch (error) {
        if (!isNetworkFailure(error)) rethrow;
      }
    }
    if (owner == null) {
      throw StateError('Could not identify the account for offline saving.');
    }
    await _queue.enqueue(owner, payload);
    return {'success': true, 'pendingSync': true};
  }

  static Future<List<ActivityModel>> pendingActivities() async {
    final token = await ApiTransport.getToken();
    final owner = token == null ? null : await _owner(token);
    if (owner == null) return [];
    final payloads = await _queue.load(owner);
    return payloads
        .map((payload) => ActivityModel.fromJson(localActivity(
              payload,
              id: 'pending-${payload['idempotencyKey']}',
            )))
        .toList()
      ..sort((a, b) => b.completedAt.compareTo(a.completedAt));
  }

  static Future<void> sync(void Function() changed) =>
      _syncing ??= _drain(changed).whenComplete(() => _syncing = null);

  static Future<void> _drain(void Function() changed) async {
    final token = await ApiTransport.getToken();
    if (token == null || token.isEmpty) return;
    final owner = await _owner(token);
    if (owner == null) return;
    final payloads = await _queue.load(owner);
    if (payloads.isEmpty || await DeviceConnectivity.isOffline()) return;
    for (final payload in payloads) {
      if (ActiveRecordingDraftStore.isRecording.value) return;
      final currentToken = await ApiTransport.getToken();
      if (currentToken == null || await _owner(currentToken) != owner) return;
      try {
        final result = await _post(payload, currentToken);
        if (result['success'] != true) continue;
        final key = payload['idempotencyKey'] as String;
        await _queue.remove(owner, key);
        changed();
      } on Exception {
        // Leave queued activities available for the next sync trigger.
        return;
      }
    }
  }

  static Future<Map<String, dynamic>> _post(
      Map<String, dynamic> payload, String token) async {
    final response = await ApiConfig.sendAuthenticated(
      '/activities',
      (uri, requestToken) => http.post(
        uri,
        headers: ApiTransport.headers(requestToken),
        body: jsonEncode(payload),
      ),
      timeout: const Duration(seconds: 30),
      token: token,
    );

    if (response.statusCode == 201 || response.statusCode == 200) {
      try {
        final data = jsonDecode(response.body);
        if (data is Map && data['success'] == true && data['activity'] is Map) {
          return {
            'success': true,
            'activity': data['activity'],
            'alreadySaved': data['alreadySaved'] == true,
          };
        }
      } on FormatException {
        return {
          'success': false,
          'message': 'The server returned an invalid save confirmation.',
        };
      }
      return {
        'success': false,
        'message': 'The server did not confirm that the activity was saved.',
      };
    }
    return {
      'success': false,
      'message':
          ApiTransport.responseMessage(response, 'Failed to save activity'),
    };
  }
}
