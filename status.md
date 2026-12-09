# refuge-powersync-demo Status & Preprod Handoff Hub

> **Updated:** `2026-12-08T22:36:00-06:00` · **Grade:** `M1b + deploy/preprod` on `main` (`e3be8d15`); M2 clean replacement queued next · **VPS Apply:** Not started (Phase 1 read-only snapshot recorded)

---

## 0. LIVE WIP TL;DR (Current In-Flight Tasks — Never Wonder)

| Slot | Branch / PR | Active Step | ETA | Waiting On |
| :--- | :--- | :--- | :---: | :--- |
| **WIP-1** | `docs/preprod-handoff-reconciled` *(replaces `#57`)* | Reconciling `deploy/preprod/RUNBOOK.md` + `status.md` off `main` (`e3be8d15`) | `15m` | `validate-preprod` + `analyze-and-test` CI + CodeRabbit PR review |
| **WIP-2** | `feat/m2-powersync-roundtrip` *(replaces `#10`)* | Staging clean M2 branch off `main` (`infra/`, `server/`, `tool/verify_powersync.dart`) | `30m` | `powersync-roundtrip` Docker CI + CLI review |
| **Next** | `#11` -> `#12` -> `#47`–`#51` -> `#52`–`#56` | Stack A (`M3` + `M4`) followed by Serverpod `#34` split (`#52`–`#56`, all CI green) | Wave 2 | Prior PR merges cleanly onto `main` |

---

## 1. TL;DR

- **`main` (`e3be8d15`):** M1a (`#58`, closed `#42`), M1b docs (`#7`, closed `#1`, ADRs 0001–0005 + `docs/wiki/Home.md`), and `deploy/preprod/` (`#9`) are merged on `main`.
- **VPS preprod (`refuge_ps_live`):** Phase 1 read-only inspection ran; `/opt/refuge-powersync-demo` and `refuge_ps_live_*` containers are not on the VPS yet. Apply stays blocked until M2 (`infra/` + `server/Dockerfile`) lands and Caddy hostname path (**Path A `belong-qa`** vs **Path B `bemademo`** after owner approval) is chosen.
- **Open Stacks:** M2 replacement (`#10` superseded) -> `#11` -> `#12` (`M3` + `PowerSyncBackendConnector` alignment per `powersync-community/powersync-serverpod-demo`) -> `#47`–`#51` (`M4`, closed `#13`) -> `#52`–`#56` (Serverpod `#34` split, CI green) -> `#35`/`#37`/`#38`/`#40`.

---

## 2. VPS Snapshot (Read-Only, 2026-12-07 UTC)

| Check | Observed |
| :--- | :--- |
| `/opt/refuge-powersync-demo` | **Missing** — no checkout on VPS |
| `refuge_ps_live_*` containers | **None** |
| `https://demo.refugesite.com/` | HTTP **200** |
| `https://demo.refugesite.com/sync/stream` | HTTP **404** *(baseline check only, not healthy PowerSync `401`; repair demo routing before Caddy edits if `401` is required)* |
| `https://belong-qa.refugesite.com/` | HTTP **200** |
| `https://bemademo.refugesite.com/` | HTTP **200** — live Caddy already defines a `bemademo.refugesite.com` site block (`bema-demo-server` SPA) |
| Demo stack | `/opt/refuge-demo` running (`infra-caddy-1`, `infra-postgres-1`, `infra-powersync-1`, etc.) |

---

## 3. Git Refs & Blockers

| Ref / PR | `deploy/preprod/` | `infra/` + `01-init.sql` | Gateway Container Build | Notes |
| :--- | :---: | :---: | :---: | :--- |
| `main` (`e3be8d15`) | yes | no | no | M1a (`#58`) + M1b (`#7`) + preprod (`#9`) |
| `docs/preprod-handoff-reconciled` | updated `RUNBOOK.md` | no | no | Reconciles `#57` Caddy split + `/sync/stream` `404` baseline |
| M2 replacement (`feat/m2-powersync-roundtrip`, replaces `#10`) | inherits `main` | yes | missing `server/Dockerfile` | Adds Postgres 16 + PowerSync OE `storage: type: postgresql` + Dart gateway + `tool/verify_powersync.dart` |
| Serverpod stack (`#52`–`#56` draft split, `#35`–`#38`) | inherits `main` | target via `#33` | `serverpod/refuge_ps_server/Dockerfile` *(compose `refuge_ps_serverpod`)* | `#52`–`#56` all CI green after `- serverpod/**` + `name: refuge_ps_workspace` |

**Blockers before VPS apply:**
1. **Checkout ref for `refuge_ps_live`:** Land M2 + `server/Dockerfile` before cloning `/opt/refuge-powersync-demo`. *(The Serverpod `refuge_ps_serverpod` track uses its own compose project & runbook tracked separately in `#29`, not `deploy/preprod/RUNBOOK.md`.)*
2. **Caddy strategy:** Use RUNBOOK **Path A** (`belong-qa` import after inserting `(refuge_ps_live_routes)` before every site block), or obtain explicit owner approval to replace/retire the existing `bemademo.refugesite.com` block before **Path B**.
3. **Baseline check alignment:** Record and compare against live `404` on `/sync/stream` (unless demo routing is fixed beforehand and `401` is recorded pre-edit).

---

## 4. Next 3 Mini-Milestones

1. Merge reconciled `#57` preprod docs (`docs/preprod-handoff-reconciled`) -> close `#57`.
2. Land M2 (`feat/m2-powersync-roundtrip`, Postgres 16 + PowerSync OE `storage: type: postgresql` + pure-Dart gateway + Docker `tool/verify_powersync.dart` proof) -> retarget `#11`, close `#10`, update `#2`.
3. Advance `#11` -> `#12` (`M3` + `PowerSyncBackendConnector` pattern) -> `#47`–`#51` (`M4`, BDD + `patrol_finders`) -> `#52`–`#56` (`#34` split). Maestro offline roundtrip (`#5`) stays `[REQUIRES LOCAL MAC]` until an emulator run is recorded.

---

## 5. Tracks & Demo Grades

- **M0b / `#96` & Cross-Tenant Isolation (`#112`):** Tracked in `neiljaywarner/refuge-demo` (`main @ 3233ea8b` post-`#119`; Slice 3 uses `POST /api/v1/sync/batch` + Postgres/`powersync_storage`/`powersync_role` CI checks).
- **refuge-powersync-demo (`#1`–`#5`, `#33`, `#46`):**
  - M1a (`#58` / `#42`) + M1b (`#7` / `#1`) + `deploy/preprod/` (`#9`): **Complete** on `main` (`e3be8d15`).
  - M2 (`#2` / `#10` replacement): **In flight**.
  - M3 (`#3` / `#11` + `#12`), M4 (`#4` / `#47`–`#51`), M5 Maestro (`#5`), Serverpod (`#25`–`#33`, `#52`–`#56`): **Queued**.

| Demo / Track | Grade | % | Notes |
| :--- | :--- | ---: | :--- |
| `refuge-powersync-demo` app (`M1`) | `M1` | ~45% | M1a + M1b + CI guard + ADRs 0001–0005 on `main`; `M2`–`M5` next |
| `deploy/preprod` package | `Packaged` | 100% | On `main`; VPS apply waits on M2 + Caddy path decision |
| `M2` sync roundtrip | `In progress` | ~50% | Clean replacement off `main` (`e3be8d15`) |
| `VPS refuge_ps_live` | `Not applied` | 0% | Phase 1 read-only snapshot only (`[REQUIRES VPS SSH]`) |

---

## Appendix A — MCP Tooling & Dart/Flutter Verification Stack

- **`github` MCP (48 tools):** `actions_get`, `actions_list`, `actions_run_trigger`, `add_comment_to_pending_review`, `add_issue_comment`, `add_reply_to_pull_request_comment`, `create_branch`, `create_or_update_file`, `create_pull_request`, `create_repository`, `delete_file`, `delete_repository`, `fork_repository`, `get_commit`, `get_file_contents`, `get_job_logs`, `get_label`, `get_latest_release`, `get_me`, `get_release_by_tag`, `get_tag`, `get_team_members`, `get_teams`, `issue_read`, `issue_write`, `list_branches`, `list_commits`, `list_issue_fields`, `list_issue_types`, `list_issues`, `list_pull_requests`, `list_releases`, `list_repository_collaborators`, `list_tags`, `merge_pull_request`, `pull_request_read`, `pull_request_review_write`, `push_files`, `search_code`, `search_commits`, `search_issues`, `search_pull_requests`, `search_repositories`, `sub_issue_write`, `ui_get`, `update_issue_comment`, `update_pull_request`, `update_pull_request_branch`.
- **`dart` MCP (13 tools):** `analyze_files`, `dtd`, `flutter_driver_command`, `get_runtime_errors`, `hot_reload`, `hot_restart`, `lsp`, `pub`, `pub_dev_search`, `read_package_uris`, `rip_grep_packages`, `roots`, `widget_inspector`.
- **`marionette` MCP (20 tools):** `call_custom_extension`, `connect`, `disconnect`, `double_tap`, `enter_text`, `get_interactive_elements`, `get_logs`, `hot_reload`, `hot_restart`, `list_custom_extensions`, `long_press`, `pinch_zoom`, `press_back_button`, `press_key`, `scroll_to`, `secondary_tap`, `set_device_config`, `swipe`, `take_screenshots`, `tap`.
- **`maestro` MCP (10 tools; CLI fallback `~/.maestro/bin/maestro` when unmounted):** `list_devices`, `inspect_screen`, `take_screenshot`, `run`, `cheat_sheet`, `open_maestro_viewer`, `list_cloud_devices`, `run_on_cloud`, `get_cloud_run_status`, `describe_cloud_run`.
- **`patrol` MCP (6 tools):** `devices`, `native-tree`, `quit`, `run`, `screenshot`, `status`.
- **Skills / Standards:** `dart-cli-scripting`, Dart 3.10+ (`=>`, dot shorthands, 100-char line width), BDD `.feature` + `bdd_widget_test` / `patrol_finders` + Docker verifiers.

## Appendix V — Live UI Verifications (Marionette MCP & Maestro)

- Live UI walkthroughs via Marionette MCP / Maestro (`M5`) remain **`[REQUIRES LOCAL MAC / LIVE SIMULATOR]`** until M3/M4 UI screens (`#12`, `#47`–`#51`) land and are driven on a booted emulator or browser debug session.
