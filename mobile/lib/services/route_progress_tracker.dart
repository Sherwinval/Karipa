import 'dart:math' as math;

import 'package:latlong2/latlong.dart';

import 'location_service.dart';
import 'navigation_heading_tracker.dart';

const _distance = Distance(roundResult: false, calculator: Haversine());

class RouteTurn {
  const RouteTurn(this.point, this.distanceMeters, this.angle, this.bearing);

  final LatLng point;
  final double distanceMeters;
  final double angle;
  final double bearing;

  String get instruction {
    final clockwise = angle > 0;
    if (angle.abs() >= 150) return 'Make a U-turn';
    final side = clockwise ? 'right' : 'left';
    return angle.abs() < 55 ? 'Bear $side' : 'Turn $side';
  }
}

class RouteProgressTracker {
  RouteProgressTracker(List<LatLng> route) {
    for (final point in route) {
      if (points.isNotEmpty && _distance.distance(points.last, point) < 0.01) {
        continue;
      }
      _distances.add(points.isEmpty
          ? 0
          : _distances.last + _distance.distance(points.last, point));
      points.add(point);
    }
    for (var i = 1; i < points.length - 1; i++) {
      final outgoing = _distance.bearing(points[i], points[i + 1]);
      final incoming = _distance.bearing(points[i - 1], points[i]);
      final angle = NavigationHeadingTracker.shortestDelta(incoming, outgoing);
      if (angle.abs() >= 35) {
        _turns.add(RouteTurn(points[i], _distances[i], angle, outgoing));
      }
    }
    if (points.isNotEmpty) snappedPoint = points.first;
  }

  final points = <LatLng>[];
  final _distances = <double>[];
  final _turns = <RouteTurn>[];
  int segmentIndex = 0;
  LatLng? snappedPoint;
  double completedMeters = 0;
  double? offRouteDistanceMeters;

  double get remainingMeters =>
      _distances.isEmpty ? 0 : _distances.last - completedMeters;
  List<LatLng> get completed => completedMeters <= 0
      ? const []
      : [...points.take(segmentIndex + 1), snappedPoint!];
  List<LatLng> get remaining => snappedPoint == null || remainingMeters <= 0
      ? const []
      : [snappedPoint!, ...points.skip(segmentIndex + 1)];

  double get bearing => points.length < 2
      ? 0
      : _distance.bearing(points[segmentIndex], points[segmentIndex + 1]) % 360;

  RouteTurn? get nextTurn => _nextTurn(0);
  RouteTurn? get mapTurn {
    final turn = _nextTurn(25);
    return turn != null && turn.distanceMeters <= 140 ? turn : null;
  }

  RouteTurn? _nextTurn(double minimum) {
    for (final turn in _turns) {
      final distance = turn.distanceMeters - completedMeters;
      if (distance > 0 && distance >= minimum) {
        return RouteTurn(turn.point, distance, turn.angle, turn.bearing);
      }
    }
    return null;
  }

  void update(LatLng fix) {
    if (points.length < 2) return;
    final end = points.length - 2;
    var match = _search(
        fix, math.max(0, segmentIndex - 3), math.min(end, segmentIndex + 25));
    if (match.gap > 60) match = _search(fix, 0, end);
    offRouteDistanceMeters = match.gap;
    if (match.gap > 35 || match.meters < completedMeters) return;
    segmentIndex = match.index;
    snappedPoint = match.point;
    completedMeters = match.meters;
  }

  ({int index, LatLng point, double meters, double gap}) _search(
      LatLng fix, int start, int end) {
    var best =
        (index: start, point: points[start], meters: 0.0, gap: double.infinity);
    var bestScore = double.infinity;
    final scale = math.cos(fix.latitude * math.pi / 180);
    double wrap(double longitude) => (longitude + 540) % 360 - 180;
    for (var i = start; i <= end; i++) {
      final a = points[i];
      final b = points[i + 1];
      final longitude = wrap(b.longitude - a.longitude);
      final dx = longitude * scale;
      final dy = b.latitude - a.latitude;
      final x = wrap(fix.longitude - a.longitude) * scale;
      final y = fix.latitude - a.latitude;
      final t = ((x * dx + y * dy) / (dx * dx + dy * dy)).clamp(0.0, 1.0);
      final point =
          LatLng(a.latitude + t * dy, wrap(a.longitude + t * longitude));
      final meters = _distances[i] + t * (_distances[i + 1] - _distances[i]);
      final gap = _distance.distance(fix, point);
      // Prefer continuity when a later parallel road is only slightly nearer.
      final jump = math.max(0.0, meters - completedMeters - 25);
      final behind = math.max(0.0, completedMeters - meters - 10);
      final score =
          gap + math.min(14.0, jump * 0.08) + math.min(30.0, behind * 0.15);
      if (score >= bestScore) continue;
      bestScore = score;
      best = (index: i, point: point, meters: meters, gap: gap);
    }
    return best;
  }
}

class NavigationEta {
  final _samples = <RecordedPoint>[];

  void add(RecordedPoint fix) {
    _samples.add(fix);
    _prune(fix.timestamp);
  }

  void clear() => _samples.clear();

  void _prune(DateTime now) {
    _samples.removeWhere((fix) => now.difference(fix.timestamp).inSeconds > 30);
  }

  double? recentSpeed(DateTime now) {
    _prune(now);
    final moving =
        _samples.where((fix) => fix.speed.isFinite && fix.speed >= 0.8);
    final newest = _samples.lastOrNull;
    final live = newest != null &&
        newest.speed >= 0.8 &&
        newest.speed.isFinite &&
        now.difference(newest.timestamp).inSeconds <= 15;
    return live
        ? moving.map((fix) => fix.speed).reduce((a, b) => a + b) / moving.length
        : null;
  }

  Duration? estimate({
    required DateTime now,
    required double remainingMeters,
    required String activity,
    required double plannedSpeed,
  }) {
    final speed = recentSpeed(now) ?? plannedSpeed;
    if (remainingMeters <= 0) return Duration.zero;
    if (!speed.isFinite || speed <= 0) return null;
    final (minSpeed, maxSpeed) = switch (activity.toLowerCase()) {
      'cycling' => (1.5, 16.0),
      'running' || 'jogging' => (1.0, 8.0),
      _ => (0.6, 3.3),
    };
    return Duration(
        seconds: (remainingMeters / speed.clamp(minSpeed, maxSpeed)).ceil());
  }
}
