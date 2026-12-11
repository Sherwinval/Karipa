import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';

import '../theme/design_tokens.dart';
import '../widgets/map/route_preview_geometry.dart';
import '../widgets/route_map_widget.dart';

class RoutePreviewScreen extends StatefulWidget {
  const RoutePreviewScreen({
    super.key,
    required this.geometry,
    this.currentLocation,
  });

  final RoutePreviewGeometry geometry;
  final LatLng? currentLocation;

  @override
  State<RoutePreviewScreen> createState() => _RoutePreviewScreenState();
}

class _RoutePreviewScreenState extends State<RoutePreviewScreen> {
  int? _section;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final count = widget.geometry.sections.length;
    final index = _section;
    final previous = index != null && index > 0;
    final next = (index ?? -1) + 1 < count;
    final buttonStyle = IconButton.styleFrom(
      minimumSize: const Size.square(AppSizes.touchTarget),
    );

    return Scaffold(
      appBar: AppBar(
        leading: const CloseButton(),
        title: const Text('Preview route'),
      ),
      body: SafeArea(
        top: false,
        minimum: const EdgeInsets.fromLTRB(
            AppSpacing.md, 0, AppSpacing.md, AppSpacing.sm),
        child: LayoutBuilder(builder: (context, constraints) {
          return Column(
            children: [
              Expanded(
                child: widget.geometry.hasPath
                    ? RouteMapWidget(
                        routePoints: widget.geometry.points,
                        currentLocation: widget.currentLocation,
                        previewGeometry: widget.geometry,
                        previewSection: index,
                      )
                    : const Center(child: Text('Map preview unavailable')),
              ),
              if (count > 0)
                ConstrainedBox(
                  constraints:
                      BoxConstraints(maxHeight: constraints.maxHeight * 0.48),
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.only(top: AppSpacing.sm),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            IconButton.filledTonal(
                              style: buttonStyle,
                              tooltip: 'Previous section',
                              icon: const Icon(Icons.chevron_left),
                              onPressed: previous
                                  ? () => setState(() => _section = index - 1)
                                  : null,
                            ),
                            Expanded(
                              child: Semantics(
                                liveRegion: true,
                                child: Text(
                                  index == null
                                      ? 'Full route'
                                      : 'Section ${index + 1} of $count',
                                  style: theme.textTheme.titleMedium,
                                  textAlign: TextAlign.center,
                                ),
                              ),
                            ),
                            IconButton.filledTonal(
                              style: buttonStyle,
                              tooltip: 'Next section',
                              icon: const Icon(Icons.chevron_right),
                              onPressed: next
                                  ? () => setState(
                                      () => _section = (index ?? -1) + 1)
                                  : null,
                            ),
                          ],
                        ),
                        TextButton.icon(
                          style: TextButton.styleFrom(
                            minimumSize: const Size(48, AppSizes.touchTarget),
                          ),
                          onPressed: index == null
                              ? null
                              : () => setState(() => _section = null),
                          icon: const Icon(Icons.fit_screen_outlined),
                          label: const Text('Full overview'),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          );
        }),
      ),
    );
  }
}
