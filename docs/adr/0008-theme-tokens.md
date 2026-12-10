# 0008 Demo screens take their paint from theme tokens

> Let your light shine before others.
> — Matthew 5:16

> **Tiny Prayer:** Let the theme carry the light, so a screen never paints its own colors, and a module that is off stays quiet.

The `refuge_ui` demo screens read color, type, spacing, and radius from `ThemeData` and the `RefugeMetrics` extension. Calm Sage is the default. High Contrast is the second example, and swapping the sensory mode rebuilds the `MaterialApp` theme. A disabled module is absent from the rail and from the body, which follows `FeatureConfig` from ADR 0007.
