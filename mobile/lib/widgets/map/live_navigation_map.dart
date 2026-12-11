import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../../services/route_progress_tracker.dart';
import '../../theme/map_polyline_style.dart';
import 'navigation_camera.dart';
import 'navigation_map_controls.dart';
import 'navigation_puck_marker.dart';
import 'navigation_top_banner.dart';
import 'upcoming_turn_arrow_marker.dart';

class LiveNavigationMap extends StatefulWidget {
  const LiveNavigationMap({
    super.key,
    required this.route,
    required this.track,
    required this.location,
    required this.heading,
    required this.accuracy,
    required this.progress,
  });

  final List<LatLng> route;
  final List<LatLng> track;
  final LatLng? location;
  final double? heading;
  final double? accuracy;
  final RouteProgressTracker? progress;

  @override
  State<LiveNavigationMap> createState() => _LiveNavigationMapState();
}

class _LiveNavigationMapState extends State<LiveNavigationMap>
    with SingleTickerProviderStateMixin {
  final _controller = MapController();
  late final _camera = NavigationCamera(this, _controller);
  final _rotation = ValueNotifier(0.0);
  bool _ready = false;

  double get _heading => widget.heading ?? widget.progress?.bearing ?? 0;
  LatLng? get _followPoint => widget.location ?? widget.route.firstOrNull;

  void _follow() {
    final point = _followPoint;
    if (!_ready || point == null) return;
    _camera.follow(point, _heading,
        animate: !MediaQuery.disableAnimationsOf(context));
  }

  @override
  void didUpdateWidget(covariant LiveNavigationMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.location != widget.location ||
        oldWidget.heading != widget.heading) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _follow();
      });
    }
  }

  void _event(MapEvent event) {
    if (_camera.handleEvent(event)) setState(() {});
    _rotation.value = event.camera.rotation;
  }

  List<Polyline> _lines() {
    final progress = widget.progress;
    final completed = progress?.completed ?? widget.track;
    final remaining = progress?.remaining ?? widget.route;
    return [
      if (completed.length > 1)
        MapPolylineStyle.line(
          points: completed,
          color: progress == null
              ? MapPolylineStyle.recorded
              : const Color(0x8C94A3B8),
          casing: progress == null
              ? MapPolylineStyle.recordedCasing
              : Colors.transparent,
        ),
      if (remaining.length > 1)
        MapPolylineStyle.line(
          points: remaining,
          color: const Color(0xF23B00ED),
          casing: MapPolylineStyle.recordedCasing,
          width: 3.6,
        ),
    ];
  }

  Widget _markers(BuildContext context) {
    final map = MapCamera.of(context);
    final point = widget.location;
    final turn = widget.progress?.mapTurn;
    final gap = widget.progress?.offRouteDistanceMeters;
    double halo = 16;
    final accuracy = widget.accuracy;
    if (point != null && accuracy != null && accuracy.isFinite) {
      final rim = const Distance().offset(point, accuracy, 90);
      halo = (2 *
              (map.latLngToScreenOffset(rim) - map.latLngToScreenOffset(point))
                  .distance)
          .clamp(16.0, 64.0);
    }
    return MarkerLayer(markers: [
      if (turn != null && (gap == null || gap <= 35) && !_camera.overview)
        Marker(
          point: turn.point,
          width: 52,
          height: 32,
          child: UpcomingTurnArrowMarker(bearing: turn.bearing),
        ),
      if (point != null)
        Marker(
          point: point,
          width: 66,
          height: 66,
          rotate: true,
          child: NavigationPuckMarker(
            heading: _heading,
            mapRotation: map.rotation,
            haloDiameter: halo,
          ),
        ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final progress = widget.progress;
    return LayoutBuilder(builder: (context, constraints) {
      return Stack(
        fit: StackFit.expand,
        children: [
          FlutterMap(
            mapController: _controller,
            options: MapOptions(
              initialCenter: _followPoint ?? const LatLng(14.5995, 120.9842),
              initialZoom: NavigationCamera.zoom,
              backgroundColor:
                  Theme.of(context).colorScheme.surfaceContainerLow,
              onMapEvent: _event,
              onMapReady: () {
                _ready = true;
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted) _follow();
                });
              },
            ),
            children: [
              TileLayer(
                urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                userAgentPackageName: 'com.karipa.app',
              ),
              PolylineLayer(polylines: _lines()),
              Builder(builder: _markers),
            ],
          ),
          if (progress != null)
            Positioned(
              top: 6,
              left: 16,
              right: 16,
              child: NavigationTopBanner(progress: progress),
            ),
          ValueListenableBuilder(
            valueListenable: _rotation,
            builder: (_, rotation, __) => NavigationMapControls(
              mapRotation: rotation,
              headingUp: _camera.headingUp,
              showRecenter: !_camera.following,
              overview: _camera.overview,
              compact: constraints.maxHeight < 200,
              onCompass: () {
                setState(_camera.toggleCompass);
                _follow();
                if (_followPoint == null) _controller.rotate(0);
              },
              onOverview: widget.route.length < 2
                  ? null
                  : () {
                      if (_camera.overview) {
                        _recenter();
                      } else {
                        setState(() => _camera.showOverview(
                            widget.route, constraints.biggest));
                      }
                    },
              onRecenter: _recenter,
            ),
          ),
        ],
      );
    });
  }

  void _recenter() {
    setState(_camera.resume);
    _follow();
  }

  @override
  void dispose() {
    _camera.dispose();
    _controller.dispose();
    _rotation.dispose();
    super.dispose();
  }
}
