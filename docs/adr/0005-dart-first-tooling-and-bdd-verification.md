# ADR 0005: Pure-Dart auth/CRUD gateway and Dart-first proofs

## Status

Accepted

## Decision

The auth and CRUD gateway is pure Dart (`server/bin/server.dart`):
`dart:io`, `package:crypto` (PBKDF2-HMAC-SHA256 and HS256 JWT), and
`package:postgres`. Login and register mint an HS256 JWT with `sub` set to
the user id, `aud` set to `powersync`, and `kid` set to `demo`. Writes are
`PUT` and `DELETE` under `/api/crud/{table}/{id}` and are idempotent via
`ON CONFLICT`.

Proofs live in Dart as well:

- `tool/ci_guard.dart` scans for secrets and runs the Forgejo fallback.
- `tool/verify_powersync.dart` is the Docker roundtrip. It skips with a
  clear message when the image cannot be pulled, and it must not print a
  pass in that case.
- UI checks use `bdd_widget_test` and `patrol_finders`.
- M5 adds a Maestro flow. Running it is `[REQUIRES LOCAL MAC]` until an
  emulator is actually driven.

## Consequences

Shell in CI is limited to invoking Dart and the Flutter action. A green
workflow that only skipped a proof does not close M2, M4, or M5.
