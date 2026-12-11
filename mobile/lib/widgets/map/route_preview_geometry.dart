import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

const _distance = Distance(roundResult: false, calculator: Haversine());
const _projection = Epsg3857();

/// Presentation geometry. Distances index occurrences along the supplied path.
class RoutePreviewGeometry {
  RoutePreviewGeometry(List<LatLng> coordinates)
      : points = List.unmodifiable(
          coordinates.every(isUsablePoint) ? coordinates : const <LatLng>[],
        ) {
    for (final point in points) {
      if (_vertices.isNotEmpty && _vertices.last == point) continue;
      _meters.add(_vertices.isEmpty
          ? 0
          : _meters.last + _distance.distance(_vertices.last, point));
      _vertices.add(point);
      _world.add(_projection.latLngToOffset(point, 0));
    }
    whole = RoutePreviewPath._(0, lengthMeters, _vertices, _world);
  }

  final List<LatLng> points;
  final _vertices = <LatLng>[];
  final _meters = <double>[];
  final _world = <Offset>[];

  /// A 5 m geodesic tolerance allows small provider endpoint discrepancies.
  /// The line retains both coordinates and no connector is added.
  static const closingToleranceMeters = 5.0;

  static bool isUsablePoint(LatLng point) =>
      point.latitude.isFinite &&
      point.longitude.isFinite &&
      point.latitude.abs() <= 85.05112878 &&
      point.longitude.abs() <= 180;

  double get lengthMeters => _meters.lastOrNull ?? 0;
  bool get hasPath => lengthMeters > 0;
  late final bool isClosed =
      // A tiny, otherwise open segment must still show both endpoints.
      lengthMeters > 2 * closingToleranceMeters &&
          _distance.distance(points.first, points.last) <=
              closingToleranceMeters;

  late final RoutePreviewPath whole;
  late final _junctions = _junctionVisits();
  late final junctionFractions = [
    for (final visit in _junctions) _fractionAt(visit),
  ];
  late final sections = _buildSections();

  ({int segment, double fraction}) _fractionAt(double meters) {
    final segment = _segmentAt(meters);
    return (
      segment: segment,
      fraction: (meters - _meters[segment]) /
          (_meters[segment + 1] - _meters[segment]),
    );
  }

  int _segmentAt(double meters) {
    var low = 0;
    var high = _meters.length - 1;
    while (high - low > 1) {
      final mid = (low + high) ~/ 2;
      if (_meters[mid] <= meters) {
        low = mid;
      } else {
        high = mid;
      }
    }
    return low;
  }

  Offset _worldAt(double meters, int segment) => Offset.lerp(
        _world[segment],
        _world[segment + 1],
        (meters - _meters[segment]) / (_meters[segment + 1] - _meters[segment]),
      )!;

  RoutePreviewPath _section(double from, double to) {
    final first = _segmentAt(from);
    final last = _segmentAt(to);
    final start = _worldAt(from, first);
    final end = _worldAt(to, last);
    final world = [
      start,
      for (var i = first + 1; i <= last; i++) _world[i],
      if (to > _meters[last]) end,
    ];
    final vertices = [
      if (from == _meters[first])
        _vertices[first]
      else
        _projection.offsetToLatLng(start, 0),
      for (var i = first + 1; i <= last; i++) _vertices[i],
      if (to > _meters[last])
        to == _meters[last + 1]
            ? _vertices[last + 1]
            : _projection.offsetToLatLng(end, 0),
    ];
    final visits = [
      for (final visit in _junctions)
        if (visit > from && visit < to) visit,
    ];
    final junctions = <({int segment, double fraction})>[];
    for (final visit in visits) {
      final segment = _segmentAt(visit) - first;
      final a = math.max(from, _meters[segment + first]);
      final b = math.min(to, _meters[segment + first + 1]);
      junctions.add((segment: segment, fraction: (visit - a) / (b - a)));
    }
    return RoutePreviewPath._(from, to, vertices, world, junctions);
  }

  List<RoutePreviewPath> _buildSections() {
    if (!hasPath) return const [];
    final limit = math.max(550.0, lengthMeters / 18);
    final breaks = <double>[0, lengthMeters];
    // Keep each crossing visit inside its section, with both branches visible.
    for (var i = 1; i < _junctions.length; i++) {
      final incoming = _junctions[i - 1];
      final outgoing = _junctions[i];
      breaks.add((incoming + outgoing) / 2);
    }
    final bends = <double>[];
    for (var i = 1; i < _vertices.length - 1; i++) {
      final approach = _world[i] - _world[i - 1];
      final departure = _world[i + 1] - _world[i];
      final cosine =
          dot(approach, departure) / (approach.distance * departure.distance);
      if (cosine < -0.82) {
        // A reversal keeps the two passes of an out-and-back independently
        // inspectable even when the return has a different vertex density.
        final reversal = _meters[i];
        breaks.removeWhere((cut) =>
            cut > 0 && cut < lengthMeters && (cut - reversal).abs() <= 0.1);
        breaks.add(reversal);
      } else if (cosine < 0.64) {
        bends.add(_meters[i]);
      }
    }
    breaks.sort();
    final cuts = <double>[0];
    for (var i = 1; i < breaks.length; i++) {
      final start = breaks[i - 1];
      final end = breaks[i];
      final count = ((end - start) / limit).ceil();
      for (var j = 1; j < count; j++) {
        final target = start + (end - start) * j / count;
        final nearby = bends.where((bend) =>
            (bend - target).abs() < limit * 0.2 &&
            _junctions.every((visit) => (visit - bend).abs() > 35));
        final preferred = nearby.fold(target, (best, bend) {
          return best == target || (bend - target).abs() < (best - target).abs()
              ? bend
              : best;
        });
        // Shift a distance cut away from a junction as well as a bend cut.
        var cut = preferred;
        for (final visit in _junctions) {
          if ((visit - cut).abs() < 35) cut = visit + 35;
        }
        if (cut > cuts.last + 18 && cut < end - 18) cuts.add(cut);
      }
      cuts.add(end);
    }
    return List.unmodifiable([
      for (var i = 1; i < cuts.length; i++) _section(cuts[i - 1], cuts[i]),
    ]);
  }

  List<double> _junctionVisits() {
    if (!hasPath) return const [];
    // Compare in the same Web Mercator space as the rendered line. Three
    // meters groups near-coincident passes sampled on slightly different lines.
    final degrees = _vertices.first.latitude;
    final proximity = 3 / (156543 * math.cos(degrees * math.pi / 180));
    final extent = Rect.fromPoints(_world.first, _world.last);
    final bounds = _world.fold(
        extent, (rect, p) => rect.expandToInclude(Rect.fromPoints(p, p)));
    final vertical = bounds.height > bounds.width;
    double leading(Rect rect) => vertical ? rect.top : rect.left;
    double trailing(Rect rect) => vertical ? rect.bottom : rect.right;
    final segments = [
      for (var i = 1; i < _world.length; i++)
        (
          index: i - 1,
          bounds: Rect.fromPoints(_world[i - 1], _world[i]).inflate(proximity)
        ),
    ]..sort((a, b) => leading(a.bounds).compareTo(leading(b.bounds)));
    final visits = <double>[];
    final overlaps = <({double from, double to})>[];
    double at(int i, double t) =>
        _meters[i] + t * (_meters[i + 1] - _meters[i]);

    for (var i = 0; i < segments.length; i++) {
      final a = segments[i];
      final start = _world[a.index];
      final delta = _world[a.index + 1] - start;
      for (var j = i + 1; j < segments.length; j++) {
        final b = segments[j];
        if (leading(b.bounds) > trailing(a.bounds)) break;
        if ((a.index - b.index).abs() <= 1 || !a.bounds.overlaps(b.bounds)) {
          continue;
        }
        final gap = _world[b.index] - start;
        final other = _world[b.index + 1] - _world[b.index];
        final denominator = _cross(delta, other);
        final lengthProduct = delta.distance * other.distance;
        if (denominator.abs() > lengthProduct * 1e-6) {
          final t = _cross(gap, other) / denominator;
          final u = _cross(gap, delta) / denominator;
          if (_onSegment(t) && _onSegment(u)) {
            visits.add(at(a.index, t.clamp(0.0, 1.0)));
            visits.add(at(b.index, u.clamp(0.0, 1.0)));
            continue;
          }
        }
        if (denominator.abs() <= lengthProduct * 0.045) {
          // Merge contiguous overlap segments into visits, regardless of how
          // densely each pass was sampled.
          void addOverlap(int index, Offset offset, Offset axis, Offset span) {
            final t = dot(offset, axis) / axis.distanceSquared;
            final u = dot(offset + span, axis) / axis.distanceSquared;
            final from = math.max(0.0, math.min(t, u));
            final to = math.min(1.0, math.max(t, u));
            if (to <= from) return;
            final midpoint = (from + to) / 2;
            final closest = offset + span * ((midpoint - t) / (u - t));
            if (_cross(closest, axis).abs() <= axis.distance * proximity) {
              overlaps.add((from: at(index, from), to: at(index, to)));
            }
          }

          addOverlap(a.index, gap, delta, other);
          addOverlap(b.index, -gap, other, delta);
        }
      }
    }
    overlaps.sort((a, b) => a.from.compareTo(b.from));
    var from = 0.0;
    var to = -2.0;
    for (final overlap in overlaps) {
      if (overlap.from > to + 0.1) {
        if (to > from) visits.add((from + to) / 2);
        from = overlap.from;
        to = overlap.to;
      } else {
        to = math.max(to, overlap.to);
      }
    }
    if (to > from) visits.add((from + to) / 2);

    visits.sort();
    final result = <double>[];
    for (final visit in visits) {
      if (visit > 0.1 &&
          visit < lengthMeters - 0.1 &&
          (result.isEmpty || visit - result.last >= 0.1)) {
        result.add(visit);
      }
    }
    return result;
  }
}

bool _onSegment(double t) => t >= -1e-8 && t <= 1 + 1e-8;
double _cross(Offset a, Offset b) => a.dx * b.dy - a.dy * b.dx;
double dot(Offset a, Offset b) => a.dx * b.dx + a.dy * b.dy;

class RoutePreviewPath {
  RoutePreviewPath._(
    this.startMeters,
    this.endMeters,
    List<LatLng> points,
    List<Offset> world, [
    List<({int segment, double fraction})> junctions = const [],
  ])  : points = List.unmodifiable(points),
        world = List.unmodifiable(world),
        junctions = List.unmodifiable(junctions) {
    final lengths = <double>[0];
    for (var i = 1; i < world.length; i++) {
      lengths.add(lengths.last + (world[i] - world[i - 1]).distance);
    }
    worldDistances = List.unmodifiable(lengths);
  }

  final double startMeters;
  final double endMeters;
  final List<LatLng> points;
  final List<Offset> world;
  final List<({int segment, double fraction})> junctions;
  late final List<double> worldDistances;
}
