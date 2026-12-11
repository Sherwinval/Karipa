import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../models/route_model.dart';
import '../services/unit_preferences.dart';
import '../theme/design_tokens.dart';

String routeActivityLabel(String activity) => activity.isEmpty
    ? 'Activity'
    : '${activity[0].toUpperCase()}${activity.substring(1).toLowerCase()}';

IconData routeActivityIcon(String activity) => switch (activity.toLowerCase()) {
      'walking' => Icons.directions_walk,
      'cycling' => Icons.directions_bike,
      _ => Icons.directions_run,
    };

String routeMetricsLabel(PathRoute route, UnitPreferences units) {
  final distance = route.distanceKm.isFinite && route.distanceKm > 0
      ? units.formatDistance(route.distanceKm)
      : 'Distance unavailable';
  final time = route.durationSeconds > 0
      ? 'Est. ${route.formattedDuration}'
      : 'Time estimate unavailable';
  return '$distance · $time';
}

String? routeShapeLabel(PathRoute route) {
  if (route.features['isClosedLoop'] == true ||
      route.features['isLoop'] == true) {
    return 'Loop';
  }
  // A false loop flag alone can also mean unknown shape.
  final name = route.name.trim().toLowerCase();
  if (route.features['isLoop'] == false &&
      (name.startsWith('valhalla generated out-and-back') ||
          name == 'out-and-back route' ||
          name == 'exact-distance out-and-back')) {
    return 'Out-and-back';
  }
  return null;
}

bool _hasCustomRouteName(PathRoute route) {
  final name = route.name.trim().toLowerCase();
  return name.isNotEmpty &&
      !const {
        'valhalla route',
        'ors route',
        'generated route',
        'loop route',
        'out-and-back route',
        'preference-costed loop',
        'exact-distance out-and-back'
      }.contains(name) &&
      !name.startsWith('valhalla generated ') &&
      !name.startsWith('ors generated ');
}

String routeDisplayName(PathRoute route, {int? displayNumber}) {
  if (_hasCustomRouteName(route)) return route.name.trim();
  // Rank is already saved by PathRoute.toJson, so the name survives favorites
  // and is independent of live location, rebuilds, and saved-list order.
  final number = route.rank > 0 ? route.rank : displayNumber ?? 1;
  final shape = routeShapeLabel(route);
  return '${shape == null ? '' : '$shape '}Route $number';
}

/// Ratios are measured by routing, not inferred from AI explanations.
double? _repeatedSectionsRatio(PathRoute route) {
  final values = [
    route.features['retraceRatio'],
    // Non-loop candidates can carry a normalized zero rather than a measurement.
    if (route.features['isLoop'] == true) route.features['backtrackingRatio'],
  ]
      .whereType<num>()
      .where((value) => value.isFinite && value >= 0 && value <= 1);
  return values.isEmpty
      ? null
      : values.reduce((a, b) => a > b ? a : b).toDouble();
}

String? routeTradeoff(PathRoute route) {
  final repeated = _repeatedSectionsRatio(route);
  if (repeated != null && repeated > 0.04) return 'Some repeated sections';
  if (route.features['isClosedLoop'] == false) {
    return 'Does not form a closed loop';
  }
  return null;
}

class RouteInsightContent {
  const RouteInsightContent({this.reason, this.planningTip});
  final String? reason;
  final String? planningTip;
}

class _RouteEvidence {
  const _RouteEvidence(
      {required this.targetKm,
      required this.candidateCount,
      required this.closest,
      required this.closestCount,
      required this.cleanerLoop,
      required this.hasLongerAlternative,
      required this.hasCloserAlternative,
      required this.outsideTolerance});

  final double targetKm;
  final int candidateCount;
  final bool closest;
  final int closestCount;
  final bool cleanerLoop;
  final bool hasLongerAlternative;
  final bool hasCloserAlternative;
  final bool outsideTolerance;
}

class RoutePresentation {
  const RoutePresentation._(
      {required this.route,
      required this.name,
      required this.isRecommended,
      required _RouteEvidence evidence})
      : _evidence = evidence;

  final PathRoute route;
  final String name;
  final bool isRecommended;
  final _RouteEvidence _evidence;

  /// A single measured fact for cards, rather than the full comparison.
  String? get insight => _routeCardFact(route);
  String? get recommendationReason =>
      isRecommended ? contentFor().reason : null;

  /// Format at render time so a unit change also updates a navigation snapshot.
  RouteInsightContent contentFor({UnitPreferences? units}) =>
      RouteInsightContent(
        reason: _routeReason(route, _evidence,
            recommended: isRecommended, units: units),
        planningTip: _routePlanningTip(route, _evidence, units: units),
      );
}

/// Resolves display facts without changing the supplied route order or winner.
class RoutePresentations {
  RoutePresentations(List<PathRoute> routes, {double? targetDistanceKm}) {
    final flagged = routes.where((route) => route.isTopRecommendation).toList();
    final winner = flagged.length == 1 ? flagged.single : null;
    hasRecommendationConflict = flagged.length > 1 ||
        (winner != null &&
            routes.any((route) =>
                route.rawJson['rank'] is num &&
                (identical(route, winner)
                    ? route.rank != 1
                    : route.rank == 1)));
    final names = routes.map(routeDisplayName).toList();
    final used = <String>{};
    items = List.unmodifiable(List.generate(routes.length, (index) {
      final route = routes[index];
      var name = names[index];
      if (!used.add(name.toLowerCase())) {
        var suffix = index + 1;
        final shape = routeShapeLabel(route);
        final base = _hasCustomRouteName(route)
            ? name
            : '${shape == null ? '' : '$shape '}Route';
        do {
          name = '$base ${suffix++}';
        } while (used.contains(name.toLowerCase()) || names.contains(name));
        used.add(name.toLowerCase());
      }
      final recommended =
          !hasRecommendationConflict && identical(route, winner);
      final target = targetDistanceKm ?? route.targetDistanceKm;
      final canCompare = target.isFinite &&
          target > 0 &&
          routes.every(
              (other) => other.distanceKm.isFinite && other.distanceKm > 0);
      final deviation = (route.distanceKm - target).abs();
      final closest = recommended &&
          routes.length > 1 &&
          canCompare &&
          routes.every(
              (other) => (other.distanceKm - target).abs() + 1e-9 >= deviation);
      final closestCount = closest
          ? routes
              .where((other) =>
                  ((other.distanceKm - target).abs() - deviation).abs() < 1e-9)
              .length
          : 0;
      final otherLoops = routes.where((other) =>
          !identical(route, other) && other.features['isClosedLoop'] == true);
      final repetition = _repeatedSectionsRatio(route);
      final cleanerLoop = recommended &&
          route.features['isClosedLoop'] == true &&
          repetition != null &&
          otherLoops.isNotEmpty &&
          otherLoops.every((other) {
            final otherRepetition = _repeatedSectionsRatio(other);
            return otherRepetition != null && otherRepetition > repetition;
          });
      return RoutePresentation._(
          route: route,
          name: name,
          isRecommended: recommended,
          evidence: _RouteEvidence(
              targetKm: target,
              candidateCount: routes.length,
              closest: closest,
              closestCount: closestCount,
              cleanerLoop: cleanerLoop,
              hasLongerAlternative: routes.any((other) =>
                  !identical(route, other) &&
                  other.distanceKm.isFinite &&
                  other.distanceKm > route.distanceKm),
              hasCloserAlternative: _hasDistance(route) &&
                  target.isFinite &&
                  target > 0 &&
                  routes.any((other) =>
                      !identical(route, other) &&
                      _hasDistance(other) &&
                      (other.distanceKm - target).abs() + 1e-9 < deviation),
              outsideTolerance: routesOutsideTargetTolerance(routes, target)));
    }));
  }

  late final List<RoutePresentation> items;
  late final bool hasRecommendationConflict;
  RoutePresentation? get recommended =>
      items.where((item) => item.isRecommended).firstOrNull;
}

bool _hasDistance(PathRoute route) =>
    route.distanceKm.isFinite && route.distanceKm > 0;
bool _hasTarget(_RouteEvidence evidence) =>
    evidence.targetKm.isFinite && evidence.targetKm > 0;

String _distance(double km, UnitPreferences? units, {bool deviation = false}) {
  final value = units?.distanceFromKm(km) ?? km;
  final unit = units?.distanceUnit ?? 'km';
  if (deviation && value.toStringAsFixed(2) == '0.00') {
    return 'less than 0.01 $unit';
  }
  return '${value.toStringAsFixed(2)} $unit';
}

String _distanceConsequence(
    PathRoute route, _RouteEvidence evidence, UnitPreferences? units) {
  final target = _distance(evidence.targetKm, units);
  final delta = route.distanceKm - evidence.targetKm;
  if (delta == 0) {
    return 'matches the requested $target distance in the supplied measurements';
  }
  final difference = _distance(delta.abs(), units, deviation: true);
  return delta < 0
      ? 'finishes $difference short of the requested $target'
      : 'finishes $difference beyond the requested $target';
}

String? _routeCardFact(PathRoute route) {
  final ratio = _repeatedSectionsRatio(route);
  if (ratio != null) {
    if (ratio == 0) return 'No repeated sections measured';
    final percent = ratio * 100;
    return percent < 1
        ? 'Less than 1% of this route repeats'
        : 'About ${percent.round()}% of this route repeats';
  }
  if (route.features['isClosedLoop'] == false) {
    return 'Does not form a closed loop';
  }
  return null;
}

String? _routeReason(PathRoute route, _RouteEvidence evidence,
    {required bool recommended, UnitPreferences? units}) {
  final canDescribeDistance = _hasDistance(route) && _hasTarget(evidence);
  if (canDescribeDistance) {
    final consequence = _distanceConsequence(route, evidence, units);
    if (!recommended) {
      final ratio = _repeatedSectionsRatio(route);
      if (ratio != null && ratio > 0.04) {
        return 'This option $consequence, with about ${(ratio * 100).round()}% of its length passing over repeated ground.';
      }
      if (route.features['isClosedLoop'] == true) {
        return 'This option $consequence, and returns to the same starting point in a measured closed loop.';
      }
      return 'This option $consequence.';
    }
    if (evidence.closest) {
      final count = switch (evidence.candidateCount) {
        2 => 'two',
        3 => 'three',
        4 => 'four',
        5 => 'five',
        _ => '${evidence.candidateCount}'
      };
      final lead = evidence.closestCount > 1
          ? 'One of the closest to your target among the $count available options'
          : 'Closest to your target among the $count available options';
      return '$lead, this route $consequence.';
    }
    if (evidence.cleanerLoop) {
      return 'This loop has less repeated ground than the other measured loop options, and $consequence.';
    }
    if (evidence.candidateCount == 1) {
      return 'The only route returned for this request $consequence; there are no alternative routes available for comparison.';
    }
    return evidence.hasCloserAlternative
        ? 'This recommendation $consequence, although some alternatives are closer; its preference advantage is not verified.'
        : 'This recommendation $consequence; missing distances prevent a complete comparison with the other available options.';
  }
  if (!recommended) return _routeCardFact(route);
  if (_hasDistance(route)) {
    return 'Recommended at ${_distance(route.distanceKm, units)}, but no target distance was supplied and a preference advantage cannot be verified for this option.';
  }
  return 'Marked as recommended, but its distance and preference advantages cannot be verified; review the map before selecting this route.';
}

String? _routePlanningTip(PathRoute route, _RouteEvidence evidence,
    {UnitPreferences? units}) {
  if (evidence.outsideTolerance) {
    return evidence.candidateCount > 1
        ? 'Open the alternatives and compare their target differences before choosing your route.'
        : 'Check the distance difference carefully before preparing this route for your session.';
  }
  if (_hasDistance(route) && _hasTarget(evidence)) {
    final delta = route.distanceKm - evidence.targetKm;
    if (delta < 0) {
      final target = _distance(evidence.targetKm, units);
      return evidence.hasLongerAlternative
          ? 'For the full $target target, compare the longer alternatives before selecting your route.'
          : 'Need the full $target? Revisit route planning before selecting this shorter option.';
    }
    if (delta > 0) {
      return 'Allow for ${_distance(delta, units, deviation: true)} of extra distance when planning this session.';
    }
  }
  final ratio = _repeatedSectionsRatio(route);
  if (ratio != null && ratio > 0.04) {
    return 'You’ll revisit part of this route; check the map before preparing your session.';
  }
  return null;
}

String? routePreferenceLimitation(PathRoute route) {
  final notice = route.preferenceNotice?.trim();
  if (notice == null || notice.isEmpty) return null;
  return notice
      .replaceAll(
          'These requests could not be verified from available routing data: ',
          'Not verified: ')
      .replaceAll(
          'Additional notes could not be interpreted; selected route switches were used.',
          'Extra notes could not be interpreted; selected preferences were used.');
}

List<String> routeRankingBullets(bool usesAi) => usesAi
    ? const [
        'AI compares selected preferences and notes, then distance and route shape.',
        'Requested loops precede non-loop alternatives.',
        'Routing preferences do not verify route conditions.',
      ]
    : const [
        'Without AI, distance fit and available preference data determine order.',
        'Requested loops come first; repeated loop sections reduce suitability.',
        'Routing preferences do not verify route conditions.',
      ];

bool routesOutsideTargetTolerance(List<PathRoute> routes, double targetKm) =>
    routes.isNotEmpty &&
    targetKm.isFinite &&
    targetKm > 0 &&
    routes.every((route) {
      final tolerance = route.maximumDistanceDeviationKm;
      return tolerance != null &&
          tolerance.isFinite &&
          tolerance >= 0 &&
          route.closeCandidateAvailable != true &&
          route.distanceKm.isFinite &&
          route.distanceKm > 0 &&
          (route.distanceKm - targetKm).abs() > tolerance;
    });

String routeTargetComparison(
  PathRoute route,
  UnitPreferences units, {
  double? requestedTargetKm,
  bool targetFirst = false,
}) {
  final targetKm = requestedTargetKm ?? route.targetDistanceKm;
  if (!targetKm.isFinite || targetKm <= 0) {
    return 'Requested target unavailable';
  }
  if (!route.distanceKm.isFinite || route.distanceKm <= 0) {
    return targetFirst
        ? 'Target ${units.formatDistance(targetKm)} · Distance unavailable'
        : 'Target comparison unavailable';
  }

  final target = units.formatDistance(targetKm);
  final deltaKm = route.distanceKm - targetKm;
  if (deltaKm == 0) return 'Matches your $target target';

  final deviationKm = deltaKm.abs();
  final deviation =
      units.distanceFromKm(deviationKm).toStringAsFixed(2) == '0.00'
          ? 'less than 0.01 ${units.distanceUnit}'
          : units.formatDistance(deviationKm);
  if (targetFirst) {
    return 'Target $target · $deviation ${deltaKm > 0 ? 'longer' : 'shorter'}';
  }
  final comparison = '${deviation[0].toUpperCase()}${deviation.substring(1)}';
  return '$comparison ${deltaKm > 0 ? 'longer' : 'shorter'} than target';
}

class RouteRecommendationBadge extends StatelessWidget {
  const RouteRecommendationBadge({super.key, required this.background});

  final Color background;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final accent =
        KaripaGreenAccent.recommendation(background, scheme.brightness);
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: accent.surface,
          borderRadius: BorderRadius.circular(AppRadii.control),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.sm, vertical: AppSpacing.xs),
          child: Text('Recommended',
              style: theme.textTheme.labelMedium
                  ?.copyWith(color: accent.foreground)),
        ),
      ),
    );
  }
}

double routePageInset(double width) => math.max(
      AppSpacing.pageMargin(width),
      (width - AppSizes.contentMaxWidth) / 2,
    );

AppBar routeAppBar(BuildContext context, String title,
    {Widget? action, Color? backgroundColor}) {
  final theme = Theme.of(context);
  final titleStyle =
      theme.appBarTheme.titleTextStyle ?? theme.textTheme.titleLarge;
  final textScaler = MediaQuery.textScalerOf(context);
  final titleSpacing =
      textScaler.scale(16) > 22 ? AppSpacing.xs : AppSpacing.lg;
  final actionWidth =
      action == null ? 0.0 : AppSizes.touchTarget + AppSpacing.sm;
  final availableWidth = MediaQuery.sizeOf(context).width -
      MediaQuery.paddingOf(context).horizontal -
      AppSizes.buttonHeight -
      actionWidth -
      2 * titleSpacing;
  final titleLayout = TextPainter(
    text: TextSpan(text: title, style: titleStyle),
    textScaler: textScaler,
    textDirection: Directionality.of(context),
  )..layout(maxWidth: math.max(1, availableWidth));
  final toolbarHeight = math.max(
    AppSizes.buttonHeight,
    titleLayout.height + 2 * AppSpacing.xs,
  );
  titleLayout.dispose();

  return AppBar(
    backgroundColor: backgroundColor,
    surfaceTintColor: backgroundColor,
    toolbarHeight: toolbarHeight,
    titleSpacing: titleSpacing,
    title: Text(title, softWrap: true, overflow: TextOverflow.visible),
    actionsPadding: const EdgeInsetsDirectional.only(end: AppSpacing.sm),
    actions: action == null
        ? null
        : [SizedBox.square(dimension: AppSizes.touchTarget, child: action)],
  );
}
