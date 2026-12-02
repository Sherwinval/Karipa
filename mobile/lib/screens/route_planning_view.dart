part of 'route_planning_screen.dart';

// Presentation shares the screen library; lifecycle and state stay on the State.
extension _RoutePlanningView on _RoutePlanningScreenState {
  Widget _buildPlanningScreen(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final hasInvalidCustomDistance = _hasInvalidCustomDistance;
    return Scaffold(
      backgroundColor: colorScheme.brightness == Brightness.light
          ? const Color(0xFFF5F4EF)
          : colorScheme.surface,
      appBar: AppBar(
        title: Text(
          'Plan ${widget.activity.isEmpty ? 'Activity' : widget.activity[0].toUpperCase() + widget.activity.substring(1).toLowerCase()}',
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        backgroundColor: colorScheme.brightness == Brightness.light
            ? const Color(0xFFF5F4EF)
            : colorScheme.surface,
        elevation: 0,
      ),
      bottomNavigationBar: Padding(
        padding:
            EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                  AppSpacing.xl, AppSpacing.md, AppSpacing.xl, AppSpacing.lg),
              child: Center(
                  heightFactor: 1,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                        maxWidth: AppSizes.contentMaxWidth),
                    child: SizedBox(
                        width: double.infinity,
                        child: ElevatedButton(
                          onPressed: _isGenerating || hasInvalidCustomDistance
                              ? null
                              : _handleGenerateRoutes,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: KaripaPalette.coral,
                            foregroundColor: KaripaPalette.midnight,
                            minimumSize: const Size.fromHeight(54),
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14)),
                            elevation: 0,
                            side: BorderSide.none,
                          ),
                          child: _isGenerating
                              ? const Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    SizedBox(
                                      width: 20,
                                      height: 20,
                                      child: CircularProgressIndicator(
                                          color: KaripaPalette.midnight,
                                          strokeWidth: 2),
                                    ),
                                    SizedBox(width: 12),
                                    Flexible(
                                      child: Text(
                                          'Generating & Ranking Routes...',
                                          style: TextStyle(
                                              fontWeight: FontWeight.bold)),
                                    ),
                                  ],
                                )
                              : const Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Icon(Icons.auto_awesome, size: 20),
                                    SizedBox(width: 8),
                                    Flexible(
                                      child: Text(
                                        'Generate Routes',
                                        style: TextStyle(
                                            fontSize: 16,
                                            fontWeight: FontWeight.bold),
                                      ),
                                    ),
                                  ],
                                ),
                        )),
                  )),
            )),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: EdgeInsets.symmetric(
              horizontal: math.max(
                  AppSpacing.pageMargin(MediaQuery.sizeOf(context).width),
                  (MediaQuery.sizeOf(context).width -
                          AppSizes.contentMaxWidth) /
                      2),
              vertical: AppSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Target Distance Card
              _buildDistanceCard(context),
              const SizedBox(height: 20),

              // Route Preferences Card
              Container(
                padding: const EdgeInsets.all(20),
                decoration: _panelDecoration(context),
                child: Material(
                  color: Colors.transparent,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.tune,
                              color: Theme.of(context).colorScheme.onSurface,
                              size: 22),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              'Route Preferences',
                              style: TextStyle(
                                  fontSize: 17,
                                  fontWeight: FontWeight.bold,
                                  color:
                                      Theme.of(context).colorScheme.onSurface),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      SwitchListTile.adaptive(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Prefer Circular Loop',
                            style: TextStyle(
                                fontWeight: FontWeight.w600, fontSize: 15)),
                        subtitle: const Text(
                            'Start and finish at your current location.',
                            style: TextStyle(fontSize: 12)),
                        value: _preferLoop,
                        onChanged: _isGenerating ? null : _setPreferLoop,
                      ),
                      const Divider(),
                      SwitchListTile.adaptive(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Avoid Major Roads',
                            style: TextStyle(
                                fontWeight: FontWeight.w600, fontSize: 15)),
                        subtitle: const Text('When supported by routing data.',
                            style: TextStyle(fontSize: 12)),
                        value: _avoidMajorRoads,
                        onChanged: _isGenerating ? null : _setAvoidMajorRoads,
                      ),
                      const Divider(),
                      SwitchListTile.adaptive(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Prioritize Sidewalks & Trails',
                            style: TextStyle(
                                fontWeight: FontWeight.w600, fontSize: 15)),
                        subtitle: const Text('When available in map data.',
                            style: TextStyle(fontSize: 12)),
                        value: _preferSidewalks,
                        onChanged: _isGenerating ? null : _setPreferSidewalks,
                      ),
                      if (widget.activity.toLowerCase() == 'cycling') ...[
                        const Divider(),
                        SwitchListTile.adaptive(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Cycling Infrastructure',
                              style: TextStyle(
                                  fontWeight: FontWeight.w600, fontSize: 15)),
                          subtitle: const Text(
                              'Cycling infrastructure may be unavailable in map data',
                              style: TextStyle(fontSize: 12)),
                          value: _preferCyclingLanes,
                          onChanged:
                              _isGenerating ? null : _setPreferCyclingLanes,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              if (_errorMessage == null) const SizedBox(height: 20),
              if (_errorMessage != null)
                Container(
                  key: _errorKey,
                  padding: const EdgeInsets.all(14),
                  margin: const EdgeInsets.only(bottom: 20),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.surfaceContainer,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                        color: Theme.of(context).colorScheme.outline),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.error_outline,
                          color: Theme.of(context).colorScheme.onSurface,
                          size: 20),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Semantics(
                            liveRegion: true,
                            child: Text(
                              _errorMessage!,
                              style: TextStyle(
                                  color:
                                      Theme.of(context).colorScheme.onSurface,
                                  fontSize: 13),
                            )),
                      ),
                    ],
                  ),
                ),

              const SizedBox(height: 24),
            ],
          ),
        ),
      ),
    );
  }

  BoxDecoration _panelDecoration(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return BoxDecoration(
      color: scheme.surface,
      borderRadius: BorderRadius.circular(AppRadii.panel),
      border: Border.all(
          color: scheme.brightness == Brightness.light
              ? const Color(0xFFDDDAD2)
              : scheme.outlineVariant),
    );
  }
}
