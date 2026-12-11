import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter_map/flutter_map.dart';

import 'route_preview_geometry.dart';

typedef RoutePreviewArrow = ({Offset center, Offset direction});

List<RoutePreviewArrow> routePreviewArrows({
  required MapCamera camera,
  required RoutePreviewPath path,
  required List<({int segment, double fraction})> junctions,
  required List<Rect> exclusions,
  required bool compact,
}) {
  if (path.world.length < 2) return const [];
  final scale = camera.getZoomScale(camera.zoom, 0);
  final origin = camera.projectAtZoom(camera.center);
  final canvasCenter = camera.nonRotatedSize.center(Offset.zero);
  final rotation = camera.rotationRad;
  final cosine = math.cos(rotation);
  final sine = math.sin(rotation);
  final viewport = (Offset.zero & camera.nonRotatedSize).deflate(12);
  final spacing = compact ? 92.0 : 76.0;
  final clearance = compact ? 57.0 : 55.0;
  final maximum = compact ? 4 : (viewport.longestSide / 41).ceil().clamp(5, 18);
  final arrows = <RoutePreviewArrow>[];
  final segments =
      <({int index, Offset start, Offset direction, double length})>[];
  final visibleSegments = <int, int>{};
  Offset project(Offset point) {
    final relative = point * scale - origin;
    return canvasCenter +
        Offset(relative.dx * cosine - relative.dy * sine,
            relative.dx * sine + relative.dy * cosine);
  }

  var start = project(path.world.first);
  for (var i = 0; i < path.world.length - 1; i++) {
    final end = project(path.world[i + 1]);
    final delta = end - start;
    final length = delta.distance;
    if (length > 0 &&
        viewport.inflate(12).overlaps(Rect.fromPoints(start, end).inflate(1))) {
      visibleSegments[i] = segments.length;
      segments.add(
          (index: i, start: start, direction: delta / length, length: length));
    }
    start = end;
  }

  bool add(int slot, double along, {bool departure = false}) {
    if (arrows.length >= maximum) return false;
    final segment = segments[slot];
    final center = segment.start + segment.direction * along;
    if (!viewport.contains(center) ||
        exclusions.any((rect) => rect.inflate(11).contains(center)) ||
        arrows.any((arrow) => (arrow.center - center).distance < clearance)) {
      return false;
    }
    // On a shared street, let the selected section show its direction alone.
    // In the overview retain a single departure cue even on an out-and-back.
    if (!departure &&
        segments.any((other) {
          if (dot(segment.direction, other.direction) > -0.85) return false;
          final relative = center - other.start;
          final projection = dot(relative, other.direction);
          return projection >= -3 &&
              projection <= other.length + 3 &&
              (relative - other.direction * projection).distanceSquared < 121;
        })) {
      return false;
    }
    arrows.add((center: center, direction: segment.direction));
    return true;
  }

  bool addAtDistance(double pixels, {bool departure = false}) {
    if (pixels <= 0 || pixels >= path.worldDistances.last * scale) return false;
    var low = 0;
    var high = path.worldDistances.length - 1;
    while (high - low > 1) {
      final mid = (low + high) ~/ 2;
      if (path.worldDistances[mid] * scale <= pixels) {
        low = mid;
      } else {
        high = mid;
      }
    }
    final slot = visibleSegments[low];
    return slot != null &&
        add(slot, pixels - path.worldDistances[low] * scale,
            departure: departure);
  }

  for (final pixels in [32.0, 44.0, 56.0, 68.0]) {
    if (addAtDistance(pixels, departure: true)) break;
  }
  for (final junction in junctions) {
    if (arrows.length >= maximum) break;
    final a = path.worldDistances[junction.segment];
    final b = path.worldDistances[junction.segment + 1];
    final pixels = (a + (b - a) * junction.fraction) * scale;
    final offset = compact ? 55 : 46;
    addAtDistance(pixels - offset);
    addAtDistance(pixels + offset);
  }

  for (var slot = 0;
      slot < segments.length && arrows.length < maximum;
      slot++) {
    final segment = segments[slot];
    final base = path.worldDistances[segment.index] * scale;
    // Restrict sampling to the viewport even for very long, sparsely
    // sampled segments. Pan keeps the original route-distance spacing.
    final middle = dot(viewport.center - segment.start, segment.direction);
    final radius = (viewport.bottomRight - viewport.center).distance;
    final from = math.max(0.0, middle - radius);
    final to = math.min(segment.length, middle + radius);
    var sample = ((base + from - spacing / 2) / spacing).ceil() * spacing +
        spacing / 2 -
        base;
    while (sample <= to && arrows.length < maximum) {
      add(slot, sample);
      sample += spacing;
    }
  }
  return arrows;
}
