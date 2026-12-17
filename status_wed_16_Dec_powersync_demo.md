# Refuge PowerSync Demo — Status Hub (Wed 16 Dec 2026)

## 0. LIVE WIP TL;DR (Current In-Flight Tasks — Never Wonder)
- **Active Branch / Worktree:** `feat/retire-legacy-server-30` in `/Users/neil/dev/refuge-powersync-demo-issue30`
- **In-Flight:** Retiring legacy `server/` gateway (`Closes #30`), unifying preprod around `serverpod/compose.yaml`, pinning `journeyapps/powersync-service:1.10.0`, and updating GitHub issue #133.
- **Queued Next:** Commit & push `feat/retire-legacy-server-30`, open PR (`Closes #30`), update issue #133 with PR link & status.

## 1. TL;DR & Executive Status
- **Legacy `server/` retired:** Removed `server/` directory, removed legacy `server/` parity leg from `serverpod/contract_test/test/contract_test.dart`, and updated `tool/verify_powersync.dart` to target `serverpod/refuge_ps_server`.
- **Preprod unified:** Updated `deploy/preprod/compose.yaml` to target `serverpod` (`SERVERPOD_IMAGE` / `../../serverpod/refuge_ps_server`) instead of `GATEWAY_IMAGE`.
- **Image pinning & docs:** Pinned `journeyapps/powersync-service:1.10.0` in `infra/compose.yaml` and `deploy/preprod/compose.yaml`, and updated the stale `uploadData` doc comment in `lib/src/data/gateway_write.dart`.

## 2. Milestones Log
- **M1:** Retire legacy `server/` gateway & unify preprod (`Closes #30`) — `WIP` (Start: 2026-12-16 21:11 CST, ETA: 2026-12-16 21:25 CST, Waiting On: PR creation & issue #133 sync).

## 3. Mini-Milestones Log
- Removed `server/` directory via `git rm -rf server/`.
- Removed legacy `server/` parity test from `serverpod/contract_test/test/contract_test.dart`.
- Updated `tool/verify_powersync.dart` to start `serverpod/refuge_ps_server` (`bin/main.dart`).
- Updated `deploy/preprod/compose.yaml` (`serverpod` service, pinned `journeyapps/powersync-service:1.10.0`).
- Pinned `journeyapps/powersync-service:1.10.0` in `infra/compose.yaml`.
- Updated `lib/src/data/gateway_write.dart` doc comment.

## 4. Next 7 Planned Mini-Milestones
1. Commit and push `feat/retire-legacy-server-30` to GitHub.
2. Open PR with `Closes #30`.
3. Update GitHub issue #133 with PR link and status.
4. Run CI & CodeRabbit review on PR.
5. Squash-merge PR once green.

## 5. Next 3 Planned Milestones
1. Complete #30 merge and verify preprod compose.
2. Continue PowerSync + Serverpod production hardening.

## 6. FAQ
- **Why retire `server/`?** `serverpod/refuge_ps_server` is now the single source of truth for auth tokens and `/api/crud/{table}/{id}` writes.

## 7. Troubleshooting
- **Worktree `flutter pub get`:** `pub.refugesite.com` requires auth; use `--no-pub` with `.dart_tool/package_config.json` from main checkout when offline/unauthenticated.

## Appendix A / V / T
- `dart tool/ci_guard.dart`: passed (`ci_guard: no findings`).
- `dart format --output=none --set-exit-if-changed .`: passed (`Formatted 84 files (0 changed)`).
