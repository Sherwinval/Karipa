import 'package:flutter/material.dart';

import '../../services/route_progress_tracker.dart';

class NavigationTopBanner extends StatelessWidget {
  const NavigationTopBanner({super.key, required this.progress});

  final RouteProgressTracker progress;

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
          'Off route • Head back toward path',
          '${gap.round()} m back to route'
        ),
      _ when arriving => (Icons.sports_score, 'Arriving at Finish', null),
      _ when nearTurn => (
          _turnIcon(turn),
          '${turn.instruction} in ${turn.distanceMeters.round()} m',
          null
        ),
      _ => (
          Icons.straight,
          '${gap == null ? 'Head' : 'Continue'} $direction',
          turn == null ? null : 'Next turn in ${turn.distanceMeters.round()} m'
        ),
    };
    return Material(
      color: offRoute ? const Color(0xFF84421F) : const Color(0xFF0B5E42),
      borderRadius: BorderRadius.circular(16),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(
          children: [
            Icon(icon, color: Colors.white, size: 32),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(headline,
                      style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          color: Colors.white)),
                  if (detail != null)
                    Text(detail, style: const TextStyle(color: Colors.white)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  IconData _turnIcon(RouteTurn turn) {
    if (turn.angle.abs() >= 150) return Icons.u_turn_left;
    if (turn.angle.abs() < 55) {
      return turn.angle > 0 ? Icons.turn_slight_right : Icons.turn_slight_left;
    }
    return turn.angle > 0 ? Icons.turn_right : Icons.turn_left;
  }
}
