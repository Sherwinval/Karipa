import 'package:flutter/material.dart';

import '../../services/route_progress_tracker.dart';
import '../../theme/design_tokens.dart';

class NavigationTopBanner extends StatelessWidget {
  const NavigationTopBanner(
      {super.key, required this.progress, this.compact = false});

  final RouteProgressTracker progress;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final turn = progress.nextTurn;
    final gap = progress.offRouteDistanceMeters;
    final offRoute = gap != null && gap > 35;
    final arriving = progress.remainingMeters <= 30;
    final nearTurn = turn != null && turn.distanceMeters <= 120;
    const directions = [
      'north',
      'northeast',
      'east',
      'southeast',
      'south',
      'southwest',
      'west',
      'northwest',
    ];
    final direction = directions[(progress.bearing / 45).round() % 8];
    final (icon, headline, detail) = switch (true) {
      _ when offRoute => (
          Icons.warning_amber,
          'Away from the planned route',
          'About ${gap.round()} m from the path'
        ),
      _ when arriving => (Icons.sports_score, 'Near route finish', null),
      _ when nearTurn => (
          _turnIcon(turn),
          '${_pathChange(turn)} in about ${turn.distanceMeters.round()} m',
          'Estimated from route shape'
        ),
      _ => (
          Icons.straight,
          'Route heads $direction',
          turn == null
              ? null
              : 'Path bends in about ${turn.distanceMeters.round()} m'
        ),
    };
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final foreground =
        offRoute ? scheme.onErrorContainer : scheme.onPrimaryContainer;
    return Material(
      color: offRoute ? scheme.errorContainer : scheme.primaryContainer,
      borderRadius:
          BorderRadius.circular(compact ? AppRadii.control : AppRadii.panel),
      child: Padding(
        padding: EdgeInsets.symmetric(
            horizontal: AppSpacing.md, vertical: compact ? 6 : AppSpacing.sm),
        child: Row(
          children: [
            Icon(icon,
                color: foreground, size: compact ? AppSizes.compactIcon : 26),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(headline,
                      style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700, color: foreground)),
                  if (detail != null)
                    Text(detail,
                        style: theme.textTheme.bodySmall
                            ?.copyWith(color: foreground)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _pathChange(RouteTurn turn) {
    if (turn.angle.abs() >= 150) return 'Path doubles back';
    return turn.angle > 0 ? 'Path bends right' : 'Path bends left';
  }

  IconData _turnIcon(RouteTurn turn) {
    if (turn.angle.abs() >= 150) return Icons.u_turn_left;
    if (turn.angle.abs() < 55) {
      return turn.angle > 0 ? Icons.turn_slight_right : Icons.turn_slight_left;
    }
    return turn.angle > 0 ? Icons.turn_right : Icons.turn_left;
  }
}
