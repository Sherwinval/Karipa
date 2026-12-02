class LeaderboardEntry {
  final int? rank;
  final String userId;
  final String name;
  final String? profilePhoto;
  final double totalDistanceKm;
  final int activityCount;
  final bool isCurrentUser;
  final bool qualifies;
  final double? distanceToNextRankKm;

  LeaderboardEntry.fromJson(Map<String, dynamic> json)
      : rank = (json['rank'] as num?)?.toInt(),
        userId = json['userId']?.toString() ?? '',
        name = json['name'] as String? ?? 'Member',
        profilePhoto = json['profilePhoto'] as String?,
        totalDistanceKm = (json['totalDistanceKm'] as num).toDouble(),
        activityCount = (json['activityCount'] as num).toInt(),
        isCurrentUser = json['isCurrentUser'] == true,
        qualifies = json['qualifies'] == true,
        distanceToNextRankKm =
            (json['distanceToNextRankKm'] as num?)?.toDouble();
}

class WeeklyLeaderboard {
  final DateTime weekStart;
  final DateTime nextResetAt;
  final List<LeaderboardEntry> entries;
  final LeaderboardEntry? currentUser;

  WeeklyLeaderboard.fromJson(Map<String, dynamic> json)
      : weekStart = DateTime.parse(json['weekStart'] as String).toUtc(),
        nextResetAt = DateTime.parse(json['nextResetAt'] as String).toUtc(),
        entries = (json['entries'] as List)
            .map((e) =>
                LeaderboardEntry.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList(),
        currentUser = json['currentUser'] == null
            ? null
            : LeaderboardEntry.fromJson(
                Map<String, dynamic>.from(json['currentUser'] as Map));

  String get periodLabel {
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec'
    ];
    final start = weekStart.add(const Duration(hours: 8));
    final end = nextResetAt
        .add(const Duration(hours: 8))
        .subtract(const Duration(days: 1));
    return 'Sun, ${months[start.month - 1]} ${start.day} – Sat, ${months[end.month - 1]} ${end.day} (PHT)';
  }

  String countdown(DateTime now) {
    final remaining = nextResetAt.difference(now.toUtc());
    if (remaining <= Duration.zero) return 'Starting a fresh week…';
    return 'Resets in ${remaining.inDays}d ${remaining.inHours % 24}h ${remaining.inMinutes % 60}m ${remaining.inSeconds % 60}s';
  }
}
