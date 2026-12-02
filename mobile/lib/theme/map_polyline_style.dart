import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

/// Shared dimensions for planned routes and recorded GPS tracks on every map.
abstract final class MapPolylineStyle {
  static const double strokeWidth = 3.0;
  static const double borderStrokeWidth = 0.75;
  static const double routeOpacity = 0.88;
  static const EdgeInsets boundsPadding = EdgeInsets.all(28);

  static Polyline line({
    required List<LatLng> points,
    required Color color,
  }) =>
      Polyline(
        points: points,
        color: color,
        strokeWidth: strokeWidth,
        borderColor: Colors.black.withValues(alpha: 0.35),
        borderStrokeWidth: borderStrokeWidth,
        strokeCap: StrokeCap.round,
        strokeJoin: StrokeJoin.round,
      );
}
