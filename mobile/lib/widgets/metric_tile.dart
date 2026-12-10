import 'package:flutter/material.dart';
import '../theme/design_tokens.dart';

class MetricTile extends StatelessWidget {
  final String label;
  final String value;
  final String? unit;
  final IconData? icon;
  final bool prominent;
  final bool reserveUnitSpace;

  const MetricTile({
    super.key,
    required this.label,
    required this.value,
    this.unit,
    this.icon,
    this.prominent = false,
    this.reserveUnitSpace = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Semantics(
      label: '$label: $value${unit == null ? '' : ' $unit'}',
      child: ExcludeSemantics(
        child: Container(
          padding: const EdgeInsets.all(AppSpacing.lg),
          decoration: BoxDecoration(
            color: scheme.surfaceContainerLow,
            border: Border.all(color: theme.colorScheme.outlineVariant),
            borderRadius: BorderRadius.circular(AppRadii.panel),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                DecoratedBox(
                  decoration: BoxDecoration(
                      color: scheme.secondary,
                      borderRadius: BorderRadius.circular(AppRadii.control)),
                  child: Padding(
                    padding: const EdgeInsets.all(AppSpacing.sm),
                    child: Icon(icon,
                        size: AppSizes.compactIcon, color: scheme.onSecondary),
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
              ],
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelMedium
                    ?.copyWith(color: scheme.onSurfaceVariant),
              ),
              const SizedBox(height: AppSpacing.sm),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  value,
                  maxLines: 1,
                  style: (prominent
                          ? theme.textTheme.displayMedium
                          : theme.textTheme.headlineSmall)
                      ?.copyWith(
                    color: scheme.primary,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              if (unit != null || reserveUnitSpace) ...[
                const SizedBox(height: AppSpacing.xs),
                Text(
                  unit ?? ' ',
                  maxLines: 1,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: unit != null
                        ? scheme.onSurfaceVariant
                        : Colors.transparent,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
