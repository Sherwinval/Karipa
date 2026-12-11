import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';

import '../models/route_model.dart';
import '../services/unit_preferences.dart';
import '../theme/design_tokens.dart';
import '../widgets/favorite_route_button.dart';
import '../widgets/karipa_button.dart';
import '../widgets/map/route_preview_geometry.dart';
import '../widgets/route_map_widget.dart';
import '../widgets/routes/route_comparison_banner.dart';
import 'route_presentation.dart';
import 'route_preview_screen.dart';

class RouteDetailsScreen extends StatelessWidget {
  final PathRoute route;
  final String activity;
  final Position? currentLocation;
  final String? displayName;
  final RoutePresentation? presentation;

  const RouteDetailsScreen({
    super.key,
    required this.route,
    required this.activity,
    this.currentLocation,
    this.displayName,
    this.presentation,
  });

  @override
  Widget build(BuildContext context) {
    final units = context.watch<UnitPreferences>();
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final selected = presentation ?? RoutePresentations([route]).items.single;
    final title = displayName ?? selected.name;
    final userLatLng = currentLocation != null
        ? LatLng(currentLocation!.latitude, currentLocation!.longitude)
        : null;
    final content = selected.contentFor(units: units);
    final preferenceLimitation = routePreferenceLimitation(route);
    final titleBar =
        routeAppBar(context, title, action: FavoriteRouteButton(route: route));
    // Keep long names readable without consuming the scrolling viewport.
    final titleInContent = titleBar.preferredSize.height >
        (MediaQuery.sizeOf(context).height * 0.25).clamp(56.0, 120.0);
    return Scaffold(
      appBar: titleInContent
          ? routeAppBar(context, 'Route',
              action: FavoriteRouteButton(route: route))
          : titleBar,
      body: SafeArea(
        top: false,
        bottom: false,
        child: LayoutBuilder(builder: (context, constraints) {
          final inset = routePageInset(constraints.maxWidth);
          return SingleChildScrollView(
            key: const PageStorageKey('selected-route-scroll'),
            padding:
                EdgeInsets.fromLTRB(inset, AppSpacing.md, inset, AppSpacing.xl),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (titleInContent) ...[
                    Semantics(
                        header: true,
                        child: Text(title, style: theme.textTheme.titleLarge)),
                    const SizedBox(height: AppSpacing.md),
                  ],
                  SizedBox(
                    height: (MediaQuery.sizeOf(context).height * 0.34)
                        .clamp(180.0, 300.0),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(AppRadii.panel),
                      child: route.coordinates.length >= 2
                          ? RouteMapWidget(
                              routePoints: route.coordinates,
                              currentLocation: userLatLng,
                              initialZoom: 14.2,
                            )
                          : ColoredBox(
                              color: colors.surfaceContainer,
                              child: const Center(
                                  child: Padding(
                                padding: EdgeInsets.all(AppSpacing.lg),
                                child: Text('Map preview unavailable',
                                    textAlign: TextAlign.center),
                              )),
                            ),
                    ),
                  ),
                  if (route.coordinates.length >= 2)
                    Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: TextButton.icon(
                        style: TextButton.styleFrom(
                          minimumSize: const Size(48, AppSizes.touchTarget),
                        ),
                        icon: const Icon(Icons.open_in_full),
                        label: const Text('Preview route'),
                        onPressed: () {
                          Navigator.of(context).push(MaterialPageRoute<void>(
                            builder: (_) => RoutePreviewScreen(
                              geometry: RoutePreviewGeometry(route.coordinates),
                              currentLocation: userLatLng,
                            ),
                          ));
                        },
                      ),
                    ),
                  const SizedBox(height: AppSpacing.lg),
                  if (selected.isRecommended) ...[
                    RouteRecommendationBadge(background: colors.surface),
                    const SizedBox(height: AppSpacing.md),
                  ],
                  // Wrap complete metrics rather than squeezing their text into columns.
                  Wrap(
                      spacing: AppSpacing.xl,
                      runSpacing: AppSpacing.md,
                      children: [
                        _RouteMetric(
                          label: 'Actual distance',
                          value:
                              route.distanceKm.isFinite && route.distanceKm > 0
                                  ? units.formatDistance(route.distanceKm)
                                  : 'Unavailable',
                        ),
                        _RouteMetric(
                          label: 'Est. duration',
                          value: route.durationSeconds > 0
                              ? route.formattedDuration
                              : 'Unavailable',
                        ),
                      ]),
                  const SizedBox(height: AppSpacing.md),
                  Text(routeTargetComparison(route, units, targetFirst: true),
                      style: theme.textTheme.bodyMedium),
                  if (content.reason != null ||
                      content.planningTip != null) ...[
                    if (selected.isRecommended)
                      Divider(
                          height: AppSpacing.lg,
                          thickness: 1,
                          color: KaripaGreenAccent.decorativeEdge(
                              colors.surface, colors.brightness))
                    else
                      const SizedBox(height: AppSpacing.lg),
                    RouteInsightContentView(
                      background: colors.surface,
                      heading: selected.isRecommended
                          ? 'Why this route'
                          : 'About this option',
                      reason: content.reason,
                      planningTip: content.planningTip,
                    ),
                  ],
                  if (preferenceLimitation != null) ...[
                    const SizedBox(height: AppSpacing.sm),
                    Text(preferenceLimitation,
                        style: theme.textTheme.bodySmall),
                  ],
                  const SizedBox(height: AppSpacing.lg),
                  Text('Sidewalks and lighting are not verified.',
                      style: theme.textTheme.bodySmall
                          ?.copyWith(color: colors.onSurfaceVariant)),
                  _SelectedRouteDetails(route: route, displayName: title),
                ]),
          );
        }),
      ),
      bottomNavigationBar: Material(
        color: colors.surface,
        child: SafeArea(
          top: false,
          child: LayoutBuilder(
              builder: (context, constraints) => Padding(
                    padding: EdgeInsets.fromLTRB(
                        routePageInset(constraints.maxWidth),
                        AppSpacing.md,
                        routePageInset(constraints.maxWidth),
                        AppSpacing.lg),
                    child: KaripaButton(
                      label: 'Select Route & Prepare',
                      onPressed: () {
                        Navigator.pushNamed(
                          context,
                          '/ready_to_start',
                          arguments: {
                            'route': route,
                            'activity': activity,
                            'currentLocation': currentLocation,
                          },
                        );
                      },
                    ),
                  )),
        ),
      ),
    );
  }
}

class _RouteMetric extends StatelessWidget {
  const _RouteMetric({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Semantics(
        label: '$label: $value',
        excludeSemantics: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(label,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant)),
            const SizedBox(height: AppSpacing.xs),
            Text(value,
                style: Theme.of(context)
                    .textTheme
                    .headlineSmall
                    ?.copyWith(color: Theme.of(context).colorScheme.primary)),
          ],
        ),
      );
}

class _SelectedRouteDetails extends StatelessWidget {
  const _SelectedRouteDetails({required this.route, required this.displayName});
  final PathRoute route;
  final String displayName;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final roadTypes = switch (route.features['roadTypes']) {
      final List values => values
          .whereType<String>()
          .where((value) => value.trim().isNotEmpty)
          .toSet()
          .toList(),
      _ => <String>[],
    };
    final notes = [route.generationNote]
        .whereType<String>()
        .map((value) => value.trim())
        .where((value) => value.isNotEmpty)
        .toSet();
    return ExpansionTile(
      key: const PageStorageKey('selected-route-details'),
      tilePadding: EdgeInsets.zero,
      expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
      childrenPadding: const EdgeInsets.only(bottom: AppSpacing.md),
      shape: const Border(),
      collapsedShape: const Border(),
      title: Text('Route details', style: theme.textTheme.labelLarge),
      children: [
        if (route.name.trim().isNotEmpty && route.name != displayName)
          Text('Original name: ${route.name}',
              style: theme.textTheme.bodySmall),
        if (route.distanceKm.isFinite &&
            route.distanceKm > 0 &&
            route.targetDistanceKm.isFinite &&
            route.targetDistanceKm > 0)
          Text(
              'Distance deviation: ${((route.distanceKm - route.targetDistanceKm).abs() / route.targetDistanceKm * 100).toStringAsFixed(1)}%',
              style: theme.textTheme.bodySmall),
        if (roadTypes.isNotEmpty)
          Text('Map labels · ${roadTypes.join(', ')}',
              style: theme.textTheme.bodySmall),
        for (final note in notes) ...[
          const SizedBox(height: AppSpacing.sm),
          Text(note, style: theme.textTheme.bodySmall),
        ],
        const SizedBox(height: AppSpacing.sm),
        Text(
            'Map data does not verify sidewalks, cycling infrastructure, elevation, or street lighting. Road labels are not a safety assessment.',
            style: theme.textTheme.bodySmall),
      ],
    );
  }
}
