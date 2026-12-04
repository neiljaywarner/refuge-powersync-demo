# 3 Dec status

## TLDR

Grade is Pre-M1, about 15%. The MIT license is on `main`. M1a (hosted pub, privacy guard, CI) is open and has local format, analyze, and widget-test output; the ephemeral Forgejo proof has not run on this machine because Docker is absent. M1b is the docs set in this branch. M2–M5 are not started. Nothing here is waiting on a VPS change.

## Now

- Grade: Pre-M1
- Last updated: 2026-12-03T23:55:00-06:00
- WIP: M1a pull request and this docs branch
- Waiting on: GitHub Actions for M1a, including the Forgejo fallback
- ETA: M1a CI this session; M2–M5 pull requests next
- Start: 2026-12-03T23:34:00-06:00
- End: open

## Next 3 mini-milestones

1. Land M1a once CI is green (issue #1). Merge only if the check actually passed.
2. Open M2: Postgres 16, PowerSync Open Edition `storage: type: postgresql`, pure-Dart gateway, `tool/verify_powersync.dart` (issue #2).
3. Open M3–M5. Maestro stays `[REQUIRES LOCAL MAC]` until an emulator run exists.

## Tracks

### M0b / #96 (Agent 1)

Owned by Agent 1 on `neiljaywarner/refuge-demo`. Not modified here.

### Demo grade #47 / #48 (Agent 2)

Owned by Agent 2 on `neiljaywarner/refuge-demo`. Not modified here.

### refuge-powersync-demo M1–M5 (Agent 3)

- Grade: Pre-M1
- WIP: https://github.com/neiljaywarner/refuge-powersync-demo/pull/6 (M1a, 9 files) and this docs branch
- Waiting on: M1a CI
- ETA: M2 pull request after M1b is open
- Start: 2026-12-03T23:34:00-06:00
- End: open
- Last updated: 2026-12-03T23:55:00-06:00
- Repo: https://github.com/neiljaywarner/refuge-powersync-demo
- PRs: M1a https://github.com/neiljaywarner/refuge-powersync-demo/pull/6
- Done: public repo, issues #1–#5, MIT license on `main`, M1a code with local `flutter test` 2/2 via a gitignored path override
- Stubbed / not proved: ephemeral Forgejo publish (no Docker here), M2 sync roundtrip, M3 SQLite tests, M4 coverage and web build, M5 Maestro

## Demo Grades & % Complete

| Demo / Track | Grade | % | Notes |
| :--- | :--- | ---: | :--- |
| refuge-powersync-demo | Pre-M1 | 15% | License plus M1a code locally tested. Hosted publish proof has not run. M2–M5 are 0%. |
