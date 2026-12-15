import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart' as geo;
import '../theme/design_tokens.dart';
import '../theme/map_polyline_style.dart';
import '../services/route_progress_tracker.dart';
import 'map/live_navigation_map.dart';
import 'map/route_preview_geometry.dart';
import 'map/route_preview_overlay.dart';

class RouteMapWidget extends StatefulWidget {
  final List<geo.LatLng> routePoints;
  final List<geo.LatLng>? trackedPoints;
  final geo.LatLng? currentLocation;
  final bool interactive;
  final double initialZoom;
  final bool navigating;
  final double? navigationHeading;
  final double? navigationAccuracy;
  final RouteProgressTracker? progress;
  final bool showGuidanceBanner;
  final RoutePreviewGeometry? previewGeometry;
  final int? previewSection;

  const RouteMapWidget({
    super.key,
    this.showGuidanceBanner = true,
    required this.routePoints,
    this.trackedPoints,
    this.currentLocation,
    this.interactive = true,
    this.initialZoom = 14.5,
    this.navigating = false,
    this.navigationHeading,
    this.navigationAccuracy,
    this.progress,
    this.previewGeometry,
    this.previewSection,
  });

  @override
  State<RouteMapWidget> createState() => _RouteMapWidgetState();
}

class _RouteMapWidgetState extends State<RouteMapWidget> {
  final MapController _mapController = MapController();
  late final _tiles = NetworkTileProvider(silenceExceptions: true);
  bool _mapReady = false;
  late var _route =
      widget.previewGeometry ?? RoutePreviewGeometry(widget.routePoints);
  late var _track = RoutePreviewGeometry(widget.trackedPoints ?? const []);

  RoutePreviewPath? get _section {
    final index = widget.previewSection;
    return index == null ? null : _route.sections[index];
  }

  geo.LatLng get _initialCenter {
    if (_route.points.isNotEmpty) return _route.points.first;
    final location = widget.currentLocation;
    if (location != null && RoutePreviewGeometry.isUsablePoint(location)) {
      return location;
    }
    if (_track.points.isNotEmpty) return _track.points.first;
    return const geo.LatLng(14.5995, 120.9842);
  }

  void _fitRoute() {
    if (!_mapReady) return;
    final section = _section;
    final points = section?.points ?? [..._route.points, ..._track.points];
    if (points.isEmpty) return;
    if (points.every((point) => point == points.first)) {
      _mapController.move(points.first, widget.initialZoom);
      return;
    }

    final size = _mapController.camera.nonRotatedSize;
    const overviewPadding = MapPolylineStyle.boundsPadding;
    final padX = math.min(
        size.width * 0.23, section == null ? overviewPadding.left : 70.0);
    final padY = math.min(
        size.height * 0.24, section == null ? overviewPadding.top : 66.0);
    _mapController.fitCamera(
      CameraFit.bounds(
        bounds: LatLngBounds.fromPoints(points),
        padding: EdgeInsets.symmetric(horizontal: padX, vertical: padY),
        maxZoom: 18,
      ),
    );
  }

  @override
  void didUpdateWidget(covariant RouteMapWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    final routeChanged = oldWidget.routePoints != widget.routePoints ||
        oldWidget.previewGeometry != widget.previewGeometry;
    final trackChanged = oldWidget.trackedPoints != widget.trackedPoints;
    if (routeChanged) {
      _route =
          widget.previewGeometry ?? RoutePreviewGeometry(widget.routePoints);
    }
    if (trackChanged && !widget.navigating) {
      _track = RoutePreviewGeometry(widget.trackedPoints ?? const []);
    }
    if (!_mapReady || widget.navigating || oldWidget.navigating) return;
    if (routeChanged ||
        oldWidget.previewSection != widget.previewSection ||
        (!widget.interactive && trackChanged)) {
      // A new selection frames once. Subsequent gestures keep this selection.
      _scheduleFit();
    } else if (oldWidget.currentLocation != widget.currentLocation) {
      final location = widget.currentLocation;
      if (location != null && RoutePreviewGeometry.isUsablePoint(location)) {
        _mapController.move(location, _mapController.camera.zoom);
      }
    }
  }

  void _scheduleFit() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !widget.navigating) _fitRoute();
    });
  }

  @override
  void dispose() {
    _mapController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.navigating) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(AppRadii.panel),
        child: LiveNavigationMap(
          route: widget.routePoints,
          track: widget.trackedPoints ?? const [],
          location: widget.currentLocation,
          heading: widget.navigationHeading,
          accuracy: widget.navigationAccuracy,
          progress: widget.progress,
          showGuidanceBanner: widget.showGuidanceBanner,
        ),
      );
    }
    final scheme = Theme.of(context).colorScheme;
    final recenterAtTop = RoutePreviewOverlay.recenterAtTop(context);
    final section = _section;
    final compact = !widget.interactive;
    final polylines = [
      if (_route.hasPath)
        MapPolylineStyle.line(
          points: _route.points,
          color: section == null
              ? MapPolylineStyle.planned
              : MapPolylineStyle.inactive,
          casing: section == null
              ? MapPolylineStyle.plannedCasing
              : MapPolylineStyle.inactiveCasing,
          width: compact
              ? MapPolylineStyle.cardRouteWidth
              : MapPolylineStyle.detailRouteWidth,
          casingWidth: compact ? 1 : 1.5,
        ),
      if (section != null)
        MapPolylineStyle.line(
          points: section.points,
          color: MapPolylineStyle.planned,
          casing: MapPolylineStyle.plannedCasing,
          width: MapPolylineStyle.selectedSectionWidth,
          casingWidth: 2,
        ),
      if (_track.hasPath)
        MapPolylineStyle.line(
          points: _track.points,
          color: MapPolylineStyle.recorded,
          casing: MapPolylineStyle.recordedCasing,
        ),
    ];
    final location = widget.currentLocation;
    final current =
        location != null && RoutePreviewGeometry.isUsablePoint(location)
            ? location
            : null;

    return ClipRRect(
      borderRadius: BorderRadius.circular(AppRadii.panel),
      child: Stack(
        children: [
          FlutterMap(
            mapController: _mapController,
            options: MapOptions(
              backgroundColor: scheme.surfaceContainerLow,
              initialCenter: _initialCenter,
              initialZoom: widget.initialZoom,
              interactionOptions: InteractionOptions(
                flags: widget.interactive
                    ? InteractiveFlag.all
                    : InteractiveFlag.none,
              ),
              onMapReady: () {
                _mapReady = true;
                _scheduleFit();
              },
              onMapEvent: compact
                  ? (event) {
                      if (_mapReady && event is MapEventNonRotatedSizeChange) {
                        _scheduleFit();
                      }
                    }
                  : null,
            ),
            children: [
              TileLayer(
                urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                userAgentPackageName: 'com.karipa.app',
                tileProvider: _tiles,
              ),
              if (polylines.isNotEmpty)
                PolylineLayer(polylines: polylines, simplificationTolerance: 0),
              RoutePreviewOverlay(
                landmarks: _route.points.isEmpty ? _track : _route,
                route: _route,
                section: widget.previewSection,
                currentLocation: current,
                compact: compact,
                hasRecenter: widget.interactive && current != null,
              ),
            ],
          ),
          if (widget.interactive && current != null)
            Positioned(
              right: AppSpacing.md,
              top: recenterAtTop ? AppSpacing.md : null,
              bottom: recenterAtTop ? null : AppSpacing.md,
              child: SizedBox.square(
                dimension: AppSizes.touchTarget,
                child: FloatingActionButton.small(
                  heroTag: null,
                  backgroundColor: scheme.surface,
                  foregroundColor: scheme.primary,
                  tooltip: 'Recenter map',
                  onPressed: () => _mapController.move(current, 16),
                  child: const Icon(Icons.my_location),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
