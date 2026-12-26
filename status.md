# refuge-powersync-demo Status & Handoff Hub

> **Updated:** `Sat Dec 26, 2026 4:27 AM UTC` · **main HEAD:** `7e4389d` · **Related Tracking:** `#71`, `#79`, `#90`, `#195`, `#220`, `#221`, `#222`

> “Unless the Lord builds the house, those who build it labor in vain.” — Psalm 127:1

> **Tiny Prayer:** Lord, keep this handoff honest and kind. Help us finish the live checks before the next UI slice. Amen.

---

## 0. LIVE WIP TL;DR (Current In-Flight Tasks — Never Wonder)

| Slot | Branch / Issue | Active Step | ETA | Waiting On |
| :--- | :--- | :--- | :---: | :--- |
| **WIP-1 (Now)** | `#220` Subtask 3 | Refresh this hub from `2c9c055` (Dec 19) to `7e4389d` | `Now` | PR & merge |
| **WIP-2** | `#220` Subtask 1 | Serverpod Caddy `/healthz` `/batch` `/api/*` routes + smoke `POST /batch` | `Next` | Code PR |
| **Next-1** | `#220` Subtask 2 | Land stacked Belong UI PRs `#199` then `#200` | `Next` | Owner stack retarget |
| **Next-2** | `#220` Subtask 4 | Owner redeploy + live HTTPS smoke on belong-dev | `Gate` | `[REQUIRES VPS SSH]` |
| **Next-3** | `#221` / `#222` | Belong 1.1 thin-wrapper cutover + 48h shadow canary | `Later` | Live proofs |

`#220` is the preprod tracker. `#221` is the Belong 1.1 production-cutover tracker. `#222` is the 48-hour shadow canary, row-count check, and 7-day warm rollback rehearsal under `#221`. None of those trackers is complete.

---

## 1. TL;DR & Merged Main Stack (`7e4389d`)

`main` is past the Dec 19 hub (`2c9c055`, recorded by `#196`). CI on `7e4389d` is green. Live `https://belong-dev.refugesite.com` still serves the **Dec 19** Flutter bundle and does **not** pass the Serverpod smoke contract. M2–M5 stay **UNPASSED**.

Honest completeness: repo `main` is demo-feature rich. Live demo readiness is **not** 100%. `#71` (M1), `#79` (M2), `#4` (M4), and `#5` (M5) stay open. `#3` (M3 client library) is closed on GitHub; live belong-dev still does not prove M2–M5.

### Merged PRs `#198`–`#219`

| PR | Merged | What landed |
| :--- | :--- | :--- |
| `#198` | Dec 19 | Hidden reviewer/dev chrome by default (`?dev=1` or `DEV_CHROME=true`) and Belong web metadata / tenant branding. |
| `#205` | Dec 25 | Account sheet scroll + public soundscape copy (`#202`). |
| `#208` | Dec 25 | Busy `AsyncActionButton` keeps its accessible name (`#171`). |
| `#209` | Dec 25 | Sign-in wall live-region error copy is announced once (`#192`). |
| `#210` | Dec 25 | `submitFeedback` binds to the starting session and guards dispose (`#180`). |
| `#211` | Dec 25 | Theme animation settles before contrast assertions (`#186`). |
| `#212` | Dec 25 | Profile save hint, Send accessible name, delete-dialog Maestro wait (`#187`). |
| `#214` | Dec 25 | Sign-in wall test counts one semantics-tree error occurrence (`#213`). |
| `#215` | Dec 25 | SQLite pool cleanup on failed init; flush queued writes before store close (`#190`). |
| `#197` | Dec 26 | Courses panel video playback preview (`#105`). |
| `#217` | Dec 26 | Neutral null/loading thumbnail stub; offline copy only on load failure; Semantics label dedup (`#216`). |
| `#219` | Dec 26 | `AGENTS.md` pre-push, stale-async, and Maestro Semantics rules. |

Also in this window:

- `#196` refreshed this hub to `2c9c055` on Dec 19 (already on `main` before `#198`).
- `#218` (canonical space seed `ON CONFLICT` slug handling, `#175`) was **closed without merge**.
- `#199` and `#200` remain **open** stacked Belong UI / parity PRs.
- `#201` does not exist. `#202`, `#203`, `#204`, `#206`, `#207`, `#213`, and `#216` are issues, not merged PRs. `#203`, `#204`, `#206`, and `#207` stay open.

### Verified proofs on `main` (`7e4389d`)

- **CI `analyze-and-test`:** `365 tests passed, 3 skipped`; LCOV `LF=3671 LH=3331 coverage=90.74%`.
- **CI `powersync-roundtrip`:** `serverpod-powersync-roundtrip: contract green, refuge_powersync=1 refuge_ps=0, synced to Alex, private message hidden`.
- **CI `serverpod` and `validate-preprod`:** green on this HEAD.
- **Public HTTPS (Sat Dec 26, ~4:27 AM UTC)** against `https://belong-dev.refugesite.com`:
  - `/` returns `HTTP/2 200` with COOP/COEP. `last-modified: Sat, 19 Dec 2026 18:16:21 GMT`. `/main.dart.js` is `Sat, 19 Dec 2026 18:16:20 GMT`. Document title is still `Text & Context Study Group`. This bundle predates `#198`, `#215`, and `#197`/`#217`.
  - PowerSync Open Edition **is** proxied: `GET /probes/liveness` returns `200` JSON (`ready`/`started` true). Unauthenticated `POST /sync/stream` returns `401` `PSYNC_S2106`.
  - Serverpod routes are **not** proxied. `GET /healthz` returns `200` `text/html` SPA shell, **not** backend JSON. Unauthenticated `POST /batch` and `POST /api/auth/token` return `405`. A `200` SPA HTML body is **not** a passing backend `/healthz`.
- **`https://bemademo.refugesite.com`:** `GET /healthz` is still SPA HTML (`last-modified: Sat, 05 Dec 2026`). `POST /api/auth/token` is `404`. `POST /sync/stream` is `405`. `tool/smoke_preprod.dart` still defaults to this host.

Live HTTPS smoke is **UNPASSED**. Do not report `tool/smoke_preprod.dart` as passed.

---

## 2. Verification gates (M2–M5 and live belong-dev stay UNPASSED)

| # | Gate | Status | Details |
| :---: | :--- | :--- | :--- |
| 1 | `belong-dev.refugesite.com` cutover (`#90`) | **UNPASSED / pending** | Host answers `200` with a stale Dec 19 SPA. `#90` is still open. PowerSync liveness/stream work; Serverpod `/healthz` and `/batch` do not. `[REQUIRES VPS SSH]` for Caddy/DNS/redeploy. |
| 2 | Live HTTPS smoke (`tool/smoke_preprod.dart`) | **UNPASSED** | Expected contract is `/healthz` 200 JSON, empty `/api/auth/token` 400, unauth `/sync/stream` 401. Current belong-dev `/healthz` is SPA HTML and `/api/auth/token` is 405. `/sync/stream` 401 alone is not a pass. |
| 3 | M2 `#79` Belong parity | **UNPASSED** | Many slices are on `main`, including `#198` chrome/branding and `#197`/`#217` course preview. `#199`/`#200` are still open. Live host has not been redeployed. |
| 4 | M3 `#3` PowerSync client | **UNPASSED on live host** | Issue `#3` is closed. Live belong-dev still serves the Dec 19 bundle without a confirmed `GATEWAY_BASE_URL` + `POWERSYNC_URL` rebuild. |
| 5 | M4 `#4` demo screens | **UNPASSED** | Widget/BDD coverage is on `main`. Device re-check of `#182` and later chrome stays `[REQUIRES LOCAL MAC]`. |
| 6 | M5 `#5` Maestro offline sync | **UNPASSED** | Flow files exist. Live cross-device roundtrip against belong-dev has not been executed. `[REQUIRES LOCAL MAC]` |
| 7 | This `status.md` refresh (`#220` Subtask 3) | **This PR** | Replaces the Dec 19 `2c9c055` hub with `7e4389d` and the live findings above. |

Other live boundaries:

| Target | Status | Details |
| :--- | :--- | :--- |
| Manual QA `#195` | Open / UNPASSED | Priority 1 re-check of `#181` / `#182` / spaces on belong-dev is unchecked. |
| `#220` tracker | Open | Subtasks 1, 2, 4, and 5 remain. Subtask 3 is this docs PR. |
| `#221` Belong 1.1 cutover | Open | Thin-wrapper 1:1 cutover plan. Depends on `#199`/`#200` and later tracks. Not started as a production switch. |
| `#222` 48h shadow canary | Open | Part of `#221`. Canary, row counts, and rollback rehearsal have not run. |
| Cross-device emulator ↔ Chrome sync | `[REQUIRES LOCAL DOCKER]` | CI still proves 2-client Serverpod roundtrip. |
| Patrol / Maestro device runs | `[REQUIRES LOCAL MAC]` | Suites are merged; this environment did not run them. |
| Production `refuge-demo` VPS files | Untouched | No SSH, no production Caddy or PowerSync config writes. |

---

## 3. Next 3 Mini-Milestones

1. **Finish `#220` code/docs before any live claim:** land Subtask 1 (Serverpod Caddy routes + `POST /batch` smoke), land `#199` then `#200`, and merge this `status.md` refresh.
2. **Owner live redeploy and HTTPS smoke (`#220` Subtask 4):** `[REQUIRES VPS SSH]` proxy Serverpod `/healthz`, `/batch`, and `/api/*`; publish a fresh web bundle built with `GATEWAY_BASE_URL` and `POWERSYNC_URL`; then require live output `healthz=200` JSON, token `400`, batch `401`, stream `401`. Keep M2–M5 UNPASSED until that output exists. Then run `#195` and `#5` `[REQUIRES LOCAL MAC]`.
3. **Belong 1.1 cutover trackers after live proofs:** `#221` (1:1 thin-wrapper cutover) and `#222` (48-hour shadow canary, row-count verification, 7-day warm rollback). No production switch from those issues alone.
