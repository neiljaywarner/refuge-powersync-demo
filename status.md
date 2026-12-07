# Preprod handoff status (7 Dec 2026)

## TLDR

Grade is **M1 + deploy pack on `main`, VPS apply not started**. `origin/main` (`65dd342`) ships `deploy/preprod/` (PR #9) but **not** `infra/powersync/`, `infra/postgres/01-init.sql`, or `server/Dockerfile`. Compose `refuge_ps_live` is **not** running on `refuge-vps`. Literal RUNBOOK apply is blocked until a git ref with the full tree is checked out under `/opt/refuge-powersync-demo` and Caddy hostname strategy is chosen.

## Now

- Grade: M1 on `main`; M2 gateway/infra open on PR #10; VPS Phase 1 read-only done
- Last updated: 2026-12-07T22:45:00-06:00
- WIP: docs/handoff for Antigravity (`docs/preprod-handoff`)
- Waiting on: owner approval per mutating VPS step; merge path for M2 (or Serverpod + image story per ADR 0006)
- Operator: Antigravity — apply `deploy/preprod/RUNBOOK.md` on `refuge-vps` when unblocked
- Repo: https://github.com/neiljaywarner/refuge-powersync-demo

## VPS snapshot (read-only, 2026-12-07 UTC)

| Check | Observed |
| --- | --- |
| `/opt/refuge-powersync-demo` | **Missing** — no checkout on server |
| `refuge_ps_live_*` containers | **None** |
| `demo.refugesite.com/` | HTTP **200** |
| `demo.refugesite.com/sync/stream` | HTTP **404** (RUNBOOK baseline text says **401**; record actual codes before Caddy edits) |
| `belong-qa.refugesite.com/` | HTTP **200** |
| `bemademo.refugesite.com/` | HTTP **200** — live Caddy already has a site block (SPA via `bema-demo-server`, lines ~112–113 in `/opt/refuge-demo/infra/Caddyfile`) |
| Demo stack | `/opt/refuge-demo` present; containers include `infra-caddy-1`, `infra-postgres-1`, `infra-powersync-1`, etc. |

## Git refs — what is where

| Ref | `deploy/preprod/` | `infra/powersync/*` + `infra/postgres/01-init.sql` | `server/Dockerfile` (M2 gateway) | Notes |
| --- | :---: | :---: | :---: | --- |
| `origin/main` (`65dd342`) | yes | no | no | Source of truth for preprod **package** only |
| `origin/cursor/m2-powersync-roundtrip-4c65` (PR #10) | no | yes | **no** | Has `server/` Dart gateway + `infra/` + `tool/verify_powersync.dart`; **no** `deploy/preprod/` merge |
| `origin/cursor/preprod-powersync-deploy-3286` | yes | no | no | Deploy-only branch; same gap as `main` |
| `origin/cursor/serverpod-*` / `red/split-34-*` | partial on some | varies | **no** — Serverpod uses `serverpod/refuge_ps_server/Dockerfile` (ADR 0006) | Not a drop-in for RUNBOOK’s `refuge-powersync-gateway:m2` path |

**No single merged ref** today satisfies RUNBOOK `test -f` prerequisites. Operator must pick: merge **#10** (plus add `server/Dockerfile` if still missing) **or** temporarily checkout a composite ref **after owner approval**.

## Blockers (decision points)

1. **Server checkout** — Create `/opt/refuge-powersync-demo` and `git checkout` which SHA? (`main` alone is insufficient.)
2. **Gateway image** — RUNBOOK expects `docker build -f server/Dockerfile` → `refuge-powersync-gateway:m2`. PR #10 has no `server/Dockerfile` yet; ADR 0006 plans Serverpod under `serverpod/` with a different compose project (`refuge_ps_serverpod`).
3. **Caddy / `bemademo`** — Appending `Caddyfile.snippet` as written adds a **second** `bemademo.refugesite.com` site block and will fail validation. Use RUNBOOK’s **belong-qa import** path, or reconcile/remove the existing bemademo SPA block first (owner decision).
4. **Baseline curl** — Update the written-down baseline to match live **404** on `/sync/stream` (or fix demo routing first if 401 is required).

## Next 3 mini-milestones

1. Owner + Antigravity: agree git ref and Caddy strategy; create `/opt/refuge-powersync-demo` checkout **[REQUIRES VPS SSH]**.
2. Land M2 infra + gateway (PR #10 + Dockerfile gap) or explicit Serverpod preprod path per ADR 0006 — then build image and `compose up` per RUNBOOK.
3. Caddy backup → validate → reload → post-checks; only then expose `bemademo` / `belong-qa` PowerSync routes.

## Tracks

### deploy/preprod / `refuge_ps_live`

- PR #9 merged to `main`
- Local validate: `deploy/preprod/validate.sh` (needs Docker + Compose on the machine)
- CI: `.github/workflows/preprod.yml` runs the same script on `ubuntu-latest`

### M2 (#10)

- Open: https://github.com/neiljaywarner/refuge-powersync-demo/pull/10
- Infra + gateway code; not merged; no `deploy/preprod/` on branch

### M1b docs (`feat/m1b-docs`)

- ADRs/wiki on separate branch; not required for VPS apply

## Demo Grades and % Complete

| Demo / track | Grade | % | Notes |
| :--- | :--- | ---: | :--- |
| refuge-powersync-demo app (M1) | M1 | ~40% | CI, hosted pub guard on `main` |
| deploy/preprod package | Packaged | 100% | On `main`; not applied on VPS |
| M2 sync roundtrip | Open PR | 0% merged | PR #10 |
| VPS `refuge_ps_live` | Not applied | 0% | Blocked as above |