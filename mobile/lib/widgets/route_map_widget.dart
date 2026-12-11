import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart' as geo;
import '../theme/design_tokens.dart';
import '../theme/map_polyline_style.dart';
import '../services/route_progress_tracker.dart';
import 'map/live_navigation_map.dart';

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

  const RouteMapWidget({
    super.key,
    required this.routePoints,
    this.trackedPoints,
    this.currentLocation,
    this.interactive = true,
    this.initialZoom = 14.5,
    this.navigating = false,
    this.navigationHeading,
    this.navigationAccuracy,
    this.progress,
  });

  @override
  State<RouteMapWidget> createState() => _RouteMapWidgetState();
}

class _RouteMapWidgetState extends State<RouteMapWidget> {
  final MapController _mapController = MapController();
  bool _mapReady = false;

  geo.LatLng get _initialCenter {
    if (widget.routePoints.isNotEmpty) return widget.routePoints.first;
    if (widget.currentLocation != null) return widget.currentLocation!;
    if (widget.trackedPoints?.isNotEmpty ?? false) {
      return widget.trackedPoints!.first;
    }
    return const geo.LatLng(14.5995, 120.9842);
  }

  void _fitRoute() {
    if (!_mapReady) return;
    final points = [...widget.routePoints, ...?widget.trackedPoints];
    if (points.length < 2) return;

    _mapController.fitCamera(
      CameraFit.bounds(
        bounds: LatLngBounds.fromPoints(points),
        padding: MapPolylineStyle.boundsPadding,
      ),
    );
  }

  @override
  void didUpdateWidget(covariant RouteMapWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.navigating || oldWidget.navigating) return;
    if (widget.currentLocation != null &&
        oldWidget.currentLocation != widget.currentLocation) {
      _mapController.move(widget.currentLocation!, _mapController.camera.zoom);
    } else if (oldWidget.routePoints != widget.routePoints ||
        (!widget.interactive &&
            oldWidget.trackedPoints != widget.trackedPoints)) {
      _fitRoute();
    }
  }

  List<Marker> _buildMarkers() {
    final markers = <Marker>[];
    final landmarkPoints = widget.routePoints.isNotEmpty
        ? widget.routePoints
        : widget.trackedPoints ?? const <geo.LatLng>[];
    if (landmarkPoints.isNotEmpty) {
      markers.add(Marker(
        point: landmarkPoints.first,
        width: 24,
        height: 24,
        // Opposite anchors keep both landmarks visible on closed loops.
        alignment: Alignment.centerLeft,
        rotate: true,
        child: Semantics(
          label: 'Start',
          child: _markerIcon(
            Icons.trip_origin,
            fill: MapPolylineStyle.recorded,
            edge: MapPolylineStyle.recordedCasing,
            iconSize: 12,
          ),
        ),
      ));
    }
    if (landmarkPoints.length > 1) {
      markers.add(Marker(
        point: landmarkPoints.last,
        width: 24,
        height: 24,
        alignment: Alignment.centerRight,
        rotate: true,
        child: Semantics(
          label: 'Finish',
          child: _markerIcon(
            Icons.flag,
            fill: MapPolylineStyle.planned,
            edge: MapPolylineStyle.plannedCasing,
            iconSize: 12,
          ),
        ),
      ));
    }
    if (widget.currentLocation != null) {
      markers.add(Marker(
        point: widget.currentLocation!,
        width: 28,
        height: 28,
        child: Semantics(
          label: 'Current location',
          child: _markerIcon(
            Icons.my_location,
            fill: MapPolylineStyle.plannedCasing,
            edge: MapPolylineStyle.planned,
            iconSize: 14,
          ),
        ),
      ));
    }
    return markers;
  }

  Widget _markerIcon(
    IconData icon, {
    required Color fill,
    required Color edge,
    required double iconSize,
  }) =>
      Container(
        decoration: BoxDecoration(
          color: fill,
          shape: BoxShape.circle,
          border: Border.all(color: edge, width: 2),
        ),
        child: Icon(icon, color: edge, size: iconSize),
      );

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
        ),
      );
    }
    final scheme = Theme.of(context).colorScheme;

    final polylines = <Polyline>[];
    if (widget.routePoints.length > 1) {
      polylines.add(MapPolylineStyle.line(
        points: widget.routePoints,
        color: MapPolylineStyle.planned,
        casing: MapPolylineStyle.plannedCasing,
      ));
    }
    if (widget.trackedPoints != null && widget.trackedPoints!.length > 1) {
      polylines.add(MapPolylineStyle.line(
        points: widget.trackedPoints!,
        color: MapPolylineStyle.recorded,
        casing: MapPolylineStyle.recordedCasing,
      ));
    }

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
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted) _fitRoute();
                });
              },
            ),
            children: [
              TileLayer(
                urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                userAgentPackageName: 'com.karipa.app',
              ),
              if (polylines.isNotEmpty) PolylineLayer(polylines: polylines),
              MarkerLayer(markers: _buildMarkers()),
            ],
          ),
          if (widget.interactive && widget.currentLocation != null)
            Positioned(
              right: AppSpacing.md,
              bottom: AppSpacing.md,
              child: FloatingActionButton.small(
                heroTag: 'recenter_map',
                backgroundColor: scheme.surface,
                foregroundColor: scheme.primary,
                tooltip: 'Recenter map',
                onPressed: () => _mapController.move(
                  widget.currentLocation!,
                  16,
                ),
                child: const Icon(Icons.my_location),
              ),
            ),
        ],
      ),
    );
  }
}
