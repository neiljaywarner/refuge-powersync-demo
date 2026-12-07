# Preprod apply and rollback for `refuge_ps_live`

This package is the isolated PowerSync preprod stack for refuge-vps. Apply it by hand, on the server, from `/opt/refuge-powersync-demo`. Nothing in this repository connects to the server.

The live demo stays in `/opt/refuge-demo`. Never run `git pull` inside `/opt/refuge-demo`. Never overwrite `/opt/refuge-demo/infra/Caddyfile` or `/opt/refuge-demo/infra/powersync/sync-config.yaml`. Append the Caddy snippet, or roll it back from the backup. Leave the demo sync config file untouched.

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

`bemademo.refugesite.com` is the new hostname. If it does not already resolve to this VPS, add one A record for that name only, aimed at the same IPv4 address `belong-qa` already uses. Do not promote `belong-qa` to production.

## Prerequisites and known gaps (Phase 1, Dec 2026)

These notes record a read-only check on `refuge-vps` and the git tree on `main`. They do not change compose behavior.

**Repository on `main` (`deploy/preprod/` from PR #9).** The preprod compose file mounts `infra/powersync/*`, `infra/postgres/01-init.sql`, and image `refuge-powersync-gateway:m2` built from `server/Dockerfile`. Those paths are **not** on `main` today. They exist on the open M2 branch `cursor/m2-powersync-roundtrip-4c65` (PR #10) together with `server/` source, but that branch does **not** include `deploy/preprod/`, and it still had **no** `server/Dockerfile` at handoff time. No single merged commit satisfies every `test -f` in the next section. Pick and document the checkout ref before `compose up`.

**Server checkout.** Phase 1 found **no** `/opt/refuge-powersync-demo` directory on the VPS. Create a separate clone there. Never `git pull` inside `/opt/refuge-demo`.

**Caddy / `bemademo`.** The live `/opt/refuge-demo/infra/Caddyfile` may already define `bemademo.refugesite.com` (for example an SPA site block). Do **not** append `Caddyfile.snippet` unchanged if that would open a second block for the same hostname. Prefer the RUNBOOK belong-qa `import refuge_ps_live_routes` path, or get owner approval to replace or retire the existing bemademo block first.

**Demo baselines.** Before editing Caddy, record live status codes. On Phase 1, `https://demo.refugesite.com/` returned `200` and `https://demo.refugesite.com/sync/stream` returned **`404`**, not the `401` called out in older notes. After reload, answers must match whatever you wrote down before the change.

**ADR 0006.** `main` also carries a decision to replace the plain Dart gateway with Serverpod under `serverpod/` (different Dockerfile and compose project `refuge_ps_serverpod`). That path is **not** what this RUNBOOK’s `refuge_ps_live` compose file wires today. Do not mix projects without an explicit owner decision.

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

Expect `200` for `https://demo.refugesite.com/` and `401` for `https://demo.refugesite.com/sync/stream`. `belong-qa` should stay `200` with the belong-beta page when you do not edit that site block.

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

2. Wait until Postgres and PowerSync are healthy. The gateway image is built from the M2 server, and that checkout does not define an image, so do not assume it contains a shell or an HTTP client. Do not exec into `refuge_ps_live_gateway`. Probe it from `refuge_ps_live_net` with a separate curl image:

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

3. Attach only the Caddy container to the new network. Do not attach the demo Postgres container or the demo PowerSync container.

```bash
docker network connect refuge_ps_live_net "$CADDY_CONTAINER"
```

4. Back up the live Caddyfile, then append. The `cp` target is a new backup file. The live file is only extended.

```bash
ts=$(date +%Y%m%d%H%M%S)
cp -a /opt/refuge-demo/infra/Caddyfile \
  "/opt/refuge-demo/infra/Caddyfile.bak.${ts}"
printf '\n' >> /opt/refuge-demo/infra/Caddyfile
cat /opt/refuge-powersync-demo/deploy/preprod/Caddyfile.snippet \
  >> /opt/refuge-demo/infra/Caddyfile
```

Appending the whole snippet is the path for `bemademo.refugesite.com`. In that file, `(refuge_ps_live_routes)` already stands above the site block.

If you are not serving `bemademo.refugesite.com`, do not append the snippet below the existing site and then import it from inside that site. Caddy reads `import` in file order. An import that appears before the definition is treated as a file name, and validation fails.

Put the definition first:

1. Insert only the `(refuge_ps_live_routes)` block at the top of `/opt/refuge-demo/infra/Caddyfile`, before every site block.
2. Inside the existing `belong-qa.refugesite.com` block, after the handlers that already serve belong-beta, add `import refuge_ps_live_routes`.
3. Do not add a second `belong-qa.refugesite.com` block. Do not append the `bemademo.refugesite.com` site block.

5. Validate the on-disk file before reload. Mount the directory that holds any files the live Caddyfile imports. If this command fails, restore the backup (see Rollback) and do not reload.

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

6. Reload Caddy. Reload keeps the other sites up. Do not replace this with a recreate of the demo compose project.

```bash
docker exec "$CADDY_CONTAINER" \
  caddy reload --config "$CADDY_CONFIG" --adapter caddyfile
```

## After reload

Run the demo checks again. They must match the numbers you wrote down. `https://demo.refugesite.com/` stays `200`. `https://demo.refugesite.com/sync/stream` stays `401`. Do not use `curl -f` for the stream check: `401` is the healthy unauthenticated answer, and `-f` would treat it as a failure.

```bash
curl -sS -D - -o /dev/null https://demo.refugesite.com/ | head -n 1
curl -sS -o /dev/null -w '%{http_code}\n' https://demo.refugesite.com/sync/stream
curl -sS -D - -o /dev/null https://belong-qa.refugesite.com/ | head -n 1
```

If `belong-qa` was not edited, it still returns `200`. If you imported the routes into that existing block, `https://belong-qa.refugesite.com/` must still return `200`, and `https://belong-qa.refugesite.com/healthz` should reach the new gateway.

For the new hostname, after its A record resolves to this VPS:

```bash
curl -fsS https://bemademo.refugesite.com/healthz
curl -sS -o /dev/null -w '%{http_code}\n' https://bemademo.refugesite.com/probes/liveness
```

`/healthz` should succeed. `/probes/liveness` should be `200`. A request to `https://bemademo.refugesite.com/sync/stream` without a token should be rejected by PowerSync (not served by the demo stack).

If any demo check differs from the baseline, roll Caddy back before debugging the new stack.

## Rollback

1. Put the backup back. Use the timestamp from the apply step.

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

2. Repeat the demo checks. `https://demo.refugesite.com/` is `200`. `https://demo.refugesite.com/sync/stream` is `401`.

3. Stop only this project. Omit `-v` so `refuge_ps_live_pgdata` is kept. Add `-v` only when you mean to delete that volume.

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
