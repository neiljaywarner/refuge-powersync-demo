# Agent notes

This repository is the public MIT PowerSync demo. `neiljaywarner/refuge-demo`
production files stay untouched. In particular, do not SSH to the demo VPS
and do not write `/opt/refuge-demo/infra/Caddyfile` or
`/opt/refuge-demo/infra/powersync/sync-config.yaml`.

## Hard rules

- Pull requests touch 10 files or fewer.
- `dart format --output=none --set-exit-if-changed` and
  `dart analyze --fatal-infos` must pass. Formatter page width is 100
  (`formatter.page_width` in `analysis_options.yaml`).
- Tooling that proves CI, auth, CRUD, or sync belongs in `tool/*.dart`.
- Do not add MongoDB or Supabase.
- PowerSync bucket storage is `type: postgresql`.
- Do not report a Docker, Maestro, or web-build proof as passed unless the
  command output says so. Tag skipped steps `[REQUIRES LOCAL MAC]` or
  `[REQUIRES VPS SSH]`.
- Do not invoke the CodeRabbit CLI. `.coderabbit.yaml` is configuration only.

## Pre-push gate

Before pushing or requesting CodeRabbit, run `dart analyze --fatal-infos` and
`dart format --output=none --set-exit-if-changed .`.

## Stale async completions

After an `await`, apply state or callbacks only if the request generation/epoch
still matches and the widget is still `mounted`.

## Maestro Semantics

Interactive widgets tested by Maestro need `Semantics(identifier: ...)` with
unique labels. Maestro cannot read `ValueKey`. See `flutter-testing-stack`.

## Packages

Committed `refuge_*` dependencies use Forgejo `hosted:` URLs. A missing
`FORGEJO_PUB_TOKEN` must fall back to the ephemeral Forgejo publish proof in
`tool/ci_guard.dart`, not to a committed path dependency. Public packages
such as `crypto`, `basic_utils`, and `postgres` stay on pub.dev. The Forgejo
registry hosts `refuge_*` packages.

## Status

Keep `status.md` in the TLDR / Now / Next 3 mini-milestones shape. Be honest
about percent complete. M2–M5 are not complete until their proofs have run.
