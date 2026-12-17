part of 'active_tracking_screen.dart';

class _RecordingHeader extends StatelessWidget {
  const _RecordingHeader(
      {required this.activityName,
      required this.hasStarted,
      required this.paused,
      required this.onClose});
  final String activityName;
  final bool hasStarted;
  final bool paused;
  final VoidCallback onClose;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: AppSpacing.xs,
      ),
      child: Row(
        children: [
          Expanded(
            child: Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.xs,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(activityName, style: theme.textTheme.titleLarge),
                Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(paused ? Icons.pause : Icons.circle,
                      size: paused ? 14 : 8,
                      color: hasStarted && !paused
                          ? scheme.error
                          : scheme.onSurfaceVariant),
                  const SizedBox(width: AppSpacing.xs),
                  Flexible(
                      child: Text(
                          !hasStarted
                              ? 'Ready'
                              : paused
                                  ? 'Paused'
                                  : 'Recording',
                          style: theme.textTheme.labelMedium
                              ?.copyWith(color: scheme.onSurfaceVariant))),
                ]),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Close recording',
            icon: const Icon(Icons.close),
            onPressed: onClose,
          ),
        ],
      ),
    );
  }
}

class _RecordingWidth extends StatelessWidget {
  const _RecordingWidth({
    required this.child,
  });

  final Widget child;

  @override
  Widget build(BuildContext context) => Center(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: AppSizes.contentMaxWidth),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
            child: child,
          ),
        ),
      );
}

class _RecordingPair extends StatelessWidget {
  const _RecordingPair(
      {required this.minColumnWidth,
      required this.first,
      required this.second});

  final double minColumnWidth;
  final Widget first;
  final Widget? second;

  @override
  Widget build(BuildContext context) {
    if (second == null) return first;
    final minimum =
        minColumnWidth * (MediaQuery.textScalerOf(context).scale(16) / 16);
    return LayoutBuilder(builder: (context, constraints) {
      if (constraints.maxWidth >= minimum * 2 + AppSpacing.md) {
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: first),
            const SizedBox(width: AppSpacing.md),
            Expanded(child: second!),
          ],
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [first, const SizedBox(height: AppSpacing.md), second!],
      );
    });
  }
}

class _RecordingMetric extends StatelessWidget {
  const _RecordingMetric(
      {required this.label,
      required this.value,
      required this.style,
      this.unit,
      this.fitValue = false,
      this.centered = false});
  final String label;
  final String? value;
  final String? unit;
  final bool centered;
  final bool fitValue;

  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final labelStyle = theme.textTheme.labelMedium
        ?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final alignment = centered ? TextAlign.center : TextAlign.start;
    final caption = Text(label, style: labelStyle, textAlign: alignment);
    final valueSize = style?.fontSize ?? 16;
    final reading = Text.rich(
      TextSpan(text: value ?? '—', children: [
        if (unit != null)
          TextSpan(
            text: ' $unit',
            style: centered
                ? theme.textTheme.titleLarge?.copyWith(
                    fontSize: (valueSize * 0.36).clamp(14.0, 32.0),
                    color: theme.colorScheme.onSurfaceVariant)
                : labelStyle,
          ),
      ]),
      textAlign: alignment,
      style: style?.copyWith(
        color: value == null
            ? theme.colorScheme.onSurfaceVariant
            : theme.colorScheme.primary,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
    // Keep a long numerical reading and its unit together within its slot.
    final display = fitValue
        ? FittedBox(
            fit: BoxFit.scaleDown,
            alignment:
                centered ? Alignment.center : AlignmentDirectional.centerStart,
            child: reading,
          )
        : reading;
    return Semantics(
        label:
            '$label, ${value ?? 'unavailable'}${unit == null ? '' : ' $unit'}',
        excludeSemantics: true,
        child: Column(
          crossAxisAlignment:
              centered ? CrossAxisAlignment.center : CrossAxisAlignment.start,
          spacing: AppSpacing.xs,
          children: centered ? [display, caption] : [caption, display],
        ));
  }
}

class _RecordingDisclosure extends StatelessWidget {
  const _RecordingDisclosure({
    super.key,
    required this.title,
    required this.details,
    this.icon,
    this.subtitle,
    this.metrics = const [],
  });

  final String title;
  final String details;
  final IconData? icon;
  final String? subtitle;
  final List<Widget> metrics;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListTileTheme.merge(
      minLeadingWidth: AppSizes.compactIcon,
      horizontalTitleGap: AppSpacing.sm,
      minVerticalPadding: AppSpacing.xs,
      child: ExpansionTile(
        minTileHeight: AppSizes.touchTarget,
        tilePadding: EdgeInsets.zero,
        childrenPadding: const EdgeInsets.only(bottom: AppSpacing.md),
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        textColor: theme.colorScheme.onSurface,
        iconColor: theme.colorScheme.onSurfaceVariant,
        shape: const Border(),
        collapsedShape: const Border(),
        expansionAnimationStyle: MediaQuery.disableAnimationsOf(context)
            ? AnimationStyle.noAnimation
            : null,
        leading: icon == null ? null : Icon(icon, size: AppSizes.compactIcon),
        title: Text(title, style: theme.textTheme.titleSmall),
        subtitle: subtitle == null
            ? null
            : Text(subtitle!, style: theme.textTheme.bodySmall),
        children: [
          for (final metric in metrics)
            Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.md),
                child: metric),
          Text(details,
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
        ],
      ),
    );
  }
}
