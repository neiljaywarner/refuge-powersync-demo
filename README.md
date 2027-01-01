# refuge-powersync-demo

Public MIT Sanctuary demo. It is a separate repository from
[`neiljaywarner/refuge-demo`](https://github.com/neiljaywarner/refuge-demo)
(shared packages + VPS demos),
[`neiljaywarner/refuge-salesdemo`](https://github.com/neiljaywarner/refuge-salesdemo)
(static marketing site),
[`neiljaywarner/refuge-club-demos`](https://github.com/neiljaywarner/refuge-club-demos)
(club UI verticals), and
[`neiljaywarner/refuge`](https://github.com/neiljaywarner/refuge)
(the production Belong app), and must not write those repositories' configs
or deploy targets. See
[`refuge-demo` repo map](https://github.com/neiljaywarner/refuge-demo/blob/main/repositories.md)
(or [`refuge-demo#122`](https://github.com/neiljaywarner/refuge-demo/issues/122))
for how the repositories relate.

## Repository Ownership Boundary

Maintainers should direct changes to the canonical repository and branch below:

| Component | Canonical Repo & Branch | Status |
|---|---|---|
| Serverpod + PowerSync gateway, Caddy config, `POST /api/auth/demo-token` | `neiljaywarner/refuge-powersync-demo` (`main`) | Active pre-prod backend until fold-back (#63) |
| Belong v1.1 Flutter client (Option B behind `BackendMode`) | `neiljaywarner/refuge` (`develop`) | Active client (do not double-build screens here) |
| Shared calm UI, core, and course packages | `neiljaywarner/refuge-demo` (`main`, `packages/`) | Canonical shared packages |

- PRs #199 and #200 require review and disposition against `neiljaywarner/refuge` Option B.

## Architecture

Self-hosted Postgres 16 (`wal_level=logical`) and PowerSync Open Edition
with `storage: type: postgresql`. A **Serverpod** backend (`serverpod/`, ADR
`0006`) handles `POST /api/auth/token` (Firebase ID token -> HS256 PowerSync
JWT), transactional `POST /batch` writes against `refuge_powersync`, and
`GET /healthz`; the temporary M2 `server/` prototype remains only for shared
dual-backend parity checks until `#30`. On the client, `RefugePowerSyncConnector`
wires `package:powersync` SQLite streams, idempotent retries, and dead-letter
handling (`#125`). There is no Supabase and no MongoDB.

`refuge_core` and `refuge_ui` are consumed from Forgejo:

```yaml
hosted: https://pub.refugesite.com/api/packages/refuge/pub
version: ^0.1.0
```

The committed source of those dependencies stays `hosted:`. If
`FORGEJO_PUB_TOKEN` is unset, CI publishes `refuge_core` and `refuge_ui` from
refuge-demo `730231c` into an ephemeral Forgejo 15 container and resolves
against that. That proof is `dart tool/ci_guard.dart forgejo-fallback`. Exit
code 2 means the proof did not run.

For a local analyzer run before the registry is public, a gitignored
`pubspec_overrides.yaml` may point at path checkouts of those two packages
after `resolution: workspace` is removed. Do not commit that override.

## Checks

```sh
dart tool/ci_guard.dart
dart format --output=none --set-exit-if-changed .
dart analyze --fatal-infos
flutter test
cd serverpod/refuge_ps_server && SERVERPOD_PASSWORD_database=test-only dart test
```

`dart format` uses `formatter.page_width: 100` from `analysis_options.yaml`.

Docker proofs (Postgres 16 + PowerSync OE + Serverpod 2-client replication):

```sh
dart tool/verify_powersync.dart
```

- `[REQUIRES LOCAL MAC]` Maestro Android flows (`bottom_nav_parity.yaml`, `offline_sync_roundtrip.yaml`, and real OS network-cut `offline_sync_network_cut.yaml` on `emulator-5558`) plus Chrome smoke verification landed and passed on a local Mac in `#127` (`Part of #5`).
- `[REQUIRES LOCAL DOCKER]` Cross-device `emulator-5558 -> Chrome` sync against a local compose stack is not claimed locally without Docker; server-side 2-client sync is proven in CI `powersync-roundtrip`.
- `[REQUIRES VPS SSH]` Live VPS routing (`bemademo.refugesite.com`, `belong-dev` host) is not deployed or modified by this repository's CI.

## Layout

- `docs/adr/` decisions 0001–0008 (including `0006` Serverpod migration, `0007` typed feature config, and `0008` theme tokens)
- `docs/serverpod-backend-tldr.md` Serverpod auth/batch/health architecture summary
- `docs/runbooks/serverpod-preprod.md` Serverpod preprod compose (`refuge_ps_serverpod`) & credential rotation runbook
- `docs/wiki/Home.md` index
- `GLOSSARY.md` terms
- `status.md` merged proofs, deployed vs pending matrix, and the next three mini-milestones
- `AGENTS.md` instructions for agents working in this repo
