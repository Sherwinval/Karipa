import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../services/unit_preferences.dart';

class NavigationBottomHud extends StatelessWidget {
  const NavigationBottomHud({
    super.key,
    required this.units,
    required this.remainingKm,
    required this.remainingTime,
    required this.eta,
    required this.elapsed,
    required this.traveledKm,
    required this.pace,
    required this.paused,
    required this.onPause,
    required this.onFinish,
  });

  final UnitPreferences units;
  final double? remainingKm;
  final Duration? remainingTime;
  final DateTime? eta;
  final String elapsed;
  final double traveledKm;
  final String pace;
  final bool paused;
  final VoidCallback onPause;
  final VoidCallback onFinish;

  String _duration(Duration? duration) {
    if (duration == null) return 'Unavailable';
    final minutes = (duration.inSeconds / 60).ceil();
    return minutes >= 60
        ? '${minutes ~/ 60} hr ${minutes % 60} min'
        : '$minutes min';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final planned = remainingKm != null;
    return Material(
      color: scheme.surface,
      elevation: 5,
      borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
          child: LayoutBuilder(builder: (context, constraints) {
            final sideBySide = MediaQuery.sizeOf(context).height < 420 &&
                constraints.maxWidth >= 510;
            final summary = ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height < 420 ? 76 : 112,
              ),
              child: SingleChildScrollView(
                  child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(planned ? 'Remaining time' : 'Elapsed time',
                      style: theme.textTheme.labelMedium),
                  Text(
                    planned ? _duration(remainingTime) : elapsed,
                    style: theme.textTheme.titleLarge?.copyWith(
                      color: scheme.error,
                      fontSize: 24,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  Wrap(
                    alignment: WrapAlignment.center,
                    spacing: 12,
                    runSpacing: 2,
                    children: [
                      if (planned) ...[
                        Text(
                            '${units.formatDistance(remainingKm!, decimals: 1)} remaining'),
                        Text(eta == null
                            ? 'ETA unavailable'
                            : 'ETA ${DateFormat.jm().format(eta!)}'),
                        Text('Elapsed $elapsed'),
                      ] else
                        Text('${units.formatDistance(traveledKm)} traveled'),
                      Text(pace),
                    ],
                  ),
                ],
              )),
            );
            final actions = _actions(sideBySide);
            return sideBySide
                ? Row(children: [
                    Expanded(child: summary),
                    const SizedBox(width: 12),
                    Expanded(child: actions),
                  ])
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [summary, const SizedBox(height: 5), actions],
                  );
          }),
        ),
      ),
    );
  }

  Widget _actions(bool compact) => LayoutBuilder(
        builder: (context, constraints) {
          final style =
              Theme.of(context).textTheme.labelLarge?.copyWith(fontSize: 14);
          final scaler = MediaQuery.textScalerOf(context);
          final stacked =
              !compact && constraints.maxWidth < 280 * scaler.scale(16) / 16;
          final width =
              stacked ? constraints.maxWidth : (constraints.maxWidth - 8) / 2;
          final label = TextPainter(
            text: TextSpan(text: 'Finish & review', style: style),
            textDirection: Directionality.of(context),
            textScaler: scaler,
          )..layout(maxWidth: (width - 38).clamp(1.0, double.infinity));
          final height = (label.height + 14).clamp(48.0, double.infinity);
          label.dispose();
          final buttonStyle = FilledButton.styleFrom(
            textStyle: style,
            padding: const EdgeInsets.symmetric(horizontal: 6),
          );
          final pause = SizedBox(
            width: width,
            height: height,
            child: FilledButton.tonal(
              onPressed: onPause,
              style: buttonStyle,
              child: _action(paused ? Icons.play_arrow_rounded : Icons.pause,
                  paused ? 'Resume' : 'Pause'),
            ),
          );
          final finish = SizedBox(
            width: width,
            height: height,
            child: FilledButton(
              onPressed: onFinish,
              style: buttonStyle,
              child: _action(Icons.stop_outlined, 'Finish & review'),
            ),
          );
          return Flex(
            direction: stacked ? Axis.vertical : Axis.horizontal,
            mainAxisSize: MainAxisSize.min,
            spacing: 8,
            children: [pause, finish],
          );
        },
      );
  Widget _action(IconData icon, String label) => Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: 18),
          const SizedBox(width: 4),
          Flexible(child: Text(label, textAlign: TextAlign.center)),
        ],
      );
}
