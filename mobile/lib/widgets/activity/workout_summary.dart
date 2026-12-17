import 'package:flutter/material.dart';

import '../../theme/design_tokens.dart';

/// Open performance summary shared by workout review and saved activities.
class WorkoutSummary extends StatelessWidget {
  const WorkoutSummary({
    super.key,
    required this.distanceLabel,
    required this.distance,
    required this.distanceUnit,
    required this.activeDuration,
    required this.averageLabel,
    required this.average,
    this.averageUnit,
  });

  final String distanceLabel;
  final String distance;
  final String distanceUnit;
  final String activeDuration;
  final String averageLabel;
  final String average;
  final String? averageUnit;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _WorkoutReading(
            label: distanceLabel,
            value: distance,
            unit: distanceUnit,
            primary: true),
        const SizedBox(height: AppSpacing.md),
        const Divider(height: 1),
        const SizedBox(height: AppSpacing.md),
        LayoutBuilder(builder: (context, constraints) {
          final active =
              _WorkoutReading(label: 'Active duration', value: activeDuration);
          final pace = _WorkoutReading(
              label: averageLabel, value: average, unit: averageUnit);
          final minimum = MediaQuery.textScalerOf(context).scale(120);
          if (constraints.maxWidth >= 2 * minimum + AppSpacing.md) {
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: active),
                const SizedBox(width: AppSpacing.md),
                Expanded(child: pace),
              ],
            );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [active, const SizedBox(height: AppSpacing.md), pace],
          );
        }),
      ],
    );
  }
}

class _WorkoutReading extends StatelessWidget {
  const _WorkoutReading({
    required this.label,
    required this.value,
    this.unit,
    this.primary = false,
  });

  final String label;
  final String value;
  final String? unit;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final missing = value == 'Unavailable' || value.startsWith('--:--');
    final valueStyle = primary
        ? theme.textTheme.displayLarge
        : missing
            ? theme.textTheme.titleMedium
            : theme.textTheme.titleLarge;
    final reading = Text.rich(
      TextSpan(
        text: value,
        children: [
          if (unit != null)
            TextSpan(
              text: ' $unit',
              style: theme.textTheme.labelLarge
                  ?.copyWith(color: colors.onSurfaceVariant),
            ),
        ],
      ),
      style: valueStyle?.copyWith(
        color: missing ? colors.onSurfaceVariant : colors.onSurface,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
    return Semantics(
      container: true,
      label: '$label: $value${unit == null ? '' : ' $unit'}',
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label,
              style: theme.textTheme.labelMedium
                  ?.copyWith(color: colors.onSurfaceVariant)),
          const SizedBox(height: AppSpacing.xs),
          if (primary)
            FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerStart,
                child: reading)
          else
            reading,
        ],
      ),
    );
  }
}

class WorkoutInfoRow extends StatelessWidget {
  const WorkoutInfoRow({super.key, required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final labelText = Text(label,
        style: theme.textTheme.bodyMedium
            ?.copyWith(color: colors.onSurfaceVariant));
    final valueStyle = theme.textTheme.titleSmall?.copyWith(
        color: colors.onSurface,
        fontFeatures: const [FontFeature.tabularFigures()]);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
      child: LayoutBuilder(builder: (context, constraints) {
        if (constraints.maxWidth >=
            MediaQuery.textScalerOf(context).scale(250)) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(flex: 3, child: labelText),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                  flex: 2,
                  child:
                      Text(value, style: valueStyle, textAlign: TextAlign.end)),
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            labelText,
            const SizedBox(height: AppSpacing.xs),
            Text(value, style: valueStyle),
          ],
        );
      }),
    );
  }
}
