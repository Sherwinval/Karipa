import 'package:flutter/material.dart';

import '../theme/design_tokens.dart';
import 'green_accent_icon.dart';

String activityDisplayName(String type) {
  if (type.isEmpty) return 'Activity';
  return type[0].toUpperCase() + type.substring(1).toLowerCase();
}

IconData activityGlyph(String type) => switch (type.toLowerCase()) {
      'walking' => Icons.directions_walk,
      'jogging' => Icons.directions_run_outlined,
      'running' => Icons.directions_run,
      'cycling' => Icons.directions_bike,
      _ => Icons.directions_outlined,
    };

class ActivityFeedEntry extends StatelessWidget {
  const ActivityFeedEntry({
    super.key,
    required this.icon,
    required this.narration,
    required this.header,
    required this.onTap,
    this.footer,
  });

  final IconData icon;
  final String narration;
  final Widget header;
  final VoidCallback onTap;
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final accent =
        KaripaGreenAccent.supportingIcon(colors.surface, theme.brightness);
    return Semantics(
      button: true,
      label: narration,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppRadii.control),
        child: ExcludeSemantics(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
            child: Column(
              children: [
                Row(
                  children: [
                    GreenAccentIcon(
                      icon: icon,
                      accent: accent,
                      size: AppSizes.icon + AppSpacing.md,
                      glyphSize: AppSizes.compactIcon,
                    ),
                    const SizedBox(width: AppSpacing.md),
                    Expanded(child: header),
                    const SizedBox(width: AppSpacing.sm),
                    Icon(Icons.chevron_right,
                        color: colors.onSurfaceVariant,
                        size: AppSizes.compactIcon),
                  ],
                ),
                if (footer case final metrics?) ...[
                  const SizedBox(height: AppSpacing.sm),
                  metrics,
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
