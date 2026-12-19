# Preprod apply and rollback for `refuge_ps_live`

This package is the isolated PowerSync preprod stack for refuge-vps. Apply it by hand, on the server, from `/opt/refuge-powersync-demo`. Nothing in this repository connects to the server.

The live demo stays in `/opt/refuge-demo`. Never run `git pull` inside `/opt/refuge-demo`. Never overwrite `/opt/refuge-demo/infra/Caddyfile` or `/opt/refuge-demo/infra/powersync/sync-config.yaml`. Append or insert only the scoped route snippet, or roll it back from the backup. Leave the demo sync config file untouched.

M2 owns `infra/powersync/service.yaml`, `infra/powersync/sync-config.yaml`, `infra/postgres/01-init.sql`, and the gateway image. This directory only mounts those paths and names the image `refuge-powersync-gateway:m2`. Do not copy a second copy of those files into `deploy/preprod/`.

Psalm 46:1 (KJV): God is our refuge and strength, a very present help in trouble.

> Tiny Prayer: Grant a steady hand for this change, and keep the existing demo unharmed. Let the check after reload show the old site still answering as it did before.

## What this stack is

Compose project `refuge_ps_live` runs three containers on network `refuge_ps_live_net`, with Postgres data in volume `refuge_ps_live_pgdata`:

| Container | Role |
| --- | --- |
| `refuge_ps_live_postgres` | Postgres 16, logical replication enabled |
| `refuge_ps_live_powersync` | PowerSync Open Edition, `start -r unified`, bucket storage in Postgres |
| `refuge_ps_live_gateway` | Dart auth and CRUD gateway from the M2 image |

No host ports are published. Caddy reaches the new containers only after it is attached to `refuge_ps_live_net`. The public site block in the snippet is `bemademo.refugesite.com`. Routes are `/sync*`, `/write-checkpoint*`, `/probes*`, `/powersync*`, `/api/*`, and `/healthz`.

`belong-qa.refugesite.com` already has one DNS A record and an existing site block. Do not add a second A record for that name. Do not append a second site block for it. Use it only by importing `refuge_ps_live_routes` inside the block that is already there, and only when those paths are free.

`bemademo.refugesite.com` is the target hostname for the snippet. If it does not already resolve to this VPS, add one A record for that name only, aimed at the same IPv4 address `belong-qa` already uses. Do not promote `belong-qa` to production.

## Prerequisites and known gaps (Phase 1, Dec 2026)

These notes record a read-only check on `refuge-vps` and the git tree on `main`. They do not change compose behavior.

**Repository on `main` (`e3be8d15`, M1a + M1b + `deploy/preprod/` from `#9`).** The preprod compose file mounts `infra/powersync/*`, `infra/postgres/01-init.sql`, and image `refuge-powersync-gateway:m2` built from `server/Dockerfile`. Those M2 paths are pending landing via the clean M2 replacement PR (`#10` was conflicted and missed `server/Dockerfile` at Phase 1 handoff). No single merged commit satisfies every `test -f` in the next section until M2 lands with `server/Dockerfile`. Record the checked-out commit SHA before running `compose up`.

**Server checkout.** Phase 1 found **no** `/opt/refuge-powersync-demo` directory on the VPS. Create a separate clone there. Never `git pull` inside `/opt/refuge-demo`.

**Caddy / `bemademo`.** The live `/opt/refuge-demo/infra/Caddyfile` already defines `bemademo.refugesite.com` (an SPA site block observed in Phase 1). Do **not** append `Caddyfile.snippet` when `bemademo.refugesite.com` is already present, because a duplicate site block fails validation. **Path A** imports routes into the existing `belong-qa.refugesite.com` block and does not add COOP or COEP on `bemademo`. **Path C** is the owner-approved step that adds those `header` directives inside the existing `bemademo.refugesite.com` SPA block. It does not create a second site block, and it does not replace or retire the existing block. **Path B** appends the snippet only when no `bemademo.refugesite.com` site block exists.

**Demo baseline consistency.** Phase 1 observed `https://demo.refugesite.com/` returning `200` and `https://demo.refugesite.com/sync/stream` returning **`404`**, not `401`. Treat `404` on `/sync/stream` as an unchanged baseline check rather than a healthy unauthenticated PowerSync `401`. If `401` is required, repair demo `/sync/stream` routing before any Caddy edit and record that new pre-edit baseline first. After reload or rollback, checks must match the pre-edit values you recorded.

**Serverpod track (ADR 0006).** The Serverpod gateway replacement lives under `serverpod/` with a separate Dockerfile and compose project (`refuge_ps_serverpod`). Do not mix projects into `refuge_ps_live` without an explicit owner decision.

Repo status hub: `status.md` at the repository root.

## Before you change Caddy

Work in `/opt/refuge-powersync-demo` (a separate checkout). Confirm the M2 files and the filled env file exist:

```bash
cd /opt/refuge-powersync-demo
test -f infra/powersync/service.yaml
test -f infra/powersync/sync-config.yaml
test -f infra/postgres/01-init.sql
test -f server/Dockerfile
test -f deploy/preprod/.env
```

Open `infra/powersync/service.yaml` and confirm bucket storage is `type: postgresql`, telemetry sharing is off, and the sync config path can see `/config/sync-config.yaml` (the compose file mounts both files there). The replication URI and the storage URI must use hostname `refuge_ps_live_postgres`. If the file reads `PS_REPLICATION_URI`, `PS_STORAGE_URI`, and `PS_JWK_K`, those names match this compose file. `sslmode: disable` is appropriate on `refuge_ps_live_net` only.

`infra/postgres/01-init.sql` must create the app database objects, the `powersync_storage` database, the replication role, and the publication. This package does not ship that SQL.

Build the gateway from the M2 Dockerfile. Do not invent a second Dockerfile under `deploy/preprod/`:

```bash
docker build -t refuge-powersync-gateway:m2 -f server/Dockerfile /opt/refuge-powersync-demo
```

The server must listen on port 8080 when `PORT=8080`. The signing key env name is `PS_JWK_K`. The database env name is `DATABASE_URL`.

Copy the example env file and replace each `replace-me` on the server. Keep `POSTGRES_PASSWORD` and `POSTGRES_PASSWORD_URI` in single quotes. Compose expands `$` in unquoted and double-quoted env values, so an unquoted `$` makes the literal password and the URI-encoded password diverge. Single quotes keep both values literal. `POSTGRES_PASSWORD` is the literal password Postgres stores. `POSTGRES_PASSWORD_URI` is that same password percent-encoded, and it is the only password value placed in the database URLs. When the password uses only letters, digits, `.`, `_`, `~`, and `-`, the two values are identical. Do not percent-encode `POSTGRES_PASSWORD` itself. A `#` inside a URI starts a fragment, so the password `alpha#beta` stays `alpha#beta` in `POSTGRES_PASSWORD` and becomes `alpha%23beta` in `POSTGRES_PASSWORD_URI`. A `$` in the literal password is `%24` in `POSTGRES_PASSWORD_URI`. The key is the base64url HMAC secret the gateway and PowerSync both use. Do not commit `deploy/preprod/.env`.

```bash
cp deploy/preprod/.env.example deploy/preprod/.env
```

Find the Caddy container that mounts the live file. Do not guess. Several names can be publishing 443:

```bash
docker ps --format '{{.Names}}\t{{.Image}}\t{{.Ports}}'
docker inspect --format '{{.Name}}{{"\n"}}{{range .Mounts}}{{.Source}} -> {{.Destination}}{{"\n"}}{{end}}' CONTAINER
```

Record the container name and the in-container path of `/opt/refuge-demo/infra/Caddyfile`. The steps below call them `CADDY_CONTAINER` and `CADDY_CONFIG`.

Check the demo once, before any edit, and write the status codes down:

```bash
curl -sS -D - -o /dev/null https://demo.refugesite.com/ | head -n 1
curl -sS -o /dev/null -w '%{http_code}\n' https://demo.refugesite.com/sync/stream
curl -sS -D - -o /dev/null https://belong-qa.refugesite.com/ | head -n 1
```

Expect `200` for `https://demo.refugesite.com/`. For `https://demo.refugesite.com/sync/stream`, record the actual live code as your baseline (Phase 1 observed `404`, which is an unchanged baseline check rather than a healthy unauthenticated PowerSync `401`; if `401` is required, fix demo routing before editing Caddy and re-record `401` as baseline). Never use `curl -f` for `/sync/stream` once `401` is active. `belong-qa.refugesite.com` should stay `200` when you do not alter its existing handlers.

## Apply

1. Start the isolated project. This does not touch `/opt/refuge-demo`:

```bash
cd /opt/refuge-powersync-demo
docker compose \
  --env-file deploy/preprod/.env \
  -f deploy/preprod/compose.yaml \
  -p refuge_ps_live \
  up -d
```

2. Wait until Postgres and PowerSync are healthy. The gateway image is built from the M2 server, and that checkout does not define an image, so do not assume it contains a shell or an HTTP client. Do not probe inside `refuge_ps_live_gateway` with a shell or `docker exec`. Probe it from `refuge_ps_live_net` with a separate curl image:

```bash
docker inspect --format '{{.Name}} {{.State.Health.Status}}' \
  refuge_ps_live_postgres \
  refuge_ps_live_powersync
docker exec refuge_ps_live_powersync \
  node -e "fetch('http://localhost:8080/probes/liveness').then((r) => { console.log(r.status); process.exit(r.ok ? 0 : 1); })"
docker run --rm --network refuge_ps_live_net curlimages/curl:8.11.1 \
  -fsS http://refuge_ps_live_gateway:8080/healthz
```

PowerSync liveness should print `200`. The gateway probe should print a small JSON body with status ok. If either command fails, stop here. Do not edit Caddy.

3. Attach only the Caddy container to the new network. Do not attach the demo Postgres container or the demo PowerSync container:

```bash
docker network connect refuge_ps_live_net "$CADDY_CONTAINER"
```

4. Back up `/opt/refuge-demo/infra/Caddyfile` (`cp -a` to a timestamped `.bak.<ts>` file), then follow **exactly one** hostname path:

```bash
ts=$(date +%Y%m%d%H%M%S)
cp -a /opt/refuge-demo/infra/Caddyfile \
  "/opt/refuge-demo/infra/Caddyfile.bak.${ts}"
```

- **Path A — `belong-qa.refugesite.com` (do NOT append `Caddyfile.snippet`):**
  1. Insert **only** the `(refuge_ps_live_routes)` snippet definition at the top of `/opt/refuge-demo/infra/Caddyfile`, **before every site block**. Caddy evaluates `import` in file order, so placing `import` before the definition fails validation.
  2. Inside the existing `belong-qa.refugesite.com` block, after the handlers that already serve belong-beta, add `import refuge_ps_live_routes`.
  3. Do not append `deploy/preprod/Caddyfile.snippet`, do not add a second `belong-qa.refugesite.com` block, and do not add `bemademo.refugesite.com`.

- **Path B — `bemademo.refugesite.com` (append snippet ONLY when no `bemademo.refugesite.com` block exists):**
  1. Check `/opt/refuge-demo/infra/Caddyfile` first (`grep -n 'bemademo.refugesite.com' /opt/refuge-demo/infra/Caddyfile`).
  2. **If a `bemademo.refugesite.com` site block already exists (observed in Phase 1), do not append.** Follow **Path C** to add the COOP and COEP `header` directives inside that block. Replacing or retiring the block is a separate owner decision and is not required for these headers.
  3. **Path B prerequisite (SPA document on disk):** Build the Flutter web app on a machine with the Flutter SDK:

```bash
cd /opt/refuge-powersync-demo
flutter build web
```

Place the `build/web` output on the **host** at the directory that Caddy mounts as
`/srv/sites/bemademo` inside the container. Validation in this repository mounts only
`/opt/refuge-demo/infra`; the SPA root is not part of that tree, so discover the host path
from the live container:

```bash
docker inspect --format '{{range .Mounts}}{{if eq .Destination "/srv/sites/bemademo"}}{{.Source}}{{"\n"}}{{end}}{{end}}' "$CADDY_CONTAINER"
```

Use the printed host path (create the directory and copy `build/web/*` there). If the inspect
prints nothing, no mount targets `/srv/sites/bemademo` yet. Adding a bind mount requires
recreating the Caddy container, which is an owner decision—stop here, record the gap, and do
not append the snippet until that mount exists.

  4. Only when no `bemademo.refugesite.com` site block exists, append the snippet (in which
`(refuge_ps_live_routes)` and `(refuge_ps_bemademo_isolation)` stand above the site block).
The appended site block imports the isolation snippet, sets `root * /srv/sites/bemademo`,
imports live routes, then serves the SPA from an unmatched `handle` (`try_files {path}
/index.html`, `file_server`) so `GET /` is the Flutter document without rewriting `/healthz`
or `/api/*`. Then run the `curl -I` check below:

```bash
printf '\n' >> /opt/refuge-demo/infra/Caddyfile
cat /opt/refuge-powersync-demo/deploy/preprod/Caddyfile.snippet \
  >> /opt/refuge-demo/infra/Caddyfile
```

- **Path C — existing `bemademo.refugesite.com` SPA block (owner-approved COOP/COEP insert):**
  Use this path when the grep in Path B already shows a `bemademo.refugesite.com` site block. This is the approved edit for `Cross-Origin-Opener-Policy: same-origin` and `Cross-Origin-Embedder-Policy: require-corp` on that SPA. Leave the site block in place. Leave its SPA handlers in place. Path A does not do this step.

  1. Insert **only** the `(refuge_ps_bemademo_isolation)` snippet at the top of `/opt/refuge-demo/infra/Caddyfile`, **before every site block**. Copy it from `deploy/preprod/Caddyfile.snippet`. Caddy evaluates `import` in file order, so the definition has to precede the site block that imports it:

```
(refuge_ps_bemademo_isolation) {
	header {
		Cross-Origin-Opener-Policy "same-origin"
		Cross-Origin-Embedder-Policy "require-corp"
	}
}
```

  2. Inside the existing `bemademo.refugesite.com` site block, add this line as a direct child of the site block (the same level as `encode`, `root`, or `file_server`). Do not place it inside a `handle` that skips `/`, or the SPA document will not receive the headers:

```
	import refuge_ps_bemademo_isolation
```

  3. Leave every existing SPA handler unchanged (`root`, `try_files`, `file_server`, `encode`, and any other directive already in that block).
  4. Do not append `deploy/preprod/Caddyfile.snippet`. Do not paste the `bemademo.refugesite.com { ... }` site block from that file. A second site block for that hostname fails validation.
  5. Continue with validate and reload (steps 5 and 6). Then verify the SPA document with `curl -I`, separately from `web/index.html` (next section).

5. Validate the on-disk file before reload. Mount the directory that holds any files the live Caddyfile imports. If this command fails, restore the backup (see Rollback) and do not reload:

```bash
docker run --rm \
  -v /opt/refuge-demo/infra:/etc/caddy:ro \
  caddy:2 \
  caddy validate --config /etc/caddy/Caddyfile --adapter caddyfile
```

If `CADDY_CONFIG` is not `/etc/caddy/Caddyfile`, validate with the same path the container will reload:

```bash
docker exec "$CADDY_CONTAINER" \
  caddy validate --config "$CADDY_CONFIG" --adapter caddyfile
```

6. Reload Caddy. Reload keeps the other sites up. Do not replace this with a recreate of the demo compose project:

```bash
docker exec "$CADDY_CONTAINER" \
  caddy reload --config "$CADDY_CONFIG" --adapter caddyfile
```

## After reload

Run the demo checks again. Every answer must match the pre-edit baseline you wrote down before modifying Caddy: `https://demo.refugesite.com/` stays `200`, and `https://demo.refugesite.com/sync/stream` stays at your recorded baseline (`404` in Phase 1 as an unchanged baseline, or `401` only if demo routing was repaired prior to this run). Do not use `curl -f` for `/sync/stream` when expecting `401`.

```bash
curl -sS -D - -o /dev/null https://demo.refugesite.com/ | head -n 1
curl -sS -o /dev/null -w '%{http_code}\n' https://demo.refugesite.com/sync/stream
curl -sS -D - -o /dev/null https://belong-qa.refugesite.com/ | head -n 1
```

If `belong-qa` was not edited, it still returns `200`. If you imported the routes into that existing block under **Path A**, `https://belong-qa.refugesite.com/` must still return `200`, and `https://belong-qa.refugesite.com/healthz` should reach the new gateway.

For `bemademo.refugesite.com` under **Path B**, after its A record resolves and routes to this stack:

```bash
curl -sS -o /dev/null -w '%{http_code}\n' https://bemademo.refugesite.com/
curl -fsS https://bemademo.refugesite.com/healthz
curl -sS -o /dev/null -w '%{http_code}\n' https://bemademo.refugesite.com/probes/liveness
```

`GET /` should return `200`. A `404` means the SPA root is missing on the host or not mounted at `/srv/sites/bemademo` in Caddy. `/healthz` should succeed. `/probes/liveness` should be `200`. A request to `https://bemademo.refugesite.com/sync/stream` without a token should be rejected by PowerSync with `401` (not served by the demo stack). Those route checks do not prove the SPA document received COOP or COEP.

## SPA document headers (Runbook 2 Phase 3, Step 2)

`web/index.html` is the Flutter shell. Check it for application content only: the base href, the document title, and `flutter_bootstrap.js`. `Cross-Origin-Opener-Policy` and `Cross-Origin-Embedder-Policy` are HTTP response headers configured on the web server (Caddy, Netlify, or `flutter run --web-header`). They are not HTML `<meta>` tags, and reading `web/index.html` does not show them.

On `bemademo.refugesite.com`, Path C (or Path B, when that hostname had no site block yet) puts the `header` directive in the site block that serves the SPA. After reload, check the live SPA document on its own:

```bash
curl -I https://bemademo.refugesite.com/
```

The response must include both:

```
Cross-Origin-Opener-Policy: same-origin
Cross-Origin-Embedder-Policy: require-corp
```

A `200` from `https://bemademo.refugesite.com/` without both headers means the `header` directive is not on the SPA document. Fix the site block that serves `/` and reload before treating this step as done.

If any demo check differs from the recorded baseline, roll Caddy back before debugging the new stack.

## Rollback

1. Put the backup back. Use the timestamp from the apply step:

```bash
cp -a "/opt/refuge-demo/infra/Caddyfile.bak.${ts}" \
  /opt/refuge-demo/infra/Caddyfile
docker run --rm \
  -v /opt/refuge-demo/infra:/etc/caddy:ro \
  caddy:2 \
  caddy validate --config /etc/caddy/Caddyfile --adapter caddyfile
docker exec "$CADDY_CONTAINER" \
  caddy reload --config "$CADDY_CONFIG" --adapter caddyfile
```

2. Repeat the demo checks: `https://demo.refugesite.com/` returns `200`, and `https://demo.refugesite.com/sync/stream` matches your recorded pre-edit baseline (`404` as observed in Phase 1, or `401` if demo routing had been repaired beforehand).

3. Stop only this project. Omit `-v` so `refuge_ps_live_pgdata` is kept. Add `-v` only when you mean to delete that volume:

```bash
cd /opt/refuge-powersync-demo
docker compose \
  --env-file deploy/preprod/.env \
  -f deploy/preprod/compose.yaml \
  -p refuge_ps_live \
  down
docker network disconnect refuge_ps_live_net "$CADDY_CONTAINER" || true
```

Do not run `docker compose down` in `/opt/refuge-demo`. Do not run `docker compose down -v` against the demo project. Do not restore or edit `/opt/refuge-demo/infra/powersync/sync-config.yaml` as part of this rollback. That file was not changed.

4. Confirm the demo containers are still running:

```bash
docker ps --format '{{.Names}}' | sort
```

The `refuge_ps_live_*` names should be gone. The demo Caddy, Postgres, and PowerSync containers should still be listed.
