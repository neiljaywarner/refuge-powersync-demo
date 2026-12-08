# refuge-powersync-demo

Public MIT Sanctuary demo. It is a separate repository from
[`neiljaywarner/refuge-demo`](https://github.com/neiljaywarner/refuge-demo)
and must not write that project's production Caddyfile or sync config.

## Architecture

Self-hosted Postgres 16 (`wal_level=logical`) and PowerSync Open Edition
with `storage: type: postgresql`. A pure-Dart process does PBKDF2 auth and
`ON CONFLICT` CRUD. There is no Supabase and no MongoDB.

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
```

Docker proofs:

```sh
dart tool/verify_powersync.dart
```

`[REQUIRES VPS SSH]` Live routing on `bemademo.refugesite.com` is not part of
this repository's CI. `[REQUIRES LOCAL MAC]` Maestro on an emulator is the M5
flow and is not claimed passed unless that command was run.

## Layout

- `docs/adr/` decisions 0001–0005
- `docs/wiki/Home.md` index
- `GLOSSARY.md` terms
- `status.md` current grade and the next three mini-milestones
- `AGENTS.md` instructions for agents working in this repo
