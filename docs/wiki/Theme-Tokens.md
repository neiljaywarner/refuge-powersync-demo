# Theme Tokens (`RefugeMetrics` & `SensoryMode`)

> **Code:** [`lib/src/ui/refuge_theme.dart`](../../lib/src/ui/refuge_theme.dart) · [`test/refuge_theme_test.dart`](../../test/refuge_theme_test.dart) · **ADR:** [`docs/adr/0008-theme-tokens.md`](../adr/0008-theme-tokens.md)  
> **Cross-Repo Companion:** [`Proposed Offer & JSON Exporter` (`refuge-demo`)](https://github.com/neiljaywarner/refuge-demo/blob/main/docs/wiki/Proposed-Offer-and-JSON-Exporter.md)

Theme tokens separate **what a screen is structured to do** from **how it looks**. Instead of hardcoding colors, spacing numbers, or corner radii inside individual widgets, screens read named tokens (`RefugeMetrics` + `SensoryMode`).

---

## 1. Non-Technical Guide (Art, Visual Design, Product & Business)

### Visual Design, Art Direction & Sensory Accessibility
- **Two deliberate sensory presets out of the box:**
  - **Calm Sage (`SensoryMode.sage`, default):** Generous breathing room (`pad: 16`, `gap: 12`) and soft rounded cards (`radius: 16`) reduce visual crowding and harsh edges for neurodivergent visitors and everyday reading.
  - **High Contrast (`SensoryMode.contrast`):** Tighter spacing (`pad: 8`, `gap: 8`) and crisp **square corners (`radius: 0`)** pair with sharp contrast pairs so low-vision readers and harsh-glare mobile environments retain clean visual boundaries.
- **No accidental style drift:** Designers and artists change one palette/spacing preset table instead of hunting through dozens of screen files for stray `16px` margins or hex colors.

### Product & Business Value ("One Codebase, Many Communities")
- **White-label economics at `$49/mo`:** Whether a prospect is a maker collective, a study group (`bemademo`), a golf club, or a running club, onboarding a new community changes **theme + feature config**, never forked app code.
- **Faster sales customization:** A sales engineer can demo Calm Sage vs High Contrast live in one toggle without rebuilding binaries or risking layout breakage.
- **Consistent brand safety:** Disabled modules (per `FeatureConfig` / `ADR 0007`) drop cleanly out of navigation without leaving orphan whitespace because spacing comes from shared layout tokens (`gapBox`, `pagePadding`).

---

## 2. Technical Architecture

```mermaid
flowchart LR
    UI["package:refuge_ui<br/>SensoryMode + SensoryThemeData.getTheme(mode)"] --> Build["refugeTheme(mode)<br/>lib/src/ui/refuge_theme.dart"]
    Metrics["RefugeMetrics presets<br/>sage (16/12/16) · contrast (8/8/0)"] --> Build
    Build --> Provider["sensoryModeProvider (Riverpod StateProvider)<br/>rebuilds MaterialApp.theme"]
    Provider --> Screens["Screens call RefugeMetrics.of(context)<br/>(never raw numbers or inline hex)"]
```

### `RefugeMetrics` Token Contract (`ThemeExtension<RefugeMetrics>`)

| Token / Getter | `SensoryMode.sage` | `SensoryMode.contrast` | Purpose in Screens |
| :--- | :---: | :---: | :--- |
| `pad` / `pagePadding` | `16` / `EdgeInsets.all(16)` | `8` / `EdgeInsets.all(8)` | Outer page inset |
| `nestedPadding` | `EdgeInsets.only(left: 16)` | `EdgeInsets.only(left: 8)` | Reply indentation under a parent post |
| `gap` / `gapBox` | `12` / `SizedBox(height: 12)` | `8` / `SizedBox(height: 8)` | Vertical spacing between sections |
| `chipPadding` | `EdgeInsets.only(right: 12)` | `EdgeInsets.only(right: 8)` | Trailing spacing beside the sync chip |
| `radius` / `corner` | `16` / `BorderRadius.circular(16)` | `0` / `BorderRadius.zero` | Card and panel corners |
| `copyWith` / `lerp` | Numeric override & linear blend | Numeric override & linear blend | Smooth theme transitions inside `AnimatedTheme` |

### Fail-Fast Lookup & Widget Testing Note
- `RefugeMetrics.of(context)` reads `Theme.of(context).extension<RefugeMetrics>()` and throws a clear `StateError('RefugeMetrics is missing from the theme')` if a widget tree forgets to install `refugeTheme(...)`.
- **Test subtlety (`AnimatedTheme`):** When pumping a second `MaterialApp` without `RefugeMetrics` inside the same `testWidgets`, give it a distinct `Key` (e.g., `Key('no-metrics')`). Otherwise Flutter reuses the existing `AnimatedTheme` state whose `lerp(..., t: 0)` still retains the previous `RefugeMetrics` instance on the first frame.
