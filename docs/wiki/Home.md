# Wiki

Index for the public MIT PowerSync demo.

## Read first

- [README](../../README.md) — how to resolve packages, run Serverpod + Flutter checks, and interpret environment boundaries
- [Serverpod Backend TL;DR](../serverpod-backend-tldr.md) — `POST /api/auth/token`, transactional `POST /batch`, `GET /healthz`, and PowerSync OE wiring
- [Serverpod Preprod Runbook](../runbooks/serverpod-preprod.md) — `serverpod/compose.yaml` (`refuge_ps_serverpod`), TLS, and credential rotation
- [Theme Tokens (Art, Product, Business & Technical)](./Theme-Tokens.md) — why `RefugeMetrics` & `SensoryMode` exist for visual craft, sensory safety, white-labeling, and Flutter `ThemeExtension`
- [Proposed Offer & JSON Exporter (`refuge-demo`)](https://github.com/neiljaywarner/refuge-demo/blob/main/docs/wiki/Proposed-Offer-and-JSON-Exporter.md) — single-source `$49/mo (proposed)` & `Coming soon` contract shared across Dart and web
- [Glossary](../../GLOSSARY.md) — Sanctuary, Edition 3, DeterministicId, personas
- [Status](../../status.md) — grade, merged proof summary (`#71`, `#79`), and deployed vs pending boundaries
- [Agent notes](../../AGENTS.md) — file cap, no Mongo, no Supabase, no production Caddy edits

## Decisions

1. [Self-hosted Postgres 16, zero Supabase, isolated MIT demo](../adr/0001-option2-self-hosted-vps.md)
2. [PowerSync Open Edition postgresql storage, not MongoDB](../adr/0002-postgres-powersync-storage-no-mongodb.md)
3. [Forgejo hosted pub consumption](../adr/0003-forgejo-private-pub-consumption.md)
4. [Deterministic client ids (#977)](../adr/0004-deterministic-id-offline-idempotency.md)
5. [Pure-Dart auth/CRUD gateway and Dart-first proofs](../adr/0005-dart-first-tooling-and-bdd-verification.md)
6. [Parallel Serverpod backend](../adr/0006-parallel-serverpod-backend.md)
7. [Feature module configuration](../adr/0007-feature-module-config.md)
8. [Demo screens take their paint from theme tokens](../adr/0008-theme-tokens.md)

## Milestones

| Issue | Slice | Proof that counts | Status |
| :--- | :--- | :--- | :--- |
| #1 | M1a code + M1b docs | `dart analyze --fatal-infos`, `flutter test`, Forgejo fallback | Merged (`#58`, `#7`) |
| #2 | Postgres 16 + PowerSync OE + gateway | `dart tool/verify_powersync.dart` PASS (`refuge_powersync`) | Merged |
| #3 | `package:powersync`, `RefugePowerSyncConnector`, `DeterministicId` | `106` Flutter/SQLite/BDD tests + CI `powersync-roundtrip` | Merged (`#125`; web WASM follow-up in `#126`) |
| #4 | Sanctuary `HookConsumerWidget` UI | `flutter test`, `flutter build web`, bottom-nav & module-rail BDD | Merged (`#62`–`#70`, `#92`, `#93`, `#108`, `#114`) |
| #26–#29 | Serverpod auth, batch, contract, preprod compose | `9+2` contract tests, `powersync-roundtrip` (`refuge_powersync=1 refuge_ps=0`), `docker compose config` | Merged (`#116`, `#121`, `#122`, `#123`) |
| #5 | Maestro offline roundtrip & network-cut E2E | Local Mac `emulator-5558` Maestro + real `svc wifi/data` cut + Chrome `7/7` | Local Mac & flows merged (`#127`); cross-device `[REQUIRES LOCAL DOCKER]` |

## Out of scope here

Live VPS routing and `belong-dev` applies remain `[REQUIRES VPS SSH]`. Cross-device emulator-to-browser replication on a local machine stays `[REQUIRES LOCAL DOCKER]`.
