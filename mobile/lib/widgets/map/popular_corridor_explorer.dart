import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';
import '../../models/popular_corridor_model.dart';
import '../../models/route_model.dart';
import '../../services/api_service.dart';
import '../../services/location_service.dart';
import '../../services/unit_preferences.dart';

class PopularCorridorExplorer extends StatefulWidget {
  const PopularCorridorExplorer(
      {super.key,
      required this.onSelect,
      this.plannedRoute,
      this.load = ApiService.popularCorridors});
  final PathRoute? plannedRoute;
  final Future<PopularCorridorPage> Function(String, String) load;
  final ValueChanged<PopularCorridorModel> onSelect;
  @override
  State<PopularCorridorExplorer> createState() =>
      _PopularCorridorExplorerState();
}

class _PopularCorridorExplorerState extends State<PopularCorridorExplorer> {
  final map = MapController();
  final tiles = NetworkTileProvider(silenceExceptions: true);
  final hits = ValueNotifier<LayerHitResult<String>?>(null);
  bool enabled = false, loading = false, failed = false;
  String filter = 'all';
  Timer? debounce;
  int version = 0;
  PopularCorridorPage? page;
  @override
  void dispose() {
    debounce?.cancel();
    map.dispose();
    hits.dispose();
    super.dispose();
  }

  void schedule() {
    debounce?.cancel();
    final request = ++version;
    debounce = Timer(const Duration(milliseconds: 350), () async {
      if (!mounted || !enabled) return;
      final bounds = map.camera.visibleBounds;
      setState(() {
        loading = true;
        failed = false;
      });
      try {
        final result = await widget.load(
            [bounds.west, bounds.south, bounds.east, bounds.north].join(','),
            filter);
        if (mounted && request == version) {
          setState(() {
            page = result;
            loading = false;
          });
        }
      } catch (_) {
        if (mounted && request == version) {
          setState(() {
            failed = true;
            loading = false;
            page = null;
          });
        }
      }
    });
  }

  Future<void> locate() async {
    final initial = version;
    try {
      final p = await LocationService.getPlanningStartLocation();
      if (mounted && enabled && initial == version && p != null) {
        map.move(LatLng(p.latitude, p.longitude), 13);
        schedule();
      }
    } catch (_) {/* The map remains available for manual exploration. */}
  }

  Future<void> showCorridor(PopularCorridorModel c) async {
    final units = context.read<UnitPreferences>();
    final selected = await showModalBottomSheet<bool>(
        context: context,
        showDragHandle: true,
        builder: (context) => SafeArea(
            child: SingleChildScrollView(
                padding: const EdgeInsets.all(20),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(c.title,
                          style: Theme.of(context).textTheme.titleLarge),
                      Text(
                          '${units.formatDistance(c.approximateLengthKm)} · ${c.activityTypes.join(', ')}'),
                      Text(
                          'At least ${c.uniqueUserCount} community members per shared segment'),
                      const Text(
                          'Starts & ends are hidden — showing shared public paths only'),
                      if (page?.includesDemoData == true)
                        const Align(
                            alignment: Alignment.centerLeft,
                            child: Chip(label: Text('Sample community data'))),
                      FilledButton(
                          onPressed: () => Navigator.pop(context, true),
                          child: const Text('Route Through This Area')),
                    ]))));
    if (mounted && selected == true) widget.onSelect(c);
  }

  @override
  Widget build(BuildContext context) {
    final corridors = page?.corridors ?? [];
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      FilterChip(
          label: const Text('Popular Near Me'),
          selected: enabled,
          onSelected: (v) {
            debounce?.cancel();
            version++;
            setState(() {
              enabled = v;
              page = null;
              loading = v;
              failed = false;
            });
          }),
      if (enabled) ...[
        Wrap(children: [
          for (final item in const {
            'all': 'All',
            'walking': 'Walk',
            'jogging': 'Jog',
            'running': 'Run',
            'cycling': 'Cycle'
          }.entries)
            ChoiceChip(
                label: Text(item.value),
                selected: filter == item.key,
                onSelected: (_) {
                  setState(() => filter = item.key);
                  schedule();
                })
        ]),
        SizedBox(
            height: 240,
            child: FlutterMap(
                mapController: map,
                options: MapOptions(
                    initialCenter: const LatLng(14.245, 121.126),
                    initialZoom: 13,
                    onMapReady: () {
                      schedule();
                      locate();
                    },
                    onPositionChanged: (_, gesture) {
                      if (gesture) schedule();
                    },
                    onTap: (_, point) {
                      final id = hits.value?.hitValues.firstOrNull;
                      for (final c in corridors) {
                        if (c.id == id) {
                          showCorridor(c);
                          break;
                        }
                      }
                    }),
                children: [
                  TileLayer(
                      urlTemplate:
                          'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                      userAgentPackageName: 'com.karipa.app',
                      tileProvider: tiles),
                  PolylineLayer<String>(hitNotifier: hits, polylines: [
                    for (final c in corridors)
                      Polyline(
                          points: c.coordinates,
                          strokeWidth: 7,
                          hitValue: c.id,
                          color: switch (c.intensity) {
                            'high' => Colors.deepOrange,
                            'medium' => Colors.orange,
                            _ => Colors.amber
                          })
                  ]),
                  if (widget.plannedRoute case final route?
                      when route.coordinates.length >= 2)
                    IgnorePointer(
                        child: PolylineLayer(polylines: [
                      Polyline(
                          points: route.coordinates,
                          strokeWidth: 4,
                          color: Theme.of(context).colorScheme.primary)
                    ])),
                  const SimpleAttributionWidget(
                      source: Text('OpenStreetMap contributors')),
                ])),
        if (loading)
          const LinearProgressIndicator()
        else if (failed)
          TextButton(
              onPressed: schedule,
              child: const Text('Could not load corridors · Retry'))
        else if (corridors.isEmpty)
          const Text(
              'Not enough community routes here yet to protect rider privacy')
        else
          for (final c in corridors)
            ListTile(
                title: Text(c.title),
                subtitle: Text('${c.uniqueUserCount} community members'),
                onTap: () => showCorridor(c)),
      ]
    ]);
  }
}
