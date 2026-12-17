import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../models/weekly_leaderboard.dart';
import '../../services/unit_preferences.dart';
import '../../theme/design_tokens.dart';

const leaderboardNumerals = [FontFeature.tabularFigures()];

Size leaderboardTextSize(BuildContext context, InlineSpan text,
    {double maxWidth = double.infinity, int? maxLines}) {
  final painter = TextPainter(
    text: text,
    textDirection: Directionality.of(context),
    textScaler: MediaQuery.textScalerOf(context),
    maxLines: maxLines,
  )..layout(maxWidth: maxWidth);
  final size = painter.didExceedMaxLines ? Size.infinite : painter.size;
  painter.dispose();
  return size;
}

String _activityCount(LeaderboardEntry entry) =>
    '${entry.activityCount} ${entry.activityCount == 1 ? 'activity' : 'activities'}';

String _rank(LeaderboardEntry entry) =>
    entry.rank == null ? '—' : '#${entry.rank}';

TextSpan _leaderRank(LeaderboardEntry entry, TextTheme type, Color color,
    {bool featured = false}) {
  return TextSpan(
    text: _rank(entry),
    style: (featured ? type.labelLarge : type.labelMedium)
        ?.copyWith(color: color, fontFeatures: leaderboardNumerals),
    children: [
      if (entry.isCurrentUser)
        TextSpan(
            text: ' · You', style: type.labelSmall?.copyWith(color: color)),
    ],
  );
}

TextSpan _memberName(
    LeaderboardEntry entry, TextStyle style, ColorScheme colors) {
  return TextSpan(
    text: entry.name,
    style: style,
    children: [
      if (entry.isCurrentUser)
        TextSpan(
          text: ' (You)',
          style: TextStyle(
            fontSize: style.fontSize! * 0.82,
            color: colors.primary,
          ),
        ),
    ],
  );
}

class WeeklyLeaders extends StatelessWidget {
  const WeeklyLeaders({
    super.key,
    required this.entries,
    required this.units,
  });

  final List<LeaderboardEntry> entries;
  final UnitPreferences units;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final leaders = entries.takeWhile((entry) => entry.rank == 1).toList();
    final otherPlaces = entries.skip(leaders.length).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (index, entry) in leaders.indexed) ...[
          if (index > 0) Divider(height: 1, color: colors.outlineVariant),
          _LeadingMember(entry: entry, units: units),
        ],
        if (otherPlaces.isNotEmpty) ...[
          if (leaders.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.sm),
            Divider(height: 1, color: colors.outlineVariant),
          ],
          LayoutBuilder(builder: (context, constraints) {
            final type = Theme.of(context).textTheme;
            const inset = AppSpacing.md;
            final columnWidth = constraints.maxWidth / 2 - inset;
            final nameWidth = columnWidth - 36 - AppSpacing.sm;
            final sideBySide = otherPlaces.length == 2 &&
                nameWidth >= MediaQuery.textScalerOf(context).scale(70) &&
                otherPlaces.every((entry) =>
                    leaderboardTextSize(
                      context,
                      TextSpan(text: entry.name, style: type.titleSmall),
                      maxWidth: nameWidth,
                      maxLines: 2,
                    ).isFinite &&
                    leaderboardTextSize(
                          context,
                          TextSpan(
                            text: units.formatDistance(entry.totalDistanceKm),
                            style: type.titleMedium,
                          ),
                        ).width <=
                        nameWidth);
            if (sideBySide) {
              return IntrinsicHeight(
                child: Row(
                  key: const ValueKey('leader-places-inline'),
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsetsDirectional.only(end: inset),
                        child:
                            _OtherLeader(entry: otherPlaces[0], units: units),
                      ),
                    ),
                    VerticalDivider(width: 1, color: colors.outlineVariant),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsetsDirectional.only(start: inset),
                        child:
                            _OtherLeader(entry: otherPlaces[1], units: units),
                      ),
                    ),
                  ],
                ),
              );
            }
            return Column(
              key: const ValueKey('leader-places-stacked'),
              children: [
                for (final (index, entry) in otherPlaces.indexed) ...[
                  if (index > 0)
                    Divider(height: 1, color: colors.outlineVariant),
                  _OtherLeader(entry: entry, units: units),
                ],
              ],
            );
          }),
        ],
      ],
    );
  }
}

class _LeadingMember extends StatelessWidget {
  const _LeadingMember({required this.entry, required this.units});

  final LeaderboardEntry entry;
  final UnitPreferences units;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final distance = units.formatDistance(entry.totalDistanceKm);
    final unit = units.distanceUnit;
    final amount = distance.substring(0, distance.length - unit.length - 1);
    final distanceText = TextSpan(
      text: amount,
      style: theme.textTheme.displayMedium?.copyWith(
        color: colors.onSurface,
        fontFeatures: leaderboardNumerals,
      ),
      children: [
        TextSpan(
          text: ' $unit',
          style: theme.textTheme.labelLarge
              ?.copyWith(color: colors.onSurfaceVariant),
        ),
      ],
    );
    const avatarSize = 56.0;
    final identity = Row(
      children: [
        _ProfileAvatar(entry: entry, size: avatarSize),
        const SizedBox(width: AppSpacing.md),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text.rich(_leaderRank(entry, theme.textTheme,
                  KaripaLeaderboard.gold(theme.brightness),
                  featured: true)),
              Text(entry.name, style: theme.textTheme.titleMedium),
              Text(_activityCount(entry),
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: colors.onSurfaceVariant)),
            ],
          ),
        ),
      ],
    );
    final metric = Text.rich(distanceText, textAlign: TextAlign.end);
    return _EntrySemantics(
      entry: entry,
      distance: distance,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
        child: LayoutBuilder(builder: (context, constraints) {
          final distanceWidth =
              leaderboardTextSize(context, distanceText).width;
          final identityWidth = avatarSize +
              2 * AppSpacing.md +
              MediaQuery.textScalerOf(context).scale(84);
          if (constraints.maxWidth >=
              identityWidth + distanceWidth + AppSpacing.xs) {
            return Row(
              children: [
                Expanded(child: identity),
                const SizedBox(width: AppSpacing.lg),
                metric,
              ],
            );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              identity,
              const SizedBox(height: AppSpacing.sm),
              metric,
            ],
          );
        }),
      ),
    );
  }
}

class _OtherLeader extends StatelessWidget {
  const _OtherLeader({required this.entry, required this.units});

  final LeaderboardEntry entry;
  final UnitPreferences units;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final distance = units.formatDistance(entry.totalDistanceKm);
    return _EntrySemantics(
      entry: entry,
      distance: distance,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
        child: Row(
          children: [
            _ProfileAvatar(entry: entry, size: 36),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text.rich(
                      _leaderRank(entry, theme.textTheme, colors.primary)),
                  Text(entry.name, style: theme.textTheme.titleSmall),
                  Text(distance,
                      style: theme.textTheme.titleMedium
                          ?.copyWith(fontFeatures: leaderboardNumerals)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Returns individual scroll children so offscreen member avatars stay lazy.
List<Widget> leaderboardRows(
  BuildContext context, {
  required List<LeaderboardEntry> entries,
  required UnitPreferences units,
  required double width,
}) {
  final theme = Theme.of(context);
  final colors = theme.colorScheme;
  final rankStyle = theme.textTheme.labelMedium!.copyWith(
    color: colors.onSurfaceVariant,
    fontFeatures: leaderboardNumerals,
  );
  final distanceStyle = theme.textTheme.titleSmall!.copyWith(
    color: colors.onSurface,
    fontFeatures: leaderboardNumerals,
    fontWeight: FontWeight.w800,
  );
  final distances = [
    for (final entry in entries) units.formatDistance(entry.totalDistanceKm),
  ];

  double widest(Iterable<String> labels, TextStyle style) => labels.fold(
      0.0,
      (width, label) => math.max(
          width,
          leaderboardTextSize(context, TextSpan(text: label, style: style))
              .width));

  final rankWidth = widest(entries.map(_rank), rankStyle) + AppSpacing.sm;
  final distanceWidth = widest(distances, distanceStyle);
  const avatarSize = 36.0;
  const rowInsets = 6 * AppSpacing.sm;
  final inlineDistance =
      width - rankWidth - avatarSize - rowInsets - distanceWidth >=
          MediaQuery.textScalerOf(context).scale(76);
  return [
    for (final (index, entry) in entries.indexed) ...[
      if (index > 0) Divider(height: 1, color: colors.outlineVariant),
      _EntrySemantics(
        entry: entry,
        distance: distances[index],
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppRadii.control),
            color: entry.isCurrentUser ? colors.primaryContainer : null,
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.sm, vertical: AppSpacing.md),
            child: Row(
              children: [
                SizedBox(
                  width: rankWidth,
                  child: Text(_rank(entry),
                      textAlign: TextAlign.center, style: rankStyle),
                ),
                const SizedBox(width: AppSpacing.sm),
                _ProfileAvatar(entry: entry, size: avatarSize),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text.rich(_memberName(
                          entry, theme.textTheme.titleSmall!, colors)),
                      Text(
                        _activityCount(entry),
                        style: theme.textTheme.bodySmall
                            ?.copyWith(color: colors.onSurfaceVariant),
                      ),
                      if (!inlineDistance)
                        Align(
                          alignment: AlignmentDirectional.centerEnd,
                          child: Text(distances[index], style: distanceStyle),
                        ),
                    ],
                  ),
                ),
                if (inlineDistance) ...[
                  const SizedBox(width: AppSpacing.sm),
                  SizedBox(
                    width: distanceWidth + 1,
                    child: Text(
                      distances[index],
                      style: distanceStyle,
                      textAlign: TextAlign.end,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    ],
  ];
}

class _EntrySemantics extends StatelessWidget {
  const _EntrySemantics({
    required this.entry,
    required this.distance,
    required this.child,
  });

  final LeaderboardEntry entry;
  final String distance;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      key: ValueKey('leaderboard-member-${entry.userId}'),
      container: true,
      excludeSemantics: true,
      label: [
        if (entry.rank != null) 'Rank ${entry.rank}',
        entry.name,
        if (entry.isCurrentUser) 'You',
        distance,
        _activityCount(entry),
      ].join(', '),
      child: child,
    );
  }
}

class _ProfileAvatar extends StatefulWidget {
  const _ProfileAvatar({required this.entry, required this.size});
  final LeaderboardEntry entry;
  final double size;

  @override
  State<_ProfileAvatar> createState() => _ProfileAvatarState();
}

class _ProfileAvatarState extends State<_ProfileAvatar> {
  Uint8List? _bytes;

  @override
  void initState() {
    super.initState();
    _decodePhoto();
  }

  @override
  void didUpdateWidget(_ProfileAvatar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.entry.profilePhoto != widget.entry.profilePhoto) {
      _decodePhoto();
    }
  }

  void _decodePhoto() {
    _bytes = null;
    try {
      final photo = widget.entry.profilePhoto;
      if (photo != null && photo.isNotEmpty) {
        _bytes = base64Decode(photo.contains(',')
            ? photo.substring(photo.indexOf(',') + 1)
            : photo);
      }
    } on FormatException {
      // Missing or malformed pictures retain the readable initials fallback.
    }
  }

  @override
  Widget build(BuildContext context) {
    final entry = widget.entry;
    final name = entry.name.trim();
    final initials = name.isEmpty
        ? '?'
        : name
            .split(RegExp(r'\s+'))
            .take(2)
            .map((part) => part.characters.first.toUpperCase())
            .join();
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final fallback = Padding(
      padding: const EdgeInsets.all(AppSpacing.xs),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(initials,
            maxLines: 1,
            style: theme.textTheme.labelMedium
                ?.copyWith(color: colors.onPrimaryContainer)),
      ),
    );
    return SizedBox.square(
      dimension: widget.size,
      child: ClipOval(
        child: ColoredBox(
          color: colors.primaryContainer,
          child: _bytes == null
              ? fallback
              : Image.memory(_bytes!,
                  fit: BoxFit.cover,
                  gaplessPlayback: true,
                  errorBuilder: (_, error, stack) => fallback),
        ),
      ),
    );
  }
}
