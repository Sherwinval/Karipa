part of 'profile_screen.dart';

// Presentation shares the screen library; lifecycle and state stay on the State.
extension _ProfileView on _ProfileScreenState {
  Widget _buildProfileScreen(BuildContext context) {
    final authService = Provider.of<AuthService>(context);
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final units = context.watch<UnitPreferences>();
    if (_renderedUnitSystem != units.system) {
      _syncControllersToDraft(units);
    }

    final pageColor = theme.brightness == Brightness.light
        ? Color.alphaBlend(colorScheme.surfaceContainer.withValues(alpha: 0.24),
            colorScheme.surface)
        : colorScheme.surface;
    final headerInset =
        AppSpacing.pageMargin(MediaQuery.sizeOf(context).width) - AppSpacing.sm;

    return MainSection(
      backgroundColor: pageColor,
      appBar: AppBar(
        automaticallyImplyLeading: MainTabScope.maybeOf(context) == null,
        title: const Text('Profile',
            style: TextStyle(fontWeight: FontWeight.bold)),
        backgroundColor: pageColor,
        elevation: 0,
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.sm, vertical: AppSpacing.lg),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Padding(
                padding: EdgeInsets.symmetric(horizontal: headerInset),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Semantics(
                      button: authService.isAuthenticated,
                      label: _photoSaving
                          ? 'Saving profile photo'
                          : 'Change profile photo',
                      child: Tooltip(
                          message: 'Change profile photo',
                          child: InkWell(
                            onTap: authService.isAuthenticated && !_photoSaving
                                ? _changeProfilePhoto
                                : null,
                            customBorder: const CircleBorder(),
                            child: SizedBox(
                                width: 72,
                                height: 72,
                                child: Stack(children: [
                                  Container(
                                      width: 72,
                                      height: 72,
                                      decoration: BoxDecoration(
                                          color: colorScheme.surfaceContainer,
                                          shape: BoxShape.circle,
                                          image: _profilePhotoBytes == null
                                              ? null
                                              : DecorationImage(
                                                  image: MemoryImage(
                                                      _profilePhotoBytes!),
                                                  fit: BoxFit.cover)),
                                      child: _profilePhotoBytes == null
                                          ? Icon(Icons.person_outline,
                                              size: 36,
                                              color:
                                                  colorScheme.onSurfaceVariant)
                                          : null),
                                  if (authService.isAuthenticated)
                                    Positioned(
                                        right: 0,
                                        bottom: 0,
                                        child: CircleAvatar(
                                            radius: 14,
                                            backgroundColor:
                                                colorScheme.surfaceContainer,
                                            child: _photoSaving
                                                ? const SizedBox(
                                                    width: 16,
                                                    height: 16,
                                                    child:
                                                        CircularProgressIndicator(
                                                            strokeWidth: 2))
                                                : Icon(
                                                    Icons.camera_alt_outlined,
                                                    size: 16,
                                                    color: colorScheme
                                                        .onSurface))),
                                ])),
                          )),
                    ),
                    const SizedBox(width: AppSpacing.lg),
                    Expanded(
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                          Text(
                              authService.isGuest
                                  ? 'Guest'
                                  : (authService.name ?? 'Karipa Athlete'),
                              style: theme.textTheme.titleLarge),
                          const SizedBox(height: AppSpacing.xs),
                          Text(
                              authService.isAuthenticated
                                  ? 'Signed in'
                                  : 'Guest account',
                              style: theme.textTheme.bodySmall?.copyWith(
                                  color: colorScheme.onSurfaceVariant)),
                          if (authService.isAuthenticated)
                            TextButton(
                                onPressed: () => _editProfileName(authService),
                                child: const Text('Edit name')),
                          if (authService.isGuest)
                            TextButton(
                                onPressed: () {
                                  authService.logout();
                                  Navigator.pushNamedAndRemoveUntil(
                                      context, '/login', (route) => false);
                                },
                                child: const Text('Sign In')),
                        ])),
                  ],
                )),
            const SizedBox(height: AppSpacing.xl),

            _ProfileSurface(
                child: _buildMeasurementsSection(
                    authService, theme, colorScheme, units)),
            const SizedBox(height: 20),
            _ProfileSurface(
                child: _buildUnitSystemSection(units, theme, colorScheme)),
            const SizedBox(height: 20),

            _ProfileSurface(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                  Text('Activity & account',
                      style: theme.textTheme.titleMedium),
                  const SizedBox(height: AppSpacing.sm),
                  ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.history),
                      title: const Text('Activity History'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () {
                        final scope = MainTabScope.maybeOf(context);
                        if (scope != null) {
                          scope.select(2);
                        } else {
                          Navigator.pushNamed(context, '/activity_history');
                        }
                      }),
                  Divider(
                      height: 1,
                      indent: AppSizes.icon + AppSpacing.xxl,
                      color: colorScheme.onSurface.withValues(alpha: 0.12)),
                  ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.person_outline),
                      title: const Text('Account status'),
                      subtitle: Text(authService.isAuthenticated
                          ? 'Signed in'
                          : 'Guest session')),
                  Divider(
                      height: 1,
                      indent: AppSizes.icon + AppSpacing.xxl,
                      color: colorScheme.onSurface.withValues(alpha: 0.12)),
                  const ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(Icons.info_outline),
                      title: Text('About Karipa'),
                      subtitle: Text('v1.0.0')),
                ])),
            const SizedBox(height: 24),

            // Logout / Exit Button
            Padding(
                padding: EdgeInsets.symmetric(horizontal: headerInset),
                child: OutlinedButton.icon(
                  onPressed: () async {
                    final confirm = await showDialog<bool>(
                      context: context,
                      builder: (ctx) => AlertDialog(
                        title: Text(authService.isGuest
                            ? 'Exit Guest Mode?'
                            : 'Log Out?'),
                        content: Text(authService.isGuest
                            ? 'Are you sure you want to exit guest mode and return to sign in?'
                            : 'Are you sure you want to sign out of Karipa?'),
                        actions: [
                          TextButton(
                              onPressed: () => Navigator.pop(ctx, false),
                              child: const Text('Cancel')),
                          ElevatedButton(
                            style: ElevatedButton.styleFrom(
                                backgroundColor: KaripaPalette.coral,
                                foregroundColor: KaripaPalette.midnight),
                            onPressed: () => Navigator.pop(ctx, true),
                            child: Text(authService.isGuest
                                ? 'Exit Guest Mode'
                                : 'Log Out'),
                          ),
                        ],
                      ),
                    );

                    if (confirm == true) {
                      await authService.logout();
                      if (context.mounted) {
                        Navigator.pushNamedAndRemoveUntil(
                            context, '/login', (route) => false);
                      }
                    }
                  },
                  style: OutlinedButton.styleFrom(
                      foregroundColor: colorScheme.onSurface,
                      minimumSize: const Size.fromHeight(AppSizes.buttonHeight),
                      side: BorderSide(color: colorScheme.outlineVariant)),
                  icon: const Icon(Icons.logout, size: 20),
                  label: Text(
                    authService.isGuest ? 'Exit Guest Mode' : 'Sign Out',
                    style: const TextStyle(
                        fontWeight: FontWeight.bold, fontSize: 15),
                  ),
                )),
          ]),
        ),
      ),
    );
  }

  Widget _buildUnitSystemSection(
    UnitPreferences units,
    ThemeData theme,
    ColorScheme colorScheme,
  ) {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('Preferences', style: theme.textTheme.titleMedium),
      const SizedBox(height: AppSpacing.md),
      Text('Units', style: theme.textTheme.labelLarge),
      const SizedBox(height: AppSpacing.xs),
      Text('${units.distanceUnit} · ${units.heightUnit} · ${units.weightUnit}',
          style: theme.textTheme.bodySmall
              ?.copyWith(color: colorScheme.onSurfaceVariant)),
      const SizedBox(height: AppSpacing.md),
      LayoutBuilder(builder: (context, constraints) {
        final vertical = constraints.maxWidth < 340 &&
            MediaQuery.textScalerOf(context).scale(14) > 18;
        return SegmentedButton<UnitSystem>(
          style: const ButtonStyle(
            minimumSize: WidgetStatePropertyAll(Size(48, 48)),
          ),
          direction: vertical ? Axis.vertical : Axis.horizontal,
          segments: const [
            ButtonSegment(value: UnitSystem.metric, label: Text('Metric')),
            ButtonSegment(value: UnitSystem.imperial, label: Text('Imperial')),
          ],
          selected: {units.system},
          onSelectionChanged: (selection) => _changeUnitSystem(selection.first),
        );
      }),
      const _ProfileDisclosure(
          title: 'About display units',
          details:
              'Choose how distances and profile measurements are displayed. Saved values remain unchanged. Imperial height is shown in decimal feet.'),
      Consumer<ThemeService>(
          builder: (context, themeService, _) => SwitchListTile(
              contentPadding: EdgeInsets.zero,
              secondary: const Icon(Icons.dark_mode_outlined),
              title: const Text('Dark mode'),
              value: themeService.isDarkMode,
              onChanged: themeService.toggleTheme)),
    ]);
  }
}
