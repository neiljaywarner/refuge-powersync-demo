# 0007 Feature modules are a typed config

> Commit your work to the Lord, and your plans will be established.
> — Proverbs 16:3

> **Tiny Prayer:** Keep each module honest: what is switched off should neither appear nor sync, and what is shared should stay available to the people it is for.

Courses, community, direct messages, and comments are flags on `FeatureConfig`. A disabled module is left out of the rail and out of `syncTables`. Turning community off also turns off messages and comments.

## Enforcement Boundary (Client Schema vs. PowerSync Server)

1. **Navigation & Upload Gate:** `ModuleRail` reads `navLabels`, and M3 (`#3`) consumes `FeatureConfig.syncTables` in `schemaFor` (client SQLite `Schema`) and `planGatewayWrite` (upload queue allowlist), so `FeatureConfig.coursesOnly` defines zero community SQLite tables and rejects community CRUD uploads on the client.
2. **Server Sync Rules:** The checked-in `infra/powersync/sync-config.yaml` defines the full community demo stream (`sanctuary_spaces`, `sanctuary_reflections`, `sanctuary_comments`, `direct_messages`). Any production or strict courses-only deployment must swap in a tenant `sync-config.yaml` that omits those buckets server-side rather than shipping community queries to disabled clients.
