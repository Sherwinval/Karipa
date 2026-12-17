import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'route_progress_tracker.dart';
import 'unit_preferences.dart';

class RecordingNotificationStats {
  const RecordingNotificationStats({
    required this.activity,
    required this.freeRecording,
    required this.paused,
    required this.distanceMeters,
    required this.elapsed,
    required this.paceOrSpeed,
    this.routeName,
    this.remainingMeters,
    this.offRoute = false,
    this.turn,
  });

  final String activity;
  final bool freeRecording;
  final bool paused;
  final double distanceMeters;
  final String elapsed;
  final String paceOrSpeed;
  final String? routeName;
  final double? remainingMeters;
  final bool offRoute;
  final RouteTurn? turn;

  RouteTurn? get upcomingTurn {
    final next = turn;
    return next != null && next.distanceMeters <= 120 ? next : null;
  }

  Map<String, Object> notification(UnitPreferences units) {
    final name = routeName?.trim();
    final mode = freeRecording
        ? 'Free Recording'
        : (name == null || name.isEmpty ? 'Planned Route' : name);
    final activityName = activity.isEmpty
        ? 'Activity'
        : '${activity[0].toUpperCase()}${activity.substring(1).toLowerCase()}';
    final distance = units.formatDistance(distanceMeters / 1000,
        decimals: freeRecording ? 2 : 1);
    final remaining = remainingMeters;
    final body = <String>[
      if (paused) 'Paused',
      if (freeRecording) distance else '$distance done',
      if (!freeRecording && remaining != null)
        '${units.formatDistance(remaining / 1000, decimals: 1)} left',
      elapsed,
      if (freeRecording) paused ? mode : paceOrSpeed,
      if (!freeRecording && !paused) _routeContext(units),
    ];
    return {
      'title': 'Karipa • $activityName • ${paused ? 'Paused' : mode}',
      'body': body.join(' • '),
      'action': paused ? 'resume' : 'pause',
      'actionLabel': paused ? 'Resume' : 'Pause',
      'channelId': 'karipa_active_recording',
      'ongoing': true,
      'noClear': true,
      'autoCancel': false,
      'onlyAlertOnce': true,
    };
  }

  String _routeContext(UnitPreferences units) {
    if (offRoute) return 'Off route — head back toward path';
    final next = upcomingTurn;
    if (next == null) return 'On route';
    final meters = next.distanceMeters;
    final distance = units.isImperial
        ? '${(meters / 0.3048).round()} ft'
        : '${meters.round()} m';
    return '${next.instruction} in $distance';
  }
}

class RecordingNotificationService {
  RecordingNotificationService({
    required this.units,
    required this.onPauseChanged,
    required this.onOpen,
    required this.onStop,
  });

  static const _channel = MethodChannel('karipa/workout');
  static final _random = Random.secure();
  late final String _session = List.generate(8, (_) => _random.nextInt(0x10000))
      .map((part) => part.toRadixString(16).padLeft(4, '0'))
      .join();
  final UnitPreferences units;
  final ValueChanged<bool> onPauseChanged;
  final VoidCallback onOpen;
  final VoidCallback onStop;
  final _clock = Stopwatch()..start();
  Duration _lastRefresh = Duration.zero;
  RecordingNotificationStats? _last;
  UnitSystem? _lastUnitSystem;
  bool _listening = false;
  bool _closed = false;

  bool get isActive => !_closed && _last != null;

  bool get needsStart =>
      !_closed &&
      _last == null &&
      !kIsWeb &&
      defaultTargetPlatform == TargetPlatform.android;

  void start(RecordingNotificationStats stats) {
    if (!needsStart) return;
    _channel.setMethodCallHandler(_handleAction);
    _listening = true;
    _publish('start', stats);
  }

  void update(RecordingNotificationStats stats) {
    final last = _last;
    if (last == null || _closed) return;
    final changed = last.paused != stats.paused ||
        units.system != _lastUnitSystem ||
        (!stats.paused &&
            (last.offRoute != stats.offRoute ||
                last.upcomingTurn?.point != stats.upcomingTurn?.point));
    if (!changed &&
        (stats.paused ||
            (_clock.elapsed - _lastRefresh < const Duration(seconds: 5) &&
                (stats.distanceMeters - last.distanceMeters).abs() < 25))) {
      return;
    }
    _publish('update', stats);
  }

  void stop() {
    if (_closed) return;
    _closed = true;
    if (!_listening) return;
    _channel.setMethodCallHandler(null);
    unawaited(_send('stop', {'session': _session}));
  }

  void _publish(String method, RecordingNotificationStats stats) {
    _last = stats;
    _lastRefresh = _clock.elapsed;
    _lastUnitSystem = units.system;
    unawaited(
        _send(method, {'session': _session, ...stats.notification(units)}));
  }

  Future<void> _send(String method, Map<String, Object> data) async {
    try {
      await _channel.invokeMethod<void>(method, data);
    } on MissingPluginException {
      return;
    } on PlatformException catch (error) {
      if (method == 'start' && !_closed) _last = null;
      debugPrint('Recording notification $method failed: ${error.code}');
    }
  }

  Future<void> _handleAction(MethodCall call) async {
    if (_closed || call.arguments != _session) return;
    switch (call.method) {
      case 'pause':
        onPauseChanged(true);
      case 'resume':
        onPauseChanged(false);
      case 'open':
        onOpen();
      case 'stop':
        onOpen();
        onStop();
      case 'refresh':
        final last = _last;
        if (last != null) _publish('update', last);
      case 'unavailable':
        _last = null;
    }
  }
}
