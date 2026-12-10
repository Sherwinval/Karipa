# Karipa design system

The approved frontend palette applies across the Flutter app. Karipa represents movement, effort, and progress across walking, jogging, running, and cycling. Use the existing Manrope and Inter type system, layout tokens, and official logo artwork.

## Approved base palette

| Token | Hex | Light-mode use |
| --- | --- | --- |
| `merino` | `#F5EEDD` | Page and app bar backgrounds, light navigation tint, and primary action foreground. |
| `warmIvory` | `#E7E5D7` | Standard cards, metric panels, forms, activity rows, sheets, and dialogs. |
| `rockBlue` | `#84B3CE` | Icon and badge highlights, recorded GPS tracks, and dark-mode interaction emphasis. |
| `veniceBlue` | `#16587B` | Primary actions, headings, key metrics, links, control outlines, and planned routes. |
| `softOlive` | `#ADBA5E` | Reserved for small, nonessential supporting details. |
| `sageGreen` | `#869A69` | Low-opacity undertone in decorative dividers. |
| `paleBlue` | `#DCEAF1` | Home hero, occasional feature panels, and light-mode selected surfaces. |
| `ink` | `#203238` | Body text, foregrounds on Rock Blue and Soft Olive, and contrast edges. Also the dark-mode card surface. |

Define color values in [`design_tokens.dart`](../mobile/lib/theme/design_tokens.dart) and map them through [`AppTheme`](../mobile/lib/theme/app_theme.dart). Use Material component themes and semantic roles in screens and widgets. `KaripaColors` supplies feedback and disabled roles that complement `ColorScheme`. Keep most light-mode surfaces Merino or Warm Ivory. Use blue for primary actions and selection, with green reserved for supporting details. Use flat fills and subtle separators for ordinary content. The shared bottom navigation uses the bounded glass treatment below. The opaque colors baked into the supplied logo artwork are part of the asset. The pinned Home header fits both complete images inside one rounded dark backing. The web manifest uses Merino for the pre-Flutter background and browser theme metadata.

## Semantic roles and dark mode

| Role | Material mapping | Light | Dark |
| --- | --- | --- | --- |
| Background | `surface`, scaffold, app bar | Merino | `darkBackground` `#14242D` |
| Card surface | `surfaceContainerLow` and other elevated levels | Warm Ivory | Ink |
| Feature surface | `primaryContainer` and `secondaryContainer` | Pale Blue | `darkFeature` `#223743` |
| Primary / on primary | `primary` / `onPrimary` | Venice Blue / Merino | Rock Blue / Ink |
| Headings | Heading and title text styles | Venice Blue | Pale Blue |
| Key metrics and links | `primary` | Venice Blue | Rock Blue |
| Text primary / text secondary | `onSurface` / `onSurfaceVariant` | Ink / Ink | Pale Blue / `darkSecondaryText` `#BACED5` |
| Contrast on feature surfaces | `onSecondaryContainer` | Ink | Pale Blue |
| Secondary highlights | `secondary` / `onSecondary` | Rock Blue / Ink | Rock Blue / Ink |
| Selected container / foreground | `tertiaryContainer` / `onTertiaryContainer` | Pale Blue / Venice Blue | Dark feature surface with 13% Rock Blue / Pale Blue |
| Control outline | `outline` | `lightOutline` `#60777B` | `darkOutline` `#829BA5` |
| Divider and decorative border | `outlineVariant` | `lightDivider` `#A2AFA8` with 18% Sage | `darkDivider` `#526B75` with 12% Sage |
| Disabled surface / foreground | `KaripaColors.disabledSurface` / `onDisabledSurface` | `lightDisabled` `#D6DAD0` / Ink | `darkDisabled` `#344954` / `darkSecondaryText` |
| Snackbars | `inverseSurface` / `onInverseSurface` | Ink / Merino | Merino / Ink |

The profile theme toggle uses the existing theme service. Standard secondary actions use a neutral surface with primary-colored text and outlines. Activity and recording-mode cards, segmented controls, chips, and enabled switches share the blue selected pair. Use checks, icon shapes, position, or selected semantics to reinforce the color.

### Functional colors

| State | Light | Dark | Treatment |
| --- | --- | --- | --- |
| Error and destructive actions | `#9A332A`, Merino foreground on filled actions | `#FFB4A9`, Ink foreground on filled actions | Explicit error message or destructive verb. |
| Error container | `#F5DDD8` with light error text | `#492A2B` with dark error text | Error icon, label, and contrasting border. |
| Success | `#426238` | `#BAD09A` | Check icon and a message grounded in existing state. |
| Warning | `#755316` | `#EAC581` | Warning icon and an explicit message. |
| Recording | Same foreground as error | Same foreground as error | Recording dot and label. Paused uses its own icon and text. |

Use `KaripaStatusColors` through `ColorScheme` and `KaripaColors`. Preserve disabled semantics and loading labels, explicit state text, selection checks or icon shapes, and visible focus. Do not infer accuracy, safety, or persistence from a color.

### Contrast

Check at least **4.5:1** for ordinary text and **3:1** for large text and meaningful control graphics. Use the control outline for interactive boundaries and the quieter divider for decorative separation. [WCAG text contrast](https://www.w3.org/WAI/WCAG22/Understanding/contrast-minimum.html) · [Flutter accessibility](https://docs.flutter.dev/ui/accessibility).

| Pair | Ratio | Use |
| --- | --- | --- |
| Merino / Venice Blue | 6.68:1 | Light primary buttons and planned route casing. |
| Venice Blue / Warm Ivory | 6.11:1 | Card headings, metrics, and links. |
| Venice Blue / Pale Blue | 6.29:1 | Light feature headings and links. |
| Ink / Rock Blue | 5.92:1 | Small icon highlights, dark primary actions, and recorded-track casing. |
| Pale Blue / dark selected surface | 7.93:1 | Dark selected labels and icons. |
| Rock Blue / dark feature | 5.50:1 | Dark links and emphasized metrics. |
| Pale Blue / Ink | 10.85:1 | Dark card text. |
| Light outline / Warm Ivory | 3.75:1 | Light input and switch boundaries. |
| Dark outline / dark feature | 4.24:1 | Dark control boundaries on feature panels. |

Rock Blue on the dark feature surface stays at 4.58:1 with the focused link state layer. Enabled switches use a blue outline around their selected fill. Check graphic contrast separately from text contrast.

## Bottom navigation glass

Use the shared `MainNavigationBar` for Home, Leaderboard, History, and Profile. Keep all four labels visible, preserve the existing callbacks and selected semantics, and use the existing two-row layout when the labels need more room. Keep each destination at least 48 logical pixels wide and tall.

The bar is one rounded surface inset 12 logical pixels horizontally and 8 above the bottom safe area. `KaripaNavigationMaterial` supplies a translucent Merino and Warm Ivory mix in light mode and a translucent blue and Ink mix in dark mode. One 14-sigma backdrop blur is clipped to the rounded bounds. The rim catches light along two fine strokes, and the surface carries a faint blue reflection, an offset shadow, and a translucent blue icon pill. High-contrast mode keeps the same geometry and foregrounds with an opaque fill. The treatment is static and respects reduced motion without requiring an animation.

Use the scaffold's measured bottom padding as scroll clearance so content can pass behind the glass and the final item can scroll fully above it. Apply that height once. Keep fixed controls above the measured bar and let the scaffold handle keyboard resizing. The rounded surface consumes taps inside its bounds. Check normal text at 4.5:1 and icons at 3:1 against the composited tint, including very bright and dark content beneath it.

## Typography

Existing `google_fonts` supplies Manrope and Inter; no package or font asset was added. Manrope provides expressive headings and prominent statistics, while Inter handles route information, body copy, and controls. Type sizes are logical pixels and scale with user settings.

| Theme styles | Font / weight | Size | Use |
| --- | --- | --- | --- |
| `displayLarge/Medium/Small` | Manrope 800 | 48 / 40 / 36 | Dashboard headline, wordmark treatment, major metrics |
| `headlineLarge/Medium/Small` | Manrope 800 | 32 / 28 / 24 | Screen/section titles and standard metric value |
| `titleLarge/Medium/Small` | Inter 700 | 22 / 18 / 16 | Route/card headings and compact titles |
| `bodyLarge/Medium/Small` | Inter 400 | 18 / 16 / 14 | Main, supporting, and explanatory content |
| `labelLarge/Medium/Small` | Inter 700 / 600 / 600 | 16 / 14 / 14 | Actions, navigation, badges, units |

Manrope line height is 1.15 with restrained negative tracking; Inter line height is 1.4. Metric tiles use tabular figures where supported. `prominent: true` uses a 40-pixel value; ordinary tiles use 24-pixel values. Both use a standard card surface and primary-colored value. Units are separate readable lines to avoid compressing large values into small half-width cards. Do not shrink user text or use ellipsis to hide workout values.

The app retains its existing Google Fonts runtime loading behavior. Component tests call `AppTheme.buildTheme(useGoogleFonts: false)` to keep network access out of the harness; Flutter test fonts are not an actual Manrope/Inter visual proof. Font bundling/offline guarantees require separate asset approval and testing.

## Spacing, shape, and layout

| Tokens | Values / guidance |
| --- | --- |
| `AppSpacing` | 4, 8, 12, 16, 24, 32, 48 |
| `pageMargin(width)` | 16 below 360 logical pixels, 24 otherwise |
| Control / panel / card radii | 12 / 16 / 24 |
| Buttons | Minimum 56 high, 48 wide; vertical padding lets long/scaled text grow |
| Other touch targets | At least 48 by 48 |
| Navigation | 80-pixel theme baseline, visible labels; review larger text in each screen |
| Content maximum | Suggested 640-pixel centered column for expanded layouts |
| Cards / metric padding | 16, or 24 for explanatory feedback |
| Map overlays | Opaque approved neutral, 12-pixel insets, 48-pixel recenter control |

Use `SafeArea`, constraint-based widths, `Expanded`/`Flexible`, `Wrap`, and scrollable content at the screen boundary. New components have no fixed text height. Route metrics and button contents wrap; badges accept finite-width constraints. Activity cards need a bounded width. Map preview slots need a caller-supplied finite height.

A reusable component cannot fix an unconstrained parent Row or fixed-height screen. Legacy screen layouts still need review when migrated. Do not claim full-screen accessibility from isolated component checks.

## Shared components and adoption

| Component | Contract / behavior |
| --- | --- |
| `KaripaButton` / `.secondary` | Label, optional icon, existing nullable callback; caller-owned `isLoading` disables interaction and adds an in-progress description. No async work or navigation inside. |
| `MetricTile` | Label, value, optional unit and icon, and optional `prominent` sizing. One combined semantics label, no live timer announcements. No metric calculations. |
| `StatusBadge` | Text and optional icon with an opaque feature surface. Wraps text under finite constraints. |
| `ActivitySelectionCard` | Label, optional description, existing icon, selected state, nullable callback; renders a check and selected/button semantics. No mode changes inside. |
| `RouteRecommendationCard` | Caller-formatted distance/duration/suitability/explanation, optional recommendation badge and map slot, nullable action; never computes scores or owns route navigation. |
| `SectionHeading` | Title with heading semantics and optional subtitle. |
| `KaripaFeedback` | Information/success/warning/error/empty kind selects an icon; title/message and optional labelled recovery callback supply real meaning. |
| `KaripaProgress` | Supplied operation label and optional real 0–1 value. Null means indeterminate. Reduced motion replaces an indeterminate animation with a static hourglass, not a fabricated percentage. |
| `RouteMapWidget` | Caller supplies points, location, zoom, and interactivity. Uses shared presentation for lines, markers, and recenter control. |

The theme also styles Filled/Elevated/Outlined/Text/Icon buttons, AppBar, Card, inputs, NavigationBar, BottomNavigationBar, chips, progress, FAB, checkbox, switch, divider, snackbar, and text selection. Native Material components provide keyboard/focus behavior; no duplicate navigation component or state framework was introduced. [Flutter ColorScheme roles](https://api.flutter.dev/flutter/material/ColorScheme-class.html).

## Maps

`MapPolylineStyle` uses an opaque Venice Blue planned route with Merino casing and a Rock Blue recorded track with Ink casing in both themes. The start marker uses Rock Blue with an Ink ring and origin symbol. The finish marker uses Venice Blue with a Merino ring and flag. Current position uses Merino with a Venice Blue ring and location symbol. The recenter control and empty tile background inherit neutral theme surfaces. Preserve geographic tiles, attribution where provided, map geometry, camera and controller behavior, and GPS ownership.

Compare both tracks over roads, parks, water, tile labels, and overlap on a supported device. Contrast between a line and its casing can be measured independently of the varying tile background.
