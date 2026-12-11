import 'package:flutter/material.dart';
import '../../theme/design_tokens.dart';
import '../green_accent_icon.dart';

class ActivityReviewMetrics extends StatelessWidget {
  const ActivityReviewMetrics({super.key, required this.metrics});

  final List<ActivityReviewMetric> metrics;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final scaler = MediaQuery.textScalerOf(context);
        final cardWidth = (constraints.maxWidth - AppSpacing.md) / 2;
        final twoColumns = scaler.scale(16) <= 20 &&
            cardWidth >= 124 &&
            metrics.every((metric) {
              final painter = TextPainter(
                text: TextSpan(
                    text: metric.value, style: metric.valueStyle(context)),
                textScaler: scaler,
                textDirection: Directionality.of(context),
              )..layout();
              final fits = painter.width <= cardWidth - 2 * AppSpacing.md;
              painter.dispose();
              return fits;
            });

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: AppSpacing.md,
          children: [
            if (twoColumns)
              for (var i = 0; i < metrics.length; i += 2)
                IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: AppSpacing.md,
                    children: [
                      for (final metric in [metrics[i], metrics[i + 1]])
                        Expanded(
                          child: metric.buildCard(
                            context,
                            paired: true,
                            reserveUnitSpace: metrics[i].unit != null ||
                                metrics[i + 1].unit != null,
                          ),
                        ),
                    ],
                  ),
                )
            else
              for (final metric in metrics) metric.buildCard(context),
          ],
        );
      },
    );
  }
}

class ActivityReviewMetric {
  const ActivityReviewMetric({
    required this.label,
    required this.value,
    required this.icon,
    this.unit,
  });

  final String label;
  final String value;
  final IconData icon;
  final String? unit;

  TextStyle? valueStyle(BuildContext context) {
    final theme = Theme.of(context);
    final text = theme.textTheme;
    return (value == 'Unavailable' ? text.titleMedium : text.headlineSmall)
        ?.copyWith(
      color: value == 'Unavailable'
          ? theme.colorScheme.onSurfaceVariant
          : theme.colorScheme.primary,
      fontWeight: FontWeight.w700,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
  }

  Widget buildCard(
    BuildContext context, {
    bool paired = false,
    bool reserveUnitSpace = false,
  }) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final labelStyle = theme.textTheme.labelMedium?.copyWith(
      color: scheme.onSurfaceVariant,
    );
    final unitStyle = theme.textTheme.bodySmall?.copyWith(
      color: scheme.onSurfaceVariant,
    );
    return Semantics(
      container: true,
      label: '$label: $value${unit == null ? '' : ' $unit'}',
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.all(AppSpacing.md),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerLow,
          border: Border.all(
            color: scheme.outlineVariant.withValues(alpha: 0.18),
          ),
          borderRadius: BorderRadius.circular(AppRadii.panel),
        ),
        child: Column(
          mainAxisSize: paired ? MainAxisSize.max : MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox.square(
                  dimension: 16,
                  // Give the fill room without shifting the label or value.
                  child: OverflowBox(
                    minWidth: 20,
                    maxWidth: 20,
                    minHeight: 20,
                    maxHeight: 20,
                    child: GreenAccentIcon(
                      icon: icon,
                      accent: KaripaGreenAccent.supportingIcon(
                          scheme.surfaceContainerLow, scheme.brightness),
                      size: 20,
                      glyphSize: 16,
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.xs),
                Expanded(child: Text(label, style: labelStyle)),
              ],
            ),
            if (paired) const Spacer(),
            const SizedBox(height: AppSpacing.sm),
            Text(value, style: valueStyle(context)),
            if (unit != null || reserveUnitSpace) ...[
              const SizedBox(height: AppSpacing.xs),
              Text(unit ?? ' ', style: unitStyle),
            ],
          ],
        ),
      ),
    );
  }
}
