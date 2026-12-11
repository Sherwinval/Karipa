# Karipa UI foundation

Karipa is the project, technical, and user-facing identity.
Represent walking, jogging, running, and cycling equally.
Light mode uses Merino for pages and navigation, Warm Ivory for cards, and Venice Blue for primary actions. The light Home hero uses Venice Blue with a Pale Blue primary action. Home and Profile share their structure across themes. Use blue for selected controls and the shared glass navigation. Keep Olive and Sage in supporting roles. Dark mode uses Ink-derived surfaces and neutral-light text, with Rock Blue for interaction and key metrics. Use shared `ColorScheme` and `KaripaColors` roles. Exact values, status exceptions, and checked contrast pairs are in the [approved design system](karipa-design-system.md).

Official assets: mobile/assets/branding/karipa-logo.png and karipa-wordmark.png.
Both PNGs are fully opaque, with baked-in textured dark backgrounds.
Preserve artwork, backgrounds, aspect ratios, and internal whitespace.
Never crop, recolor, stretch, or remove the official backgrounds.
KaripaLogo provides the emblem and optional wordmark with one semantic label.
Splash uses the themed page surface, official lockup, and primary-colored loading indicator.
Typography: existing Manrope headings and Inter body styles.
Spacing: existing 4/8/12/16/24/32/48 logical-pixel tokens.
Corners: existing 12px controls, 16px panels, and 24px cards.
Maintain 48px touch targets, readable contrast, safe areas, and text scaling.
Respect reduced motion; preserve the existing dark-mode toggle.
Future stages should reuse these foundations without changing business logic.
