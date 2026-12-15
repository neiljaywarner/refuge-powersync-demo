# Serverpod Preprod Runbook (`refuge_ps_serverpod`)

Operates the isolated Serverpod replacement stack defined in
[`serverpod/compose.yaml`](../../serverpod/compose.yaml) (ADR 0006, `#29`).

## Scope & Safety Boundaries

- **Project isolation:** Uses compose project `refuge_ps_serverpod`, network
  `refuge_ps_serverpod_net`, and volumes `refuge_ps_serverpod_pgdata` and
  `refuge_ps_serverpod_internal_pgdata`. It never attaches to `refuge_ps_live`
  (`deploy/preprod/`) or `/opt/refuge-demo`.
- **IPv4 loopback binds only:** Host ports bind `127.0.0.1` (`55433`, `8085`,
  `8180`–`8182`).
- **Out of scope:** Do not edit `/opt/refuge-demo/infra/Caddyfile`,
  `/opt/refuge-demo/infra/powersync/sync-config.yaml`, DNS, or Firebase rules,
  and do not SSH/deploy without explicit owner approval.

## 1. Prepare Environment File

```sh
cp serverpod/.env.example serverpod/.env
```

Generate a fresh unpadded base64url HS256 signing key (`>= 32` decoded bytes)
and replace every `replace-me` value in `serverpod/.env`:

```sh
python3 -c 'import secrets,base64; print(base64.urlsafe_b64encode(secrets.token_bytes(32)).decode().rstrip("="))'
```

Ensure:
- `PS_JWK_K` matches between `powersync` and `serverpod`.
- `PS_DATA_SOURCE_URI` and `PS_STORAGE_SOURCE_URI` URL-encode special
  characters if a non-default password is used.
- `DATABASE_PASSWORD` matches the `refuge_app` password in Postgres.
- `FIREBASE_PROJECT_ID` is set to the target Firebase project id.

## 2. Database Provisioning & Role Password Rotation

- A **fresh volume** automatically initializes `refuge_powersync`,
  `powersync_storage`, `powersync_role`, `refuge_app`, `refuge_admin`, and the
  `powersync` publication via `infra/postgres/01-init.sql`.
- **Rotate initializer passwords before starting `powersync` or `serverpod`:**
  `infra/postgres/01-init.sql` creates `powersync_role` and `refuge_app` with a
  local demo placeholder password. On any fresh preprod volume, boot `postgres`
  first and rotate both roles to the generated passwords configured in
  `serverpod/.env` (`PS_DATA_SOURCE_URI` / `PS_STORAGE_SOURCE_URI` and
  `DATABASE_PASSWORD`):

```sh
docker compose -f serverpod/compose.yaml --env-file serverpod/.env up -d postgres
docker compose -f serverpod/compose.yaml --env-file serverpod/.env exec -T postgres \
  psql -U postgres -d refuge_powersync -v ON_ERROR_STOP=1 \
  -c "ALTER ROLE powersync_role WITH PASSWORD '<powersync-role-password>';" \
  -c "ALTER ROLE refuge_app WITH PASSWORD '<refuge-app-password>';"
```

- An **existing database** that lacks `crud_upload_receipts` or sanctuary tables
  must be prepared once by a privileged role in a single transaction:

```sh
psql -v ON_ERROR_STOP=1 --single-transaction \
  -h 127.0.0.1 -p "${POSTGRES_PORT:-55433}" \
  -d refuge_powersync -U postgres \
  -f serverpod/refuge_ps_server/sql/sanctuary_crud.sql
```

## 3. Start Stack

Verify compose configuration before starting:

```sh
docker compose -f serverpod/compose.yaml --env-file serverpod/.env config --quiet
```

Start all services after role passwords are rotated:

```sh
docker compose -f serverpod/compose.yaml --env-file serverpod/.env up -d --build
```

## 4. Health Checks

1. **Postgres logical replication:**
   ```sh
   docker compose -f serverpod/compose.yaml --env-file serverpod/.env exec -T postgres \
     psql -U postgres -d refuge_powersync -tAc 'SHOW wal_level'
   ```
   Expected: `logical`.
2. **PowerSync Open Edition:**
   ```sh
   curl -fsS http://127.0.0.1:8085/probes/liveness
   ```
3. **Serverpod web & endpoints:**
   ```sh
   curl -fsS http://127.0.0.1:8182/healthz
   ```
   ```sh
   curl -sS -o /dev/null -w '%{http_code}\n' -X POST http://127.0.0.1:8182/api/auth/token \
     -H 'Content-Type: application/json' -d '{}'
   ```
   Expected: `200` on `/healthz` and `400` on empty `{}` token exchange.

## 5. Stop & Rollback

Stop containers while keeping volumes (`pgdata`, `serverpod_pgdata`) intact:

```sh
docker compose -f serverpod/compose.yaml --env-file serverpod/.env down
```

Full clean teardown (destroys local/preprod container volumes only):

```sh
docker compose -f serverpod/compose.yaml --env-file serverpod/.env down -v --remove-orphans
```

Because `refuge_ps_serverpod` runs on isolated ports and containers, rolling
back any host proxy cutover restores upstream routing without touching
`refuge_ps_live` or `/opt/refuge-demo`.
