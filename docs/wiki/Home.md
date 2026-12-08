# Wiki

Index for the public MIT PowerSync demo.

## Read first

- [README](../../README.md) — how to resolve packages and which proofs exist
- [Glossary](../../GLOSSARY.md) — Sanctuary, Edition 3, DeterministicId, personas
- [Status](../../status.md) — grade, what is actually done, what is blocked
- [Agent notes](../../AGENTS.md) — file cap, no Mongo, no Supabase, no production Caddy edits

## Decisions

1. [Self-hosted Postgres 16, zero Supabase, isolated MIT demo](../adr/0001-option2-self-hosted-vps.md)
2. [PowerSync Open Edition postgresql storage, not MongoDB](../adr/0002-postgres-powersync-storage-no-mongodb.md)
3. [Forgejo hosted pub consumption](../adr/0003-forgejo-private-pub-consumption.md)
4. [Deterministic client ids (#977)](../adr/0004-deterministic-id-offline-idempotency.md)
5. [Pure-Dart auth/CRUD gateway and Dart-first proofs](../adr/0005-dart-first-tooling-and-bdd-verification.md)

## Milestones

| Issue | Slice | Proof that counts |
| :--- | :--- | :--- |
| #1 | M1a code + M1b docs | `dart analyze --fatal-infos`, `flutter test`, Forgejo fallback when CI has Docker |
| #2 | Postgres 16 + PowerSync OE + Dart gateway | `dart tool/verify_powersync.dart` prints PASS |
| #3 | `package:powersync`, WASM workers, DeterministicId | SQLite tests |
| #4 | Sanctuary `HookConsumerWidget` UI | coverage of the new UI library, `flutter build web` |
| #5 | Maestro offline roundtrip | the Maestro flow executed and passed (use `[REQUIRES LOCAL MAC]` only to report a blocked run, never as a pass) |

## Out of scope here

Live VPS routing is `[REQUIRES VPS SSH]`. This wiki does not authorize that
write.
