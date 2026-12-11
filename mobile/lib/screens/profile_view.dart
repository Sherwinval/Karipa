part of 'profile_screen.dart';

// Presentation shares the screen library; lifecycle and state stay on the State.
extension _ProfileView on _ProfileScreenState {
  Widget _buildProfileScreen(BuildContext context) {
    final authService = Provider.of<AuthService>(context);
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final light = theme.brightness == Brightness.light;
    final units = context.watch<UnitPreferences>();
    if (_renderedUnitSystem != units.system) {
      _syncControllersToDraft(units);
    }

    final pageColor = colorScheme.surface;
    final pageMargin = AppSpacing.pageMargin(MediaQuery.sizeOf(context).width);
    final dividerColor = light
        ? KaripaLightSurfaces.supportingBorder
        : colorScheme.outlineVariant;
    Widget section(Widget content) =>
        Material(type: MaterialType.transparency, child: content);
    final sectionDivider = Divider(
      height: AppSpacing.xl,
      thickness: 1,
      color: dividerColor,
    );

    return MainSection(
      backgroundColor: pageColor,
      appBar: AppBar(
        automaticallyImplyLeading: MainTabScope.maybeOf(context) == null,
        titleSpacing: pageMargin,
        title: const Text('Profile',
            style: TextStyle(fontWeight: FontWeight.bold)),
        backgroundColor: pageColor,
        elevation: 0,
      ),
      body: SafeArea(
        bottom: false,
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(pageMargin, AppSpacing.lg, pageMargin,
              AppSpacing.lg + MediaQuery.paddingOf(context).bottom),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            section(_buildIdentity(context, authService)),
            sectionDivider,

            section(_buildMeasurementsSection(
                authService, theme, colorScheme, units)),
            sectionDivider,
            section(_buildUnitSystemSection(units, theme, dividerColor)),
            sectionDivider,

            section(Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('Activity & account',
                      style: theme.textTheme.titleMedium),
                  const SizedBox(height: AppSpacing.sm),
                  ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const _ProfileSettingsIcon(Icons.history),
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
                  ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.person_outline),
                      title: const Text('Account status'),
                      subtitle: Text(authService.isAuthenticated
                          ? 'Signed in'
                          : 'Guest session')),
                  const ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(Icons.info_outline),
                      title: Text('About Karipa'),
                      subtitle: Text('v1.0.0')),
                ])),
            const SizedBox(height: AppSpacing.xl),

            // Logout / Exit Button
            OutlinedButton.icon(
              onPressed: () async {
                final confirm = await showDialog<bool>(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    title: Text(
                        authService.isGuest ? 'Exit Guest Mode?' : 'Log Out?'),
                    content: Text(authService.isGuest
                        ? 'Are you sure you want to exit guest mode and return to sign in?'
                        : 'Are you sure you want to sign out of Karipa?'),
                    actions: [
                      TextButton(
                          onPressed: () => Navigator.pop(ctx, false),
                          child: const Text('Cancel')),
                      ElevatedButton(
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
                  minimumSize: const Size.fromHeight(AppSizes.buttonHeight)),
              icon: const Icon(Icons.logout, size: 20),
              label: Text(
                authService.isGuest ? 'Exit Guest Mode' : 'Sign Out',
                style:
                    const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
              ),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _buildIdentity(
    BuildContext context,
    AuthService authService,
  ) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final enlarged = MediaQuery.textScalerOf(context).scale(14) > 18;
    final compactName = enlarged && MediaQuery.sizeOf(context).width < 360;
    final portrait = BoxDecoration(
      color: scheme.surfaceContainerLow,
      shape: BoxShape.circle,
      image: _profilePhotoBytes == null
          ? null
          : DecorationImage(
              image: MemoryImage(_profilePhotoBytes!), fit: BoxFit.cover),
    );
    final portraitIcon = _profilePhotoBytes == null
        ? Icon(Icons.person_outline, size: 36, color: scheme.primary)
        : null;
    final avatar = Semantics(
      button: authService.isAuthenticated,
      label: _photoSaving ? 'Saving profile photo' : 'Change profile photo',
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
              Ink(
                  width: 72,
                  height: 72,
                  decoration: portrait,
                  child: portraitIcon),
              if (authService.isAuthenticated)
                Positioned(
                  right: 0,
                  bottom: 0,
                  child: CircleAvatar(
                    radius: 14,
                    backgroundColor: scheme.primary,
                    child: _photoSaving
                        ? SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: scheme.onPrimary,
                            ),
                          )
                        : Icon(
                            Icons.camera_alt_outlined,
                            size: 16,
                            color: scheme.onPrimary,
                          ),
                  ),
                ),
            ]),
          ),
        ),
      ),
    );
    final actionStyle = TextButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm));
    final identity = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          authService.isGuest
              ? 'Guest'
              : (authService.name ?? 'Karipa Athlete'),
          style: compactName
              ? theme.textTheme.titleLarge?.copyWith(fontSize: 20)
              : theme.textTheme.titleLarge,
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          authService.isAuthenticated ? 'Signed in' : 'Guest account',
          style: theme.textTheme.bodySmall
              ?.copyWith(color: scheme.onSurfaceVariant),
        ),
        if (authService.isAuthenticated)
          TextButton(
            style: actionStyle,
            onPressed: () => _editProfileName(authService),
            child: const Text('Edit name'),
          ),
        if (authService.isGuest)
          TextButton(
            style: actionStyle,
            onPressed: () {
              authService.logout();
              Navigator.pushNamedAndRemoveUntil(
                  context, '/login', (route) => false);
            },
            child: const Text('Sign In'),
          ),
      ],
    );
    return Row(
      crossAxisAlignment:
          enlarged ? CrossAxisAlignment.start : CrossAxisAlignment.center,
      children: [
        avatar,
        SizedBox(width: enlarged ? AppSpacing.sm : AppSpacing.lg),
        Expanded(child: identity)
      ],
    );
  }

  Widget _buildUnitSystemSection(
    UnitPreferences units,
    ThemeData theme,
    Color dividerColor,
  ) {
    final colorScheme = theme.colorScheme;
    final light = theme.brightness == Brightness.light;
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
          style: SegmentedButton.styleFrom(
            backgroundColor: colorScheme.surface,
            foregroundColor: colorScheme.onSurface,
            selectedBackgroundColor: colorScheme.tertiaryContainer,
            selectedForegroundColor: colorScheme.onTertiaryContainer,
            side: BorderSide(
                color: light ? colorScheme.primary : colorScheme.outline),
          ).copyWith(
            minimumSize:
                const WidgetStatePropertyAll(Size.square(AppSizes.touchTarget)),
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
      Divider(height: AppSpacing.md, thickness: 1, color: dividerColor),
      Consumer<ThemeService>(
          builder: (context, themeService, _) => SwitchListTile(
              contentPadding: EdgeInsets.zero,
              inactiveThumbColor: colorScheme.primary,
              inactiveTrackColor: colorScheme.surface,
              secondary: const _ProfileSettingsIcon(Icons.dark_mode_outlined),
              title: const Text('Dark mode'),
              value: themeService.isDarkMode,
              onChanged: themeService.toggleTheme)),
    ]);
  }
}
