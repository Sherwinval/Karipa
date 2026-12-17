import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../config/api_config.dart';
import '../models/route_model.dart';
import '../models/popular_corridor_model.dart';
import '../models/activity_model.dart';
import 'api_transport.dart';
import 'activity_upload.dart';
import 'device_connectivity.dart';
import 'profile_api.dart';

class AuthenticationRequiredException extends SessionExpiredException {
  const AuthenticationRequiredException();

  @override
  String toString() => 'Please sign in again to view the leaderboard.';
}

class CorridorDistanceException implements Exception {
  const CorridorDistanceException(this.notice, this.suggestedKm);
  final String notice;
  final double suggestedKm;

  @override
  String toString() => notice;
}

class ApiService {
  /// Successful server-side saves/deletes invalidate weekly leaderboard data.
  static final activityRevision = ValueNotifier<int>(0);
  static const _localActivitiesKey = 'guestActivities';

  static void _activityChanged() => activityRevision.value++;
  static Future<void> syncPendingActivities() =>
      ActivityUpload.sync(_activityChanged);
  static Future<List<ActivityModel>> getPendingActivities() =>
      ActivityUpload.pendingActivities();

  static String get baseUrl => ApiConfig.baseUrl;

  static Future<PopularCorridorPage> popularCorridors(String bbox, String activityType) async {
    final response = await ApiConfig.send('/routes/popular', (uri) => http.get(uri.replace(
      queryParameters: {'bbox': bbox, 'activityType': activityType})));
    if (response.statusCode != 200) throw Exception('Could not load community corridors');
    final data = jsonDecode(response.body) as Map<String,dynamic>;
    return (corridors: (data['corridors'] as List).whereType<Map<String,dynamic>>()
      .map(PopularCorridorModel.fromJson).where((c)=>c.coordinates.length >= 2).toList(),
      includesDemoData: data['meta']?['includesDemoData'] == true);
  }

  static Future<List<ActivityModel>> _getLocalActivities() async {
    final prefs = await SharedPreferences.getInstance();
    final activities = prefs.getStringList(_localActivitiesKey) ?? [];
    return activities
        .map((activity) => ActivityModel.fromJson(
            jsonDecode(activity) as Map<String, dynamic>))
        .toList()
      ..sort((a, b) => b.completedAt.compareTo(a.completedAt));
  }

  /// Generate routes from the routing service and return distance-first rankings.
  static Future<List<PathRoute>> generateRoutes({
    required String activity,
    required double targetDistanceKm,
    required Map<String, dynamic> preferences,
    required double latitude,
    required double longitude,
    String? additionalNotes,
    String? corridorId,
  }) async {
    if (await DeviceConnectivity.isOffline()) {
      throw Exception(DeviceConnectivity.offlineRouteMessage);
    }
    late final http.Response response;
    try {
      response = await ApiConfig.send(
        '/routes/generate',
        (uri) => http.post(
          uri,
          headers: ApiTransport.headers(null),
          body: jsonEncode({
            'activity': activity.toLowerCase(),
            'targetDistanceKm': targetDistanceKm,
            'preferences': preferences,
            if (corridorId != null) 'corridorId': corridorId,
            if (additionalNotes != null && additionalNotes.trim().isNotEmpty)
              'additionalNotes': additionalNotes.trim(),
            'startLocation': {
              'latitude': latitude,
              'longitude': longitude,
            },
          }),
        ),
        timeout: const Duration(seconds: 20),
      );
    } on http.ClientException {
      throw Exception(
          'Unable to connect to the route service. Check your internet connection and retry.');
    } on SocketException {
      throw Exception(
          'Unable to connect to the route service. Check your internet connection and retry.');
    } on TimeoutException {
      throw Exception(
          'The route service took too long to respond. Please retry.');
    }

    if (response.statusCode == 200) {
      try {
        final data = jsonDecode(response.body);
        if (data is Map && data['success'] == true && data['routes'] is List) {
          final meta = data['meta'] is Map
              ? Map<String, dynamic>.from(data['meta'] as Map)
              : <String, dynamic>{};
          final unsupportedPreferences = meta['unsupportedPreferences'] is List
              ? (meta['unsupportedPreferences'] as List)
                  .whereType<String>()
                  .toList()
              : <String>[];
          final preferenceNotices = <String>[];
          if (additionalNotes != null &&
              additionalNotes.trim().isNotEmpty &&
              meta['notesInterpreted'] != true &&
              meta['rankingSource'] != 'groq') {
            preferenceNotices.add(
                'Additional notes could not be interpreted; selected route switches were used.');
          }
          if (unsupportedPreferences.isNotEmpty) {
            preferenceNotices.add(
                'These requests could not be verified from available routing data: ${unsupportedPreferences.join(', ')}.');
          }
          final preferenceNotice =
              preferenceNotices.isEmpty ? null : preferenceNotices.join(' ');
          return (data['routes'] as List)
              .map((r) => PathRoute.fromJson({
                    ...Map<String, dynamic>.from(r as Map),
                    'maximumDistanceDeviationKm':
                        meta['maximumDistanceDeviationKm'],
                    'closeCandidateAvailable': meta['closeCandidateAvailable'],
                    'overallInsight': r['overallInsight'] ??
                        meta['overallInsight'] ??
                        r['comparisonInsight'] ??
                        meta['comparisonInsight'],
                    'rankingSource':
                        r['rankingSource'] ?? meta['rankingSource'],
                    'preferenceNotice': preferenceNotice,
                    if (meta['corridorNotice'] is String)
                      'corridorNotice': meta['corridorNotice'],
                    if (meta['suggestedMinDistanceKm'] is num)
                      'suggestedMinDistanceKm': meta['suggestedMinDistanceKm'],
                  }))
              .toList();
        }
      } on FormatException {
        throw Exception(
            'The route service returned an unreadable response. Please retry.');
      }
      throw Exception(
          'The route service returned an invalid response. Please retry.');
    }

    if (corridorId != null && response.statusCode == 422) {
      Object? body;
      try {
        body = jsonDecode(response.body);
      } on FormatException {
        // Fall through to the standard HTTP error message.
      }
      if (body is Map && body['corridorNotice'] is String &&
          body['suggestedMinDistanceKm'] is num) {
        throw CorridorDistanceException(body['corridorNotice'] as String,
            (body['suggestedMinDistanceKm'] as num).toDouble());
      }
    }
    throw Exception(
        ApiTransport.responseMessage(response, 'Failed to generate routes'));
  }

  static void clearProfileCache() => ProfileApi.clearProfileCache();

  static Future<Map<String, dynamic>> getProfile() => ProfileApi.getProfile();

  static Future<Map<String, dynamic>?> refreshProfileIfChanged() =>
      ProfileApi.refreshProfileIfChanged();

  static Future<Map<String, dynamic>> updateProfile({
    required double? heightCm,
    required double? weightKg,
  }) =>
      ProfileApi.updateProfile(heightCm: heightCm, weightKg: weightKg);

  static Future<Map<String, dynamic>> updateProfileName(String name) =>
      ProfileApi.updateProfileName(name);

  static Future<Map<String, dynamic>> updateProfilePhoto(String photoData) =>
      ProfileApi.updateProfilePhoto(photoData);

  /// Save route to backend
  static Future<bool> saveRoute(PathRoute route) async {
    final token = await ApiTransport.getToken();
    if (token == null || token.isEmpty) return false;

    final response = await ApiConfig.sendAuthenticated(
      '/routes',
      (uri, requestToken) => http.post(
        uri,
        headers: ApiTransport.headers(requestToken),
        body: jsonEncode({
          'activityType': route.activityType,
          'distanceKm': route.distanceKm,
          'durationSeconds': route.durationSeconds,
          'score': route.score,
        }),
      ),
      timeout: const Duration(seconds: 30),
      token: token,
    );
    return response.statusCode == 201;
  }

  /// Get user's saved activities
  static Future<List<ActivityModel>> getActivities() async {
    final token = await ApiTransport.getToken();
    if (token == null || token.isEmpty) return _getLocalActivities();
    if (await DeviceConnectivity.isOffline()) return getPendingActivities();

    final response = await ApiConfig.sendAuthenticated(
      '/activities',
      (uri, requestToken) =>
          http.get(uri, headers: ApiTransport.headers(requestToken)),
      token: token,
    );

    if (response.statusCode != 200) {
      throw Exception(ApiTransport.responseMessage(
          response, 'Failed to load activity history'));
    }

    final data = jsonDecode(response.body);
    if (data is Map && data['success'] == true && data['activities'] is List) {
      return (data['activities'] as List)
          .map((a) => ActivityModel.fromJson(a as Map<String, dynamic>))
          .toList();
    }
    throw Exception('The server returned an invalid activity history response');
  }

  static Future<Map<String, dynamic>> getWeeklyLeaderboard(
      {String? activityType}) async {
    final token = await ApiTransport.getToken();
    if (token == null || token.isEmpty) {
      throw const AuthenticationRequiredException();
    }

    final response = await ApiConfig.sendAuthenticated(
      '/activities/leaderboard/weekly',
      (uri, requestToken) => http.get(
        activityType == null
            ? uri
            : uri.replace(queryParameters: {'activityType': activityType}),
        headers: ApiTransport.headers(requestToken),
      ),
      timeout: const Duration(seconds: 20),
      token: token,
    );
    if (response.statusCode != 200) {
      throw Exception(
          ApiTransport.responseMessage(response, 'Failed to load leaderboard'));
    }

    final data = jsonDecode(response.body);
    if (data is! Map || data['success'] != true || data['entries'] is! List) {
      throw Exception('The server returned an invalid leaderboard response');
    }
    return Map<String, dynamic>.from(data);
  }

  /// Get single activity by ID
  static Future<ActivityModel?> getActivity(String id) async {
    final token = await ApiTransport.getToken();
    if (token == null || token.isEmpty) return null;

    final response = await ApiConfig.sendAuthenticated(
      '/activities/$id',
      (uri, requestToken) =>
          http.get(uri, headers: ApiTransport.headers(requestToken)),
      token: token,
    );

    if (response.statusCode == 200) {
      final data = jsonDecode(response.body);
      if (data['success'] == true && data['activity'] != null) {
        return ActivityModel.fromJson(data['activity'] as Map<String, dynamic>);
      }
    }
    return null;
  }

  /// Delete activity by ID
  static Future<bool> deleteActivity(String id) async {
    if (id.startsWith('local-')) {
      final prefs = await SharedPreferences.getInstance();
      final activities = prefs.getStringList(_localActivitiesKey) ?? [];
      activities.removeWhere((activity) {
        final data = jsonDecode(activity) as Map<String, dynamic>;
        return data['id'] == id;
      });
      await prefs.setStringList(_localActivitiesKey, activities);
      return true;
    }

    final token = await ApiTransport.getToken();
    if (token == null || token.isEmpty) return false;

    final response = await ApiConfig.sendAuthenticated(
      '/activities/$id',
      (uri, requestToken) =>
          http.delete(uri, headers: ApiTransport.headers(requestToken)),
      token: token,
    );
    if (response.statusCode == 200) {
      activityRevision.value++;
      return true;
    }
    return false;
  }

  /// Record completed activity
  static Future<Map<String, dynamic>> saveActivity({
    required String activityType,
    String recordingMode = 'plan_route',
    required double distanceMeters,
    required int durationSeconds,
    int? totalElapsedSeconds,
    double? targetDistanceMeters,
    Map<String, dynamic>? routeData,
    double? averagePaceSecondsPerKm,
    double? averageSpeedKmh,
    double? calories,
    String? calorieMetCode,
    double? calorieMetValue,
    double? calorieWeightKg,
    double? calorieDurationMinutes,
    String? calorieMethodVersion,
    required String idempotencyKey,
    required DateTime startedAt,
    required DateTime completedAt,
    List<Map<String, dynamic>>? gpsData,
    List<Map<String, int>> timePerKm = const [],
  }) async {
    final payload = <String, dynamic>{
      'activityType': activityType.toLowerCase(),
      'recordingMode': recordingMode,
      'distanceMeters': distanceMeters,
      'durationSeconds': durationSeconds,
      'activeDurationSeconds': durationSeconds,
      'totalElapsedSeconds': totalElapsedSeconds ?? durationSeconds,
      'targetDistanceMeters': targetDistanceMeters,
      'averagePaceSecondsPerKm': averagePaceSecondsPerKm,
      'averageSpeedKmh': averageSpeedKmh,
      'calories': calories,
      'calorieMetCode': calorieMetCode,
      'calorieMetValue': calorieMetValue,
      'calorieWeightKg': calorieWeightKg,
      'calorieDurationMinutes': calorieDurationMinutes,
      'calorieMethodVersion': calorieMethodVersion,
      'idempotencyKey': idempotencyKey,
      'startedAt': startedAt.toUtc().toIso8601String(),
      'completedAt': completedAt.toUtc().toIso8601String(),
      'gpsData': gpsData ?? [],
      'routeData': routeData,
      'timePerKm': timePerKm,
    };

    final token = await ApiTransport.getToken();
    if (token != null && token.isNotEmpty) {
      return ActivityUpload.save(payload, token, _activityChanged);
    }
    final prefs = await SharedPreferences.getInstance();
    final activities = prefs.getStringList(_localActivitiesKey) ?? [];
    final localId = 'local-$idempotencyKey';
    if (!activities.any((activity) =>
        (jsonDecode(activity) as Map<String, dynamic>)['id'] == localId)) {
      activities
          .add(jsonEncode(ActivityUpload.localActivity(payload, id: localId)));
      if (!await prefs.setStringList(_localActivitiesKey, activities)) {
        throw StateError('Could not save the activity on this device.');
      }
    }
    return {'success': true, 'localOnly': true};
  }
}
