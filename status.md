# refuge-powersync-demo Status & Handoff Hub

> **Updated:** `Sat Dec 19, 2026 2:05 PM CT` · **main HEAD:** `2c9c055` · **Related Tracking:** `#71`, `#79`, `#90`, `#195`

> “Unless the Lord builds the house, those who build it labor in vain.” — Psalm 127:1

> **Tiny Prayer:** Lord, keep this handoff honest and kind. Help us finish the live checks before the next UI slice. Amen.

---

## 0. LIVE WIP TL;DR (Current In-Flight Tasks — Never Wonder)

| Slot | Branch / Issue | Active Step | ETA | Waiting On |
| :--- | :--- | :--- | :---: | :--- |
| **WIP-1 (Now)** | `status.md` refresh | Record `main` at `2c9c055` and the four verification gates below | `Now` | PR & merge |
| **WIP-2** | `#90` belong-dev cutover | Public host now serves this demo (`HTTP/2 200`); owner close-out of `#90` is still open | `Gate` | Neil's go-ahead |
| **Next-1** | Live HTTPS smoke (`tool/smoke_preprod.dart`) | Expect `/healthz` 200 JSON, empty `/api/auth/token` 400, unauth `/sync/stream` 401 | `Next` | Live API routing |
| **Next-2** | `#182` bottom-nav | Re-check safe-area, contrast, and unread badge on Pixel 9a + Chrome | `Next` | `[REQUIRES LOCAL MAC]` |
| **Next-3** | `#195` manual QA | Sat Dec 19 live belong-dev pass is filed and still unchecked | `Next` | Owner QA |

Phase 1 UI PRs stay paused until those four gates are done: `#90` cutover confirmation, live HTTPS smoke, `#182` Pixel 9a + Chrome verification, and this `status.md` refresh.

---

## 1. TL;DR & Merged Main Stack (`2c9c055`)

`main` is well past the Dec 16 handoff (`1ceeec0`). The Serverpod + PowerSync stack, Belong v2 Phase 1 UI slices, and the later parity/BDD suites are merged. M2–M5 stay incomplete until their live proofs run.

**Since the last `status.md` (Dec 16):**

- **Auth & web client:** Firebase UID mapping (`#144`), session/error copy (`#143`), sign-in wall + guest skip (`#152`), AuthGateway wiring (`#153`), LivePowerSyncStore + powersync `1.31.1` (`#140`), WASM worker assets (`#137`).
- **Ops / preprod:** COOP/COEP on the existing bemademo Caddy block (`#148`, closes `#146`); live HTTPS smoke verifier `tool/smoke_preprod.dart` (`#156`).
- **Belong v2 UI:** notifications (`#141`), moderation/pause/soft-delete (`#157`, `#173`), Vote & Feedback + About (`#159`, `#169`), Direct Messages (`#160`, `#174`), Spaces directory + feed filter (`#161`, `#172`), shared async button & timestamps (`#162`), Courses panel (`#163`), Profile & Member Directory (`#170`).
- **Fixes:** PowerSync init/connect before SQLite watches (`#181`); bottom nav safe-area, contrast, and unread badge (`#182`).
- **Tests:** Belong V2 BDD suites (`#164`, `#185`, `#189`, `#191`); Patrol & Maestro parity Slices 2–5 (`#176`, `#184`, `#188`). Device runs for those suites remain `[REQUIRES LOCAL MAC]`.

### Verified proofs on `main` (`2c9c055`)

- **CI `analyze-and-test`:** `333 tests passed, 3 skipped`; LCOV `LF=3456 LH=3140 coverage=90.86%`.
- **CI `powersync-roundtrip`:** `serverpod-powersync-roundtrip: contract green, refuge_powersync=1 refuge_ps=0, synced to Alex, private message hidden`.
- **CI `serverpod` and `validate-preprod`:** green on this HEAD.
- **Public HTTPS (Sat Dec 19, ~2:03 PM CT):** `https://belong-dev.refugesite.com` returns `HTTP/2 200` with this demo's Flutter shell (`last-modified: Sat, 19 Dec 2026 18:16:21 GMT`) and COOP/COEP. Unauthenticated `POST /sync/stream` returns `401`. `GET /healthz` still returns the SPA HTML, and `POST /api/auth/token` returns `405`.
- **`https://bemademo.refugesite.com`:** `HTTP/2 200`, still the Dec 5 SPA build. Smoke defaults in `tool/smoke_preprod.dart` target this host; `/healthz` is SPA HTML, `/api/auth/token` is `404`, `/sync/stream` is `405`.

Honest completeness: repo `main` is demo-feature rich; live demo readiness is not 100% until the four gates pass. M1 (`#71`) and M2 (`#79`) stay open. `#5` M5 Maestro remains open.

---

## 2. Four verification gates (before resuming Phase 1 UI PRs)

| # | Gate | Status | Details |
| :---: | :--- | :--- | :--- |
| 1 | `belong-dev.refugesite.com` cutover (`#90`) | **Awaiting Neil's go-ahead** | Host now answers `200` with this demo. `#90` is still open. Morning notes recorded Porkbun `302`; that is no longer the public response. Owner confirmation and API routing are still required. `[REQUIRES VPS SSH]` for any further Caddy/DNS work. |
| 2 | Live HTTPS smoke (`tool/smoke_preprod.dart`) | **Not passed** | Tool is on `main` (`#156`). Current public checks do not meet `healthz=200` JSON, empty token `400`, and unauth stream `401` on the documented smoke host. Do not report this proof as passed. |
| 3 | `#182` bottom-nav on Pixel 9a + Chrome | **Widget-tested; device re-check pending** | `#182` merged the safe-area, WCAG AA contrast, and badge-on-icon fix (`#177`, `#179`). Pixel 9a + Chrome verification of the merged build is still outstanding. `[REQUIRES LOCAL MAC]` |
| 4 | This `status.md` refresh | **This PR** | Replaces the Dec 16 `1ceeec0` hub with `2c9c055` and the gates above. |

Other live boundaries:

| Target | Status | Details |
| :--- | :--- | :--- |
| Manual QA `#195` | Open | Priority 1 re-check of `#181` / `#182` / spaces on belong-dev is unchecked. |
| Cross-device emulator ↔ Chrome sync | `[REQUIRES LOCAL DOCKER]` | CI still proves 2-client Serverpod roundtrip. |
| Patrol / Maestro Slices 2–5 device runs | `[REQUIRES LOCAL MAC]` | Suites are merged; this environment did not run them. |
| Production `refuge-demo` VPS files | Untouched | No SSH, no `/opt/refuge-demo` Caddy or PowerSync config writes. |

---

## 3. Next 3 Mini-Milestones

1. **Finish the four gates:** Neil confirms `#90`, live `dart tool/smoke_preprod.dart` meets its three status checks, `#182` is re-verified on Pixel 9a + Chrome, and this `status.md` lands on `main`.
2. **Run `#195` Priority 1 on belong-dev:** Sync inspector after `#181`, bottom nav after `#182`, and seeded Notes / Prayer / Study spaces with filter persistence (`#172`).
3. **Resume remaining Belong follow-ups after the gates:** open a11y/test chores (`#171`, `#186`, `#187`, `#192`, `#194`) and leftover parity parents (`#99`, `#101`, `#103`, `#107`) without starting new Phase 1 UI until the gates are green.
