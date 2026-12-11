# Karipa UI foundation

Karipa is the project, technical, and user-facing identity.
Represent walking, jogging, running, and cycling equally.
Use blue for primary interaction and route guidance. Across the route and activity flow, use olive for existing activity icons, recommendation badges, and scoped secondary choices, and Sage Green for supporting details. Keep the shared layouts for Home and open Profile sections, and the shared glass navigation. The [approved design system](karipa-design-system.md) defines the current hero, palette, and contrast checks for both themes.

Use the [transparent Flutter artwork](karipa-design-system.md#flutter-brand-artwork) with its original proportions and negative space. `KaripaLogo` displays the Sage symbol and the appropriate wordmark with one semantic label, directly over the theme surface.
Splash uses the themed page surface, official lockup, and primary-colored loading indicator.
Typography: existing Manrope headings and Inter body styles.
Spacing: existing 4/8/12/16/24/32/48 logical-pixel tokens.
Corners: existing 12px controls, 16px panels, and 24px cards.
Maintain 48px touch targets, readable contrast, safe areas, and text scaling.
Respect reduced motion; preserve the existing dark-mode toggle.
Future stages should reuse these foundations without changing business logic.
