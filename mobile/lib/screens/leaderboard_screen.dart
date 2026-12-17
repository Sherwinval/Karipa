import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../config/api_config.dart';
import '../models/weekly_leaderboard.dart';
import '../services/api_service.dart';
import '../services/auth_service.dart';
import '../services/unit_preferences.dart';
import '../theme/design_tokens.dart';
import '../widgets/karipa_feedback.dart';
import '../widgets/leaderboard/leaderboard_controls.dart';
import '../widgets/main_tab_scope.dart';
import '../widgets/main_navigation_bar.dart';
import '../widgets/leaderboard/leaderboard_cards.dart';

class LeaderboardScreen extends StatefulWidget {
  const LeaderboardScreen({super.key, this.now});

  final DateTime Function()? now;

  @override
  State<LeaderboardScreen> createState() => _LeaderboardScreenState();
}

class _LeaderboardScreenState extends State<LeaderboardScreen>
    with WidgetsBindingObserver {
  bool _isLoading = true;
  bool _active = false;
  bool _guest = false;
  int _activityIndex = 0;
  static const _activityTabs = [
    'All activities',
    'Walking',
    'Jogging',
    'Running',
    'Cycling'
  ];
  String? get _activityType =>
      _activityIndex == 0 ? null : _activityTabs[_activityIndex].toLowerCase();
  String? _session;
  String? _loadedSession;
  String? _error;
  WeeklyLeaderboard? _board;
  Timer? _timer;
  int _requestId = 0;
  DateTime? _resetRetryAt;
  bool _sheetOpen = false;
  ValueNotifier<({WeeklyLeaderboard? board, DateTime now})>? _weekDetails;

  DateTime get _now => (widget.now?.call() ?? DateTime.now()).toUtc();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    ApiService.activityRevision.addListener(_activityChanged);
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scope = MainTabScope.maybeOf(context);
    final active = (scope == null || scope.index == 1) &&
        (_sheetOpen ||
            (scope?.routeIsCurrent ?? ModalRoute.isCurrentOf(context) ?? true));
    final auth = context.watch<AuthService>();
    final session = '${auth.userId}:${auth.isAuthenticated}:${auth.isGuest}';
    if ((active && !_active) ||
        (session != _session && session != _loadedSession)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _loadLeaderboard();
      });
    }
    _session = session;
    _active = active;
  }

  void _activityChanged() {
    if (mounted) _loadLeaderboard();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _active) _loadLeaderboard();
  }

  void _tick() {
    if (!mounted || !_active || _guest) return;
    final now = _now;
    _weekDetails?.value = (board: _board, now: now);
    final board = _board;
    if (board == null) return;
    if (!now.isBefore(board.nextResetAt) &&
        !_isLoading &&
        (_resetRetryAt == null || !now.isBefore(_resetRetryAt!))) {
      _resetRetryAt = now.add(const Duration(seconds: 30));
      _loadLeaderboard();
    }
  }

  Future<void> _loadLeaderboard() async {
    final requestId = ++_requestId;
    final auth = context.read<AuthService>();
    await auth.initialized;
    if (!mounted || requestId != _requestId) return;
    final guest = auth.isGuest || !auth.isAuthenticated;
    final session = '${auth.userId}:${auth.isAuthenticated}:${auth.isGuest}';
    setState(() {
      _guest = guest;
      _isLoading = !guest;
      _error = null;
      // Expired ranks must never carry over while the reset request is pending.
      if (guest ||
          session != _loadedSession ||
          (_board != null && !_now.isBefore(_board!.nextResetAt))) {
        _board = null;
      }
      _loadedSession = session;
    });
    if (guest) return;
    try {
      final board = WeeklyLeaderboard.fromJson(
          await ApiService.getWeeklyLeaderboard(activityType: _activityType));
      if (!mounted || requestId != _requestId) return;
      setState(() {
        _board = board;
        _isLoading = false;
      });
    } on SessionExpiredException {
      if (!mounted || requestId != _requestId) return;
      setState(() {
        _error = SessionExpiredException.message;
        _isLoading = false;
        _board = null;
      });
    } catch (error) {
      if (!mounted || requestId != _requestId) return;
      setState(() {
        _error = error.toString().replaceFirst('Exception: ', '');
        _isLoading = false;
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    ApiService.activityRevision.removeListener(_activityChanged);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _onNavigationTapped(int index) {
    final scope = MainTabScope.maybeOf(context);
    if (scope != null) {
      scope.select(index);
      return;
    }
    if (index == 1) return;
    final route = switch (index) {
      0 => '/home',
      2 => '/activity_history',
      3 => '/profile',
      _ => '/home',
    };
    Navigator.pushNamedAndRemoveUntil(context, route, (route) => false);
  }

  Future<T?> _showSheet<T>(WidgetBuilder builder) async {
    _sheetOpen = true;
    final theme = KaripaLeaderboard.themeFor(Theme.of(context));
    try {
      return await showModalBottomSheet<T>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        showDragHandle: true,
        backgroundColor: theme.colorScheme.surfaceContainer,
        constraints: const BoxConstraints(maxWidth: AppSizes.contentMaxWidth),
        builder: (_) => Theme(data: theme, child: Builder(builder: builder)),
      );
    } finally {
      _sheetOpen = false;
    }
  }

  Future<void> _showWeek() async {
    final details = ValueNotifier((board: _board, now: _now));
    _weekDetails = details;
    await _showSheet<void>((context) => ValueListenableBuilder(
          valueListenable: details,
          builder: (context, week, _) => LeaderboardSheet(
            title: 'Week details',
            children: [
              Text(
                'Move together this week',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: AppSpacing.xs),
              const Text(
                'Walk, jog, run or cycle. Every positive distance counts for verified members.',
              ),
              const SizedBox(height: AppSpacing.lg),
              Text(week.board?.periodLabel ??
                  'Sunday–Saturday · Philippine time'),
              if (week.board case final board?) ...[
                const SizedBox(height: AppSpacing.xs),
                Text(board.countdown(week.now),
                    style: Theme.of(context).textTheme.titleSmall),
              ],
              const SizedBox(height: AppSpacing.xs),
              const Text('Weekly reset · Sun 12:00 AM PHT'),
              const SizedBox(height: AppSpacing.lg),
              const Text(_privacyNotice),
            ],
          ),
        ));
    _weekDetails = null;
    details.dispose();
  }

  void _selectActivity(int index) {
    if (index == _activityIndex) return;
    setState(() {
      _activityIndex = index;
      _board = null;
      _isLoading = true;
    });
    _loadLeaderboard();
  }

  void _showRank(LeaderboardEntry entry, UnitPreferences units) {
    final gap = entry.distanceToNextRankKm;
    final gapLabel = gap == null
        ? null
        : '${((units.distanceFromKm(gap) * 100).ceil() / 100).toStringAsFixed(2)} ${units.distanceUnit}';
    _showSheet<void>((context) => LeaderboardSheet(
          title: 'Your weekly rank',
          children: [
            Text(_activityTabs[_activityIndex]),
            const SizedBox(height: AppSpacing.xs),
            Text(
              '#${entry.rank} · ${units.formatDistance(entry.totalDistanceKm)}',
              style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                    fontFeatures: leaderboardNumerals,
                  ),
            ),
            if (gapLabel != null) ...[
              const SizedBox(height: AppSpacing.sm),
              Text('$gapLabel to move ahead of the next rank'),
            ],
          ],
        ));
  }

  Widget? _rankStrip(AuthService auth, UnitPreferences units) {
    if (_guest || _isLoading) return null;
    if (!auth.isVerified) {
      final email = auth.email;
      final hasEmail = email != null && email.isNotEmpty;
      return WeeklyRankStrip(
        summary: hasEmail ? 'Verify your email' : 'Sign in to verify',
        onTap: () => Navigator.pushNamed(
          context,
          hasEmail ? '/otp' : '/login',
          arguments: hasEmail ? {'email': email} : null,
        ),
      );
    }
    final board = _board;
    if (_error != null || board == null) return null;
    final entry = board.currentUser;
    if (entry != null && entry.qualifies && entry.rank != null) {
      return WeeklyRankStrip(
        summary:
            '#${entry.rank} · ${units.formatDistance(entry.totalDistanceKm)}',
        onTap: () => _showRank(entry, units),
      );
    }
    return WeeklyRankStrip(
      summary: switch (_activityType) {
        'walking' => 'Log a walk to join',
        'jogging' => 'Log a jog to join',
        'running' => 'Log a run to join',
        'cycling' => 'Log a ride to join',
        _ => 'Log an activity to join',
      },
      onTap: () => Navigator.pushNamed(context, '/activity_selection'),
    );
  }

  static const _privacyNotice =
      'Profiles and weekly totals are public. Activity details are private.';

  @override
  Widget build(BuildContext context) {
    final appTheme = Theme.of(context);
    final theme = KaripaLeaderboard.themeFor(appTheme);
    final units = context.watch<UnitPreferences>();
    final auth = context.watch<AuthService>();
    final board = _board;
    final leaders =
        board?.entries.takeWhile((entry) => (entry.rank ?? 0) <= 3).toList() ??
            const <LeaderboardEntry>[];
    const title = 'Weekly Leaderboard';
    final scoped = MainTabScope.maybeOf(context) != null;
    final hasBack =
        !scoped && (ModalRoute.of(context)?.impliesAppBarDismissal ?? false);
    final width = MediaQuery.sizeOf(context).width;
    final margin = AppSpacing.pageMargin(width);
    final titleInsets =
        EdgeInsetsDirectional.only(start: margin, end: AppSpacing.xs);
    final titleStyle =
        theme.appBarTheme.titleTextStyle ?? theme.textTheme.titleLarge!;
    final titleArea =
        width - titleInsets.horizontal - (hasBack ? kToolbarHeight : 0);
    final inlineTitleWidth = titleArea - AppSizes.touchTarget - AppSpacing.sm;
    final inlineRefresh = leaderboardTextSize(
          context,
          TextSpan(text: 'Leaderboard', style: titleStyle),
        ).width <=
        inlineTitleWidth;
    final titleHeight = leaderboardTextSize(
      context,
      TextSpan(text: title, style: titleStyle),
      maxWidth: (inlineRefresh ? inlineTitleWidth : titleArea)
          .clamp(0, width)
          .toDouble(),
    ).height;
    final refresh = IconButton(
      tooltip: 'Refresh leaderboard',
      onPressed: _isLoading || _guest ? null : _loadLeaderboard,
      style: IconButton.styleFrom(foregroundColor: theme.colorScheme.primary),
      icon: const Icon(Icons.refresh),
    );
    final heading = Padding(
      padding: titleInsets,
      child: DefaultTextStyle(style: titleStyle, child: const Text(title)),
    );
    final fullPeriod = board?.periodLabel;
    final shortPeriod = fullPeriod
        ?.replaceFirst('Sun, ', '')
        .replaceFirst('Sat, ', '')
        .replaceFirst(' (PHT)', '');
    final strip = _rankStrip(auth, units);

    return Theme(
        data: theme,
        child: MainSection(
          backgroundColor: theme.colorScheme.surface,
          appBar: AppBar(
            automaticallyImplyLeading: !scoped,
            titleSpacing: 0,
            toolbarHeight: (titleHeight + AppSpacing.sm)
                .clamp(kToolbarHeight, double.infinity),
            title: MediaQuery(
              data: MediaQuery.of(context),
              child: inlineRefresh
                  ? heading
                  : SizedBox(
                      width: double.infinity,
                      child: Stack(children: [
                        heading,
                        PositionedDirectional(
                            top: 0, end: AppSpacing.sm, child: refresh),
                      ]),
                    ),
            ),
            actions: [
              if (inlineRefresh)
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: AppSpacing.sm),
                  child: refresh,
                ),
            ],
          ),
          body: SafeArea(
            bottom: false,
            child: LayoutBuilder(builder: (context, constraints) {
              final clearance = MediaQuery.paddingOf(context).bottom;
              final pinStrip = strip != null &&
                  constraints.maxHeight - clearance >=
                      184 + MediaQuery.textScalerOf(context).scale(64);
              final horizontalPadding =
                  AppSpacing.pageMargin(constraints.maxWidth);
              final inset =
                  ((constraints.maxWidth - AppSizes.contentMaxWidth) / 2)
                      .clamp(horizontalPadding, double.infinity);
              return Column(children: [
                Expanded(
                  child: RefreshIndicator(
                    onRefresh: _loadLeaderboard,
                    child: ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: EdgeInsets.fromLTRB(inset, AppSpacing.sm, inset,
                          AppSpacing.xl + (pinStrip ? 0 : clearance)),
                      children: [
                        LeaderboardControls(
                          period: shortPeriod ?? 'This week',
                          activities: _activityTabs,
                          activityIndex: _activityIndex,
                          onWeek: _showWeek,
                          onActivity: _guest ? null : _selectActivity,
                        ),
                        const SizedBox(height: AppSpacing.lg),
                        if (!pinStrip && strip != null) ...[
                          strip,
                          const SizedBox(height: AppSpacing.lg),
                        ],
                        if (_guest)
                          KaripaFeedback(
                            title: 'Join the weekly leaderboard',
                            message:
                                'Sign in and verify your account to compete. Guest activities stay on this device.',
                            kind: FeedbackKind.empty,
                            actionLabel: 'Sign in',
                            onAction: () =>
                                Navigator.pushNamed(context, '/login'),
                          )
                        else if (_isLoading)
                          const Center(
                            child: Padding(
                              padding: EdgeInsets.all(AppSpacing.xxl),
                              child: CircularProgressIndicator(
                                  semanticsLabel: 'Loading leaderboard'),
                            ),
                          )
                        else if (_error != null)
                          KaripaFeedback(
                            title: 'Could not load the leaderboard',
                            message: _error!,
                            kind: FeedbackKind.error,
                            actionLabel: 'Retry',
                            onAction: _loadLeaderboard,
                          )
                        else if (board == null || board.entries.isEmpty)
                          KaripaFeedback(
                            title: 'A fresh week starts here',
                            message: _activityIndex == 0
                                ? 'Your chance to be up here! Complete and save an activity to claim a spot on this week’s board.'
                                : 'Your chance to be up here! No ${_activityType!} distances yet this week. Save a ${_activityType!} activity and lead the way.',
                            kind: FeedbackKind.empty,
                          )
                        else ...[
                          if (leaders.isNotEmpty) ...[
                            Semantics(
                              header: true,
                              child: Text('This week’s leaders',
                                  style: theme.textTheme.titleMedium),
                            ),
                            const SizedBox(height: AppSpacing.sm),
                            WeeklyLeaders(entries: leaders, units: units),
                          ],
                          if (board.entries.length > leaders.length) ...[
                            const SizedBox(height: AppSpacing.xl),
                            Semantics(
                              header: true,
                              child: Text('Top members',
                                  style: theme.textTheme.titleMedium),
                            ),
                            const SizedBox(height: AppSpacing.xs),
                            ...leaderboardRows(
                              context,
                              entries:
                                  board.entries.skip(leaders.length).toList(),
                              units: units,
                              width: constraints.maxWidth - 2 * inset,
                            ),
                          ],
                        ],
                        const SizedBox(height: AppSpacing.lg),
                        Text(_privacyNotice,
                            style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant)),
                      ],
                    ),
                  ),
                ),
                if (pinStrip)
                  Padding(
                    padding: EdgeInsets.fromLTRB(
                        inset, AppSpacing.xs, inset, clearance + AppSpacing.xs),
                    child: strip,
                  ),
              ]);
            }),
          ),
          bottomNavigationBar: Theme(
            data: appTheme,
            child:
                MainNavigationBar(currentIndex: 1, onTap: _onNavigationTapped),
          ),
        ));
  }
}
