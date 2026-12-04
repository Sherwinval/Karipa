import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import '../../models/weekly_leaderboard.dart';
import '../../services/unit_preferences.dart';

class LeaderboardEntryCard extends StatelessWidget {
  const LeaderboardEntryCard(
      {super.key,
      required this.entry,
      required this.units,
      this.podium = false});
  final LeaderboardEntry entry;
  final UnitPreferences units;
  final bool podium;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    const medals = [Color(0xFFD4AF37), Color(0xFFC0C0C0), Color(0xFFCD7F32)];
    return Card(
      key: ValueKey('leaderboard-rank-${entry.rank}'),
      color: entry.isCurrentUser
          ? colors.primaryContainer.withValues(alpha: 0.2)
          : null,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
            color:
                entry.isCurrentUser ? colors.primary : colors.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Column(children: [
            _ProfileAvatar(entry: entry),
            const SizedBox(height: 8),
            if (podium)
              Icon(Icons.emoji_events, color: medals[entry.rank! - 1]),
            Text('#${entry.rank}',
                style: const TextStyle(fontWeight: FontWeight.bold)),
          ]),
          const SizedBox(width: 16),
          Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                Text('${entry.name}${entry.isCurrentUser ? ' (You)' : ''}',
                    style: Theme.of(context).textTheme.titleMedium),
                Text(
                    '${entry.activityCount} ${entry.activityCount == 1 ? 'activity' : 'activities'}'),
                const SizedBox(height: 4),
                Text(units.formatDistance(entry.totalDistanceKm),
                    style: Theme.of(context).textTheme.titleLarge),
              ])),
        ]),
      ),
    );
  }
}

class _ProfileAvatar extends StatefulWidget {
  const _ProfileAvatar({required this.entry});
  final LeaderboardEntry entry;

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
    final fallback = Center(child: Text(initials));
    return Semantics(
      label: '${entry.name} profile picture',
      child: CircleAvatar(
          radius: 24,
          child: ClipOval(
            child: _bytes == null
                ? fallback
                : Image.memory(_bytes!,
                    width: 48,
                    height: 48,
                    fit: BoxFit.cover,
                    gaplessPlayback: true,
                    errorBuilder: (_, error, stack) => fallback),
          )),
    );
  }
}

class YourWeeklyRankCard extends StatelessWidget {
  const YourWeeklyRankCard(
      {super.key, required this.entry, required this.units, this.activityType});
  final LeaderboardEntry entry;
  final UnitPreferences units;
  final String? activityType;

  @override
  Widget build(BuildContext context) {
    final gap = entry.distanceToNextRankKm;
    final gapLabel = gap == null
        ? null
        : '${((units.distanceFromKm(gap) * 100).ceil() / 100).toStringAsFixed(2)} ${units.distanceUnit}';
    return Card(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Your weekly rank',
                  style: Theme.of(context).textTheme.titleSmall),
              if (entry.qualifies) ...[
                Text(
                    '#${entry.rank} · ${units.formatDistance(entry.totalDistanceKm)}'),
                Text(gap == null
                    ? 'You’re leading the way. Keep moving!'
                    : '$gapLabel to move ahead of the next rank'),
              ] else
                Text(activityType == null
                    ? 'Complete an activity to join this week’s board. Make sure your account is verified.'
                    : 'Complete a $activityType activity to join this week’s $activityType board. Make sure your account is verified.'),
            ],
          )),
    );
  }
}
