import 'package:flutter/material.dart';

import '../../theme/design_tokens.dart';
import '../activity_feed_entry.dart';

class HomeRecentActivityRow extends StatelessWidget {
  const HomeRecentActivityRow({
    super.key,
    required this.activity,
    required this.date,
    required this.distance,
    required this.duration,
    required this.onTap,
  });

  final String activity;
  final String date;
  final String distance;
  final String duration;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final name = activityDisplayName(activity);
    final muted =
        theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant);
    final metric = theme.textTheme.titleSmall?.copyWith(
      color: colors.onSurface,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return ActivityFeedEntry(
      icon: activityGlyph(activity),
      narration: '$name, $date, distance $distance, active time $duration',
      onTap: onTap,
      header: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(name,
                  style: theme.textTheme.titleSmall?.copyWith(
                      color: colors.onSurface, fontWeight: FontWeight.w600)),
              Text(date, style: muted),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Wrap(
            spacing: AppSpacing.lg,
            runSpacing: AppSpacing.xs,
            children: [
              Text(distance,
                  style: metric?.copyWith(fontWeight: FontWeight.w800)),
              Text(duration, style: metric),
            ],
          ),
        ],
      ),
    );
  }
}
