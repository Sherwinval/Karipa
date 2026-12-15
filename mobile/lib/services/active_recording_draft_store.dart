import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/route_model.dart';
import 'location_service.dart';

class ActiveRecordingDraft {
  ActiveRecordingDraft({
    required this.recordingMode,
    required this.activityType,
    required this.startedAtUtc,
    this.route,
    this.weightKg,
  });

  final String recordingMode;
  final String activityType;
  final DateTime startedAtUtc;
  final PathRoute? route;
  final double? weightKg;
  final points = <RecordedPoint>[];
  final timePerKm = <Map<String, int>>[];
  int accumulatedPausedMs = 0;
  DateTime? pausedAtUtc;
  DateTime? completedAtUtc;
  double distanceMeters = 0;

  String get idempotencyKey =>
      'tracking-${startedAtUtc.microsecondsSinceEpoch}';
  bool get isPaused => pausedAtUtc != null;

  int elapsedSeconds(DateTime now) =>
      math.max(0, (completedAtUtc ?? now).difference(startedAtUtc).inSeconds);

  int activeMilliseconds(DateTime now) => math.max(
        0,
        (pausedAtUtc ?? completedAtUtc ?? now)
                .difference(startedAtUtc)
                .inMilliseconds -
            accumulatedPausedMs,
      );

  void togglePause(DateTime now) {
    final pausedAt = pausedAtUtc;
    if (pausedAt == null) {
      pausedAtUtc = now;
    } else {
      accumulatedPausedMs +=
          math.max(0, now.difference(pausedAt).inMilliseconds);
      pausedAtUtc = null;
    }
  }

  void addPoint(RecordedPoint point, RecordedPoint? previous) {
    points.add(point);
    if (previous == null) return;
    final segment = GpsSegmentDistance.acceptedMeters(previous, point);
    final before = distanceMeters;
    distanceMeters += segment;
    while (distanceMeters >= (timePerKm.length + 1) * 1000) {
      final kilometer = timePerKm.length + 1;
      final fraction = (kilometer * 1000 - before) / segment;
      final crossing = previous.timestamp.add(Duration(
        milliseconds:
            (point.timestamp.difference(previous.timestamp).inMilliseconds *
                    fraction)
                .round(),
      ));
      final previousSeconds = timePerKm.fold<int>(
          0, (total, split) => total + split['timeSeconds']!);
      timePerKm.add({
        'kilometer': kilometer,
        'timeSeconds':
            math.max(0, activeMilliseconds(crossing) ~/ 1000 - previousSeconds),
      });
    }
  }

  Map<String, dynamic> toJson() => {
        'recordingMode': recordingMode,
        'activityType': activityType,
        'route': route?.toJson(),
        'weightKg': weightKg,
        'startedAtUtc': startedAtUtc.toIso8601String(),
        'accumulatedPausedMs': accumulatedPausedMs,
        'isPaused': isPaused,
        'pausedAtUtc': pausedAtUtc?.toIso8601String(),
        'completedAtUtc': completedAtUtc?.toIso8601String(),
        'points': points.map((point) => point.toJson()).toList(),
        'distanceMeters': distanceMeters,
        'timePerKm': timePerKm,
      };

  factory ActiveRecordingDraft.fromJson(Map<String, dynamic> json) =>
      ActiveRecordingDraft(
        recordingMode: json['recordingMode'] as String,
        activityType: json['activityType'] as String,
        route: json['route'] == null
            ? null
            : PathRoute.fromJson(json['route'] as Map<String, dynamic>),
        weightKg: (json['weightKg'] as num?)?.toDouble(),
        startedAtUtc: DateTime.parse(json['startedAtUtc'] as String).toUtc(),
      )
        ..accumulatedPausedMs = json['accumulatedPausedMs'] as int
        ..pausedAtUtc = DateTime.tryParse(json['pausedAtUtc'] as String? ?? '')
        ..completedAtUtc =
            DateTime.tryParse(json['completedAtUtc'] as String? ?? '')
        ..distanceMeters = (json['distanceMeters'] as num).toDouble()
        ..points.addAll((json['points'] as List).map(
            (point) => RecordedPoint.fromJson(point as Map<String, dynamic>)))
        ..timePerKm.addAll((json['timePerKm'] as List)
            .map((split) => Map<String, int>.from(split as Map)));
}

class ActiveRecordingDraftStore {
  ActiveRecordingDraftStore(String owner)
      : _key = 'activeRecordingDraft.$owner';

  final String _key;
  static final isRecording = ValueNotifier(false);
  Future<void> _pending = Future.value();
  static const checkpointInterval = Duration(seconds: 10);
  static const checkpointPoints = 5;

  Future<ActiveRecordingDraft?> load() async {
    await _pending;
    final prefs = await SharedPreferences.getInstance();
    return _read(prefs);
  }

  ActiveRecordingDraft? _read(SharedPreferences prefs) {
    final json = prefs.getString(_key);
    if (json == null) return null;
    return ActiveRecordingDraft.fromJson(
        jsonDecode(json) as Map<String, dynamic>);
  }

  Future<void> save(ActiveRecordingDraft draft) {
    final json = jsonEncode(draft.toJson());
    return _write((prefs) => prefs.setString(_key, json));
  }

  Future<void> clear(String idempotencyKey) => _write((prefs) async {
        final draft = _read(prefs);
        if (draft?.idempotencyKey != idempotencyKey) return true;
        return prefs.remove(_key);
      });

  Future<void> _write(Future<bool> Function(SharedPreferences) action) {
    final write = _pending.then((_) async {
      if (!await action(await SharedPreferences.getInstance())) {
        throw StateError('Could not update the recording draft.');
      }
    });
    _pending = write.then<void>((_) {}, onError: (Object _) {});
    return write;
  }
}
