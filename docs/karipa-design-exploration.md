# Karipa design exploration

This Phase 0 document records the 2026-10-10 UI exploration. It assessed presentation and contrast options before implementation. The [approved Karipa design system](karipa-design-system.md) supplies the current palette, map styling, and component roles. Phase 0 covered discovery and proposals. Its validation scope is in the [Phase 0 report](frontend-phase0-report.md).

## Cohesive UI language

- **Type:** retain existing Inter for labels/body and Manrope for headings and large metrics. Proposed body 16, secondary labels 14, screen headings 24–28, primary workout values 36–48 logical pixels with 600–800 weight. Prefer tabular figures where supported. Keep units adjacent and smaller but readable. Do not add a font dependency or asset in Phase 0.
- **Information:** show activity, target distance, and existing preference/suitability values in a consistent order. Pace uses min/km for walking/jogging/running; cycling speed uses km/h. Explicitly label calorie expenditure and remaining completion time as estimates. Missing values stay unavailable, never fabricated zeroes.
- **Activity identity:** use existing Material walking, running, and cycling icons, always with text. Jogging/running may share a movement icon; their labels carry the distinction. Give all four choices equal area, contrast, and prominence.
- **Spacing/radii:** propose a 4/8/12/16/24/32 scale; page padding 16 on compact widths and 24 where space permits. Retain 24 card and 16 input corners initially. Use 16 for buttons and pills only for compact statuses. Avoid ornamental nesting of cards.
- **Controls:** minimum 48 logical-pixel targets; aim for 56-pixel primary workout buttons. Keep pause/finish distinguishable and preserve existing confirmation callbacks. Use existing button types/component themes, not a new design library.
- **Cards/overlays:** use flat cards, modest borders, and little elevation. Keep map overlays opaque with clear text and unobstructed attribution. Loading states describe the current operation without invented percentages. Empty states explain the next existing action. Error states preserve actual messages and supported recovery options.
- **Motion:** restrained 150–250 ms color/selection transitions where useful. Respect platform reduced-motion settings; remove nonessential movement. Do not animate every timer tick or repeatedly announce live values.
- **Responsive behavior:** use constraints, wrapping metric groups and scrollable content; account for safe areas, keyboard, landscape, and large text. No fixed-height text containers or disabled text scaling to force a fit. Test 320/360/412 logical-pixel widths and 100/150/200% text scaling.

## Historical Phase 1 proposal

Phase 0 proposed consolidating the existing Material 3 theme, sharing presentation components that accept existing callbacks and data, and checking a representative screen and workout metrics at compact widths with enlarged text. It called for focused component and accessibility tests, deterministic visual comparisons, and protected-path review. The splash smoke-test timer was a separate issue. Save state, GPS, guest persistence, navigation architecture, and route suitability remained integration-owner questions.

Needed references: full approved Chapter 1/2, usability/evaluation rubric, supported platform/device and minimum OS targets, approved Figma/screenshots if any, and a future logo/asset brief. None should be invented from the academic title or supplied feature list.
