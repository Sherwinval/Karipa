import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:provider/provider.dart';

import '../models/route_model.dart';
import '../services/unit_preferences.dart';
import '../theme/design_tokens.dart';
import '../widgets/favorite_route_button.dart';
import '../widgets/route_browsing_card.dart';
import '../widgets/route_map_widget.dart';
import '../widgets/routes/route_comparison_banner.dart';
import 'route_presentation.dart';

class RecommendedRoutesScreen extends StatelessWidget {
  final List<PathRoute> routes;
  final String activity;
  final double targetDistanceKm;
  final Position? currentLocation;

  const RecommendedRoutesScreen({
    super.key,
    required this.routes,
    required this.activity,
    required this.targetDistanceKm,
    this.currentLocation,
  });

  @override
  Widget build(BuildContext context) {
    final units = context.watch<UnitPreferences>();
    final presentations =
        RoutePresentations(routes, targetDistanceKm: targetDistanceKm);
    return Scaffold(
      appBar: routeAppBar(context, 'Recommended Routes'),
      body: SafeArea(
        top: false,
        child: LayoutBuilder(builder: (context, constraints) {
          final inset = routePageInset(constraints.maxWidth);
          return ListView.builder(
            padding:
                EdgeInsets.fromLTRB(inset, AppSpacing.md, inset, AppSpacing.xl),
            itemCount: routes.length + 2,
            itemBuilder: (context, index) {
              if (index == 0) {
                return _RouteSummary(
                  activity: activity,
                  target: targetDistanceKm.isFinite && targetDistanceKm > 0
                      ? units.formatDistance(targetDistanceKm, decimals: 2)
                      : 'Unavailable',
                  routes: routes,
                  presentations: presentations,
                  targetDistanceKm: targetDistanceKm,
                );
              }
              if (index == routes.length + 1) {
                return _RankingDetails(routes: routes);
              }
              final route = routes[index - 1];
              final presentation = presentations.items[index - 1];
              return Padding(
                key: ValueKey(route.id),
                padding: const EdgeInsets.only(bottom: AppSpacing.lg),
                child: _RouteCard(
                  presentation: presentation,
                  units: units,
                  targetDistanceKm: targetDistanceKm,
                  onView: () => Navigator.pushNamed(
                    context,
                    '/route_details',
                    arguments: {
                      'route': route,
                      'activity': activity,
                      'currentLocation': currentLocation,
                      'displayName': presentation.name,
                      'presentation': presentation,
                    },
                  ),
                ),
              );
            },
          );
        }),
      ),
    );
  }
}

class _RouteSummary extends StatelessWidget {
  const _RouteSummary(
      {required this.activity,
      required this.target,
      required this.routes,
      required this.presentations,
      required this.targetDistanceKm});

  final String activity;
  final String target;
  final List<PathRoute> routes;
  final RoutePresentations presentations;
  final double targetDistanceKm;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final recommendation = presentations.recommended;
    final content =
        recommendation?.contentFor(units: context.watch<UnitPreferences>());
    final outsideTolerance =
        routesOutsideTargetTolerance(routes, targetDistanceKm);
    final notices = routes
        .map(routePreferenceLimitation)
        .whereType<String>()
        .where((notice) => notice.isNotEmpty)
        .toSet();
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.lg),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('${routeActivityLabel(activity)} · $target target',
            style: theme.textTheme.titleMedium),
        const SizedBox(height: AppSpacing.xs),
        Text(
            routes.length == 1
                ? '1 route available'
                : '${routes.length} routes available',
            style: theme.textTheme.bodyMedium
                ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
        if (recommendation != null) ...[
          const SizedBox(height: AppSpacing.md),
          RouteComparisonBanner(
              name: recommendation.name,
              insight: content!.reason!,
              planningTip: content.planningTip,
              usesAiComparison: recommendation.route.usesAiComparison),
        ],
        if (presentations.hasRecommendationConflict) ...[
          const SizedBox(height: AppSpacing.md),
          Text('Recommendation unavailable. Compare the routes below.',
              style: theme.textTheme.bodyMedium),
        ],
        if (outsideTolerance) ...[
          const SizedBox(height: AppSpacing.md),
          Text(
              'No routes within your target range. These are the closest available options.',
              style: theme.textTheme.bodyMedium),
        ],
        for (final notice in notices) ...[
          const SizedBox(height: AppSpacing.sm),
          Text(notice, style: theme.textTheme.bodySmall),
        ],
        if (routes.isNotEmpty && routes.first.corridorNotice != null)
          Text(routes.first.corridorNotice!),
        if ((routes.isEmpty ? null : routes.first.suggestedMinDistanceKm) case final double km when km >= 3 && km <= 100)
          TextButton(onPressed: () => Navigator.pop(context, km),
            child: Text('Use ${context.watch<UnitPreferences>().formatDistance(km, decimals: 1)}')),
      ]),
    );
  }
}

class _RankingDetails extends StatelessWidget {
  const _RankingDetails({required this.routes});
  final List<PathRoute> routes;

  @override
  Widget build(BuildContext context) {
    if (routes.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final notes = routes
        .map((route) => route.generationNote?.trim())
        .whereType<String>()
        .where((note) => note.isNotEmpty)
        .toSet()
        .difference(routes
            .map((route) => route.preferenceNotice?.trim())
            .whereType<String>()
            .toSet());
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ExpansionTile(
        key: const PageStorageKey('route-ranking-disclosure'),
        tilePadding: EdgeInsets.zero,
        childrenPadding: const EdgeInsets.only(bottom: AppSpacing.md),
        expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
        shape: const Border(),
        collapsedShape: const Border(),
        title: Text('How routes are ranked', style: theme.textTheme.labelLarge),
        children: [
          for (final bullet
              in routeRankingBullets(routes.first.usesAiComparison))
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.sm),
              child: Text('• $bullet', style: theme.textTheme.bodySmall),
            ),
        ],
      ),
      if (notes.isNotEmpty)
        ExpansionTile(
          tilePadding: EdgeInsets.zero,
          expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
          shape: const Border(),
          collapsedShape: const Border(),
          title: Text('Generation details', style: theme.textTheme.labelLarge),
          children: [
            for (final note in notes)
              Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.md),
                  child: Text(note, style: theme.textTheme.bodySmall))
          ],
        ),
    ]);
  }
}

class _RouteCard extends StatelessWidget {
  const _RouteCard(
      {required this.presentation,
      required this.units,
      required this.targetDistanceKm,
      required this.onView});

  final RoutePresentation presentation;
  PathRoute get route => presentation.route;
  final UnitPreferences units;
  final double targetDistanceKm;
  final VoidCallback onView;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final supportingText = theme.textTheme.bodyMedium
        ?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final insight = presentation.insight;
    return RouteBrowsingCard(
      name: presentation.name,
      compactHeader: true,
      activity: routeActivityLabel(route.activityType),
      activityIcon: routeActivityIcon(route.activityType),
      recommendation: presentation.isRecommended
          ? RouteRecommendationBadge(
              background: theme.colorScheme.surfaceContainerLow)
          : null,
      metrics: routeMetricsLabel(route, units),
      actions: FavoriteRouteButton(route: route),
      onView: onView,
      preview: route.coordinates.length >= 2
          ? Semantics(
              image: true,
              label: 'Map preview for ${presentation.name}',
              child: SizedBox(
                  height: 140,
                  child: RouteMapWidget(
                      routePoints: route.coordinates,
                      interactive: false,
                      initialZoom: 13.8)))
          : Padding(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: Text('Map preview unavailable', style: supportingText)),
      details: [
        if (route.viaPopularCorridor)
          Chip(label: Text('Via Popular Corridor · ${route.corridorCoveragePercent?.round() ?? 0}% coverage')),
        const SizedBox(height: AppSpacing.xs),
        Text(
            routeTargetComparison(route, units,
                requestedTargetKm: targetDistanceKm),
            style: supportingText),
        if (insight != null) ...[
          const SizedBox(height: AppSpacing.sm),
          Text(insight, style: supportingText),
        ],
      ],
    );
  }
}
