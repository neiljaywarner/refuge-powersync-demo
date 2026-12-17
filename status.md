# refuge-powersync-demo Status & Handoff Hub

> **Updated:** `Wed Dec 16, 2026 10:57 PM CT` · **Overall Grade:** `A-` *(Wave 1 + `#30` merged on `main`)* · **main HEAD:** `1ceeec0` · **Related Tracking:** `#133`, `#71`, `#79`

---

## 0. LIVE WIP TL;DR (Current In-Flight Tasks — Never Wonder)

| Slot | Branch / Issue | Active Step | ETA | Waiting On |
| :--- | :--- | :--- | :---: | :--- |
| **WIP-1** | `chore/remove-serverpod-scaffold-templates` (`PR #138`, `#133`) | Removed leftover Serverpod `greetings/` & `built_with_serverpod.html` templates; `contract_test` (`1/1`) & `dart analyze` green | `Done` | CI & merge |
| **WIP-2 (Now)** | `docs/update-status-and-readme` (`#133`) | Updating `status.md` & `README.md` to reflect `main` (`1ceeec0`) and `PR #138` | `Now` | PR & merge |
| **Next-1** | `#96` + `#126` | Integrate Firebase Auth UID mapping (`#96`) & Flutter Web PowerSync WASM assets (`#126`) | `Next` | `#138` merge |
| **Next-2** | Cross-device E2E (`[REQUIRES LOCAL DOCKER]`, `[REQUIRES LOCAL MAC]`) | Run emulator-5558 <-> Chrome live PowerSync roundtrip | `Next` | `#96` + `#126` |
| **Next-3** | Preprod deploy (`[REQUIRES VPS SSH]`) | Deploy unified Serverpod preprod stack (`serverpod/compose.yaml`) | `Next` | Owner SSH |

---

## 1. TL;DR & Merged Main Stack (`1ceeec0`)

The end-to-end architecture roundtrip (`Flutter PowerSyncDatabase -> Serverpod POST /api/auth/token -> Serverpod POST /batch -> Postgres 16 -> PowerSync OE -> second client`) is **merged and verified in CI on `main`**:

- **M1 & M2 Foundations:** M1a (`#58`), M1b docs (`#7`), `deploy/preprod` (`#9`), typed `FeatureConfig` (`#62`), theme tokens (`#66`), Flutter web scaffold (`#68`), and module-rail BDD (`#70`).
- **Belong Navigation & Parity Foundation:** Bottom navigation (`#92`), notifications tab/badge (`#93`), `refuge_testing` semantics contract (`#108`), and Slice 1 Patrol + Maestro bottom-nav parity (`#114`).
- **Serverpod Backend & Preprod (`#33` / `#34` / `#26`–`#29`):**
  - Scaffold (`#72`, `#75`, `#76`, `#77`, `#78`, `#113`).
  - `POST /api/auth/token` Firebase ID token -> HS256 PowerSync JWT (`#116`, closed `#26`).
  - Transactional `POST /batch` with `crud_upload_receipts` idempotency (`#121`, closed `#27` & `#117`).
  - `GET /healthz`, shared dual-backend contract suite, and PowerSync Serverpod proof (`#122`, closed `#28`).
  - Preprod Compose (`serverpod/compose.yaml`, `refuge_ps_serverpod`) + `docs/runbooks/serverpod-preprod.md` + `dart:3.14.2` Dockerfile (`#123`, closed `#29`).
- **Live Flutter PowerSync Client & M5 Local Mac E2E (`#3` & `Part of #5`):**
  - Real `package:powersync` `PowerSyncDatabase` + `RefugePowerSyncConnector` + `DeadLetterLog` + reactive streams (`#125`, closed `#3`).
  - M5 `.maestro/offline_sync_roundtrip.yaml`, real OS radio-cut `.maestro/offline_sync_network_cut.yaml`, minimal `Semantics(identifier: ...)` hooks, and widget test (`#127`, `Part of #5`).

### Verified Proofs on `main` (`#125` / `#127`)
- **CI `analyze-and-test`:** `107 tests passed` (Flutter widget, BDD `bdd_widget_test`, real temp-dir `PowerSyncDatabase` SQLite upload lifecycle, and `ci_guard.dart` hygiene).
- **CI `serverpod`:** `2 contract tests passed` (`Serverpod passes the shared contract and writes refuge_powersync only` and legacy parity) + `docker compose config --quiet`.
- **CI `powersync-roundtrip`:** Postgres 16 + PowerSync OE + Serverpod 2-client replication (`serverpod-powersync-roundtrip: contract green, refuge_powersync=1 refuge_ps=0, synced to Alex, private message hidden`).
- **CI `validate-preprod`:** `deploy/preprod/` Compose & Caddy config validation green.

---

## 2. Deployment & Environment Boundary Status (What Is Still Not Deployed)

| Target / Environment | Status | Details & Blocker / Boundary |
| :--- | :--- | :--- |
| **`belong-dev` host & live VPS (`refuge_ps_live`)** | **Not deployed** | Serverpod Compose + runbook are merged in repo (`serverpod/compose.yaml`, `docs/runbooks/serverpod-preprod.md`), but no VPS container deploy or Caddy edit has been run here (`[REQUIRES VPS SSH]`). |
| **Live cross-device Mac E2E (`emulator-5558 <-> Chrome`)** | **`[REQUIRES LOCAL DOCKER]`** | Single-device offline/online Maestro flows (`emulator-5558`) and standalone Chrome flows passed (`#127`), and CI proved 2-client Postgres -> PowerSync -> Serverpod sync (`#125`), but live cross-device emulator-to-browser replication on one local machine requires local Docker + Firebase UID mapping (`#96`) + web WASM worker assets (`#126`). |
| **Legacy prototype `server/` gateway** | **Active until `#30`** | Temporarily kept for dual-backend parity tests (`#122`), scheduled for deletion right after Wave 1 (`#30`). |

---

## 3. Next 3 Mini-Milestones

1. **Drain Wave 1 UI PRs (`#112` -> `#109` -> `#111` -> `#110`):** Rebase sequentially onto post-`#94` `main`, preserving `#3` PowerSync wiring and `#5` Maestro semantics hooks while resolving open CodeRabbit findings.
2. **Retire legacy `server/` gateway (`#30`):** Delete `server/` prototype files and legacy gateway CI/contract legs so `serverpod/` is the sole backend, keeping `deploy/preprod/` intact.
3. **Close verified backlog & deliver Belong v2 UI slices (`#118`, `#82`, `#83`, `#88`, `#103`, `#107`):** Expand white-label spaces, direct messages, courses, and parity coverage toward live demo readiness (`#71`, `#79`).

---

## Appendix A — MCP Tooling & Dart/Flutter Verification Stack

- **`github` MCP (48 tools):** `actions_get`, `actions_list`, `actions_run_trigger`, `add_comment_to_pending_review`, `add_issue_comment`, `add_reply_to_pull_request_comment`, `create_branch`, `create_or_update_file`, `create_pull_request`, `create_repository`, `delete_file`, `delete_repository`, `fork_repository`, `get_commit`, `get_file_contents`, `get_job_logs`, `get_label`, `get_latest_release`, `get_me`, `get_release_by_tag`, `get_tag`, `get_team_members`, `get_teams`, `issue_read`, `issue_write`, `list_branches`, `list_commits`, `list_issue_fields`, `list_issue_types`, `list_issues`, `list_pull_requests`, `list_releases`, `list_repository_collaborators`, `list_tags`, `merge_pull_request`, `pull_request_read`, `pull_request_review_write`, `push_files`, `search_code`, `search_commits`, `search_issues`, `search_pull_requests`, `search_repositories`, `sub_issue_write`, `ui_get`, `update_issue_comment`, `update_pull_request`, `update_pull_request_branch`.
- **`dart` MCP (13 tools):** `analyze_files`, `dtd`, `flutter_driver_command`, `get_runtime_errors`, `hot_reload`, `hot_restart`, `lsp`, `pub`, `pub_dev_search`, `read_package_uris`, `rip_grep_packages`, `roots`, `widget_inspector`.
- **`marionette` MCP (20 tools):** `call_custom_extension`, `connect`, `disconnect`, `double_tap`, `enter_text`, `get_interactive_elements`, `get_logs`, `hot_reload`, `hot_restart`, `list_custom_extensions`, `long_press`, `pinch_zoom`, `press_back_button`, `press_key`, `scroll_to`, `secondary_tap`, `set_device_config`, `swipe`, `take_screenshots`, `tap`.
- **`maestro` MCP (10 tools; CLI fallback when unmounted):** `list_devices`, `inspect_screen`, `take_screenshot`, `run`, `cheat_sheet`, `open_maestro_viewer`, `list_cloud_devices`, `run_on_cloud`, `get_cloud_run_status`, `describe_cloud_run`.
- **`patrol` MCP (6 tools):** `devices`, `native-tree`, `quit`, `run`, `screenshot`, `status`.

---

## Appendix V — Live UI & Cross-Device Verifications

- **Android `emulator-5558` (`sdk gphone64 arm64`, `Tue Dec 15, 2026 10:15–10:20 PM CT`, artifacts outside git):**
  - `.maestro/parity/bottom_nav_parity.yaml`: **11/11 steps PASS** (before & after APK rebuild).
  - `.maestro/offline_sync_roundtrip.yaml`: **PASS** (`Live · Synced` -> `Offline Queue` -> duplicate reflection + reply -> `PUT sanctuary_reflections` + `PUT sanctuary_comments` -> `Live · Synced` -> `Alex` sees note).
  - `.maestro/offline_sync_network_cut.yaml`: **PASS** with OS radio cut (`adb shell svc wifi disable` + `svc data disable`), restored cleanly afterward.
- **Google Chrome (`Tue Dec 15, 2026 10:30 PM CT`):**
  - Loopback Flutter web build: **7/7 steps PASS** with zero console errors across all 4 bottom-nav tabs.
- **Cross-Device Live Sync:** `[REQUIRES LOCAL DOCKER]` (not run locally because Docker/Postgres are absent on the Mac host; tracked under `#5`, `#96`, `#126`).
