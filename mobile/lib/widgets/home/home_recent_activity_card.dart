import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../services/unit_preferences.dart';
import '../../theme/design_tokens.dart';
import 'home_activity_icon.dart';
import 'home_panel.dart';

/// Formatted values and the original navigation closure come from HomeScreen.
class HomeRecentActivityCard extends StatelessWidget {
  final String activity;
  final IconData icon;
  final String date;
  final String distance;
  final String duration;
  final String calories;
  final VoidCallback onTap;

  const HomeRecentActivityCard(
      {super.key,
      required this.activity,
      required this.icon,
      required this.date,
      required this.distance,
      required this.duration,
      required this.calories,
      required this.onTap});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final units = context.watch<UnitPreferences>();
    final panel = homePanel(context);
    final activityName = activity.isEmpty
        ? 'Activity'
        : activity[0].toUpperCase() + activity.substring(1).toLowerCase();
    final calorieText = calories == 'Unavailable'
        ? 'Calorie estimate unavailable'
        : 'Est. $calories kcal';
    final muted =
        theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant);
    final metric = theme.textTheme.labelLarge?.copyWith(
      color: scheme.primary,
      fontFeatures: const [FontFeature.tabularFigures()],
    );

    return Semantics(
      button: true,
      label:
          '$activityName, $date, $distance ${units.distanceUnit}, duration $duration, $calorieText',
      child: Material(
        color: panel.color,
        shape: RoundedRectangleBorder(
            borderRadius: panel.borderRadius!, side: panel.border!.top),
        child: InkWell(
          borderRadius: BorderRadius.circular(AppRadii.panel),
          onTap: onTap,
          child: ExcludeSemantics(
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Row(
                children: [
                  HomeActivityIcon(icon: icon, background: panel.color!),
                  const SizedBox(width: AppSpacing.xs),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: AppSpacing.sm,
                          runSpacing: AppSpacing.xs,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(activityName,
                                style: theme.textTheme.titleSmall),
                            Text(date, style: muted),
                          ],
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        Wrap(
                          spacing: AppSpacing.md,
                          runSpacing: AppSpacing.xs,
                          children: [
                            Text('$distance ${units.distanceUnit}',
                                style: metric),
                            Text(duration, style: metric),
                          ],
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        Text(calorieText, style: muted),
                      ],
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Icon(Icons.chevron_right, color: scheme.onSurfaceVariant),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
