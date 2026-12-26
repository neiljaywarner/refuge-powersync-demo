# Serverpod Preprod Runbook (`refuge_ps_serverpod`)

Operates the isolated Serverpod replacement stack defined in
[`serverpod/compose.yaml`](../../serverpod/compose.yaml) (ADR 0006, `#29`).

## Scope & Safety Boundaries

- **Project isolation:** Uses compose project `refuge_ps_serverpod`, network
  `refuge_ps_serverpod_net`, and volumes `refuge_ps_serverpod_pgdata` and
  `refuge_ps_serverpod_internal_pgdata`. It never attaches to `refuge_ps_live`
  (`deploy/preprod/`) or `/opt/refuge-demo`.
- **IPv4 loopback binds only:** Host ports bind `127.0.0.1` (defaults: `55433`,
  `8085`, `8180`–`8182`; override via `serverpod/.env`).
- **Out of scope:** Do not edit `/opt/refuge-demo/infra/Caddyfile`,
  `/opt/refuge-demo/infra/powersync/sync-config.yaml`, DNS, or Firebase rules,
  and do not SSH/deploy without explicit owner approval.

## 1. Prepare Environment File

```sh
cp serverpod/.env.example serverpod/.env
```

Keep `serverpod/.env.example` (and the root `.env.example`) using non-runnable
`replace-me` placeholders as enforced by `tool/ci_guard.dart`.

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
- Optional overrides match your target environment: `POSTGRES_USER` (default
  `postgres`), `POSTGRES_PORT` (default `55433`), `PS_HOST_PORT` (default
  `8085`), and `SERVERPOD_WEB_PORT` (default `8182`).

Load `serverpod/.env` into the current shell when running operator commands
below (avoids hardcoding ports or passing passwords on the command line):

```sh
set -a
. ./serverpod/.env
set +a
```

## 2. Database Provisioning & Role Password Rotation

- A **fresh volume** automatically initializes `refuge_powersync`,
  `powersync_storage`, `powersync_role`, `refuge_app`, `refuge_admin`, and the
  `powersync` publication via `infra/postgres/01-init.sql`.
- **Rotate initializer passwords before starting `powersync` or `serverpod`:**
  `infra/postgres/01-init.sql` creates `powersync_role` and `refuge_app` with a
  local demo placeholder password. This applies to **both** any fresh preprod
  volume **and** any existing preprod volume initialized with unrotated demo
  passwords. Boot `postgres`, wait with a bounded timeout until initialization
  finishes and TCP queries against `refuge_powersync` succeed (`-h 127.0.0.1`,
  not the temporary initdb Unix socket), then rotate both roles without putting
  passwords on the host command line:

```sh
docker compose -f serverpod/compose.yaml --env-file serverpod/.env up -d postgres

export PGPASSWORD="${POSTGRES_PASSWORD}"
attempts=0
max_attempts=60
until docker compose -f serverpod/compose.yaml --env-file serverpod/.env exec -T \
  -e PGPASSWORD postgres \
  psql -h 127.0.0.1 -U "${POSTGRES_USER:-postgres}" -d refuge_powersync -tAc 'SELECT 1' >/dev/null 2>&1; do
  attempts=$((attempts + 1))
  if [ "${attempts}" -ge "${max_attempts}" ]; then
    echo "Timed out waiting for postgres TCP readiness after ${max_attempts}s." >&2
    unset PGPASSWORD
    exit 1
  fi
  sleep 1
done

# Read target role passwords interactively into shell variables (never pass as
# CLI arguments) and pass them via stdin \getenv + psql :'var' literal quoting
# so special characters never undergo shell or SQL expansion.
stty -echo
printf 'New password for powersync_role: '; IFS= read -r POWERSYNC_ROLE_PASSWORD; printf '\n'
printf 'New password for refuge_app: '; IFS= read -r REFUGE_APP_PASSWORD; printf '\n'
stty echo
export POWERSYNC_ROLE_PASSWORD REFUGE_APP_PASSWORD

docker compose -f serverpod/compose.yaml --env-file serverpod/.env exec -T \
  -e PGPASSWORD -e POWERSYNC_ROLE_PASSWORD -e REFUGE_APP_PASSWORD postgres \
  psql -h 127.0.0.1 -U "${POSTGRES_USER:-postgres}" -d refuge_powersync -v ON_ERROR_STOP=1 <<'SQL'
\getenv powersync_pw POWERSYNC_ROLE_PASSWORD
\getenv app_pw REFUGE_APP_PASSWORD
ALTER ROLE powersync_role WITH PASSWORD :'powersync_pw';
ALTER ROLE refuge_app WITH PASSWORD :'app_pw';
SQL

unset PGPASSWORD POWERSYNC_ROLE_PASSWORD REFUGE_APP_PASSWORD
```

- An **existing database** that lacks `crud_upload_receipts` or sanctuary tables
  must be prepared once by a privileged role in a single transaction. If
  `refuge_app` or `powersync_role` owns schema `public` (or `crud_upload_receipts`)
  and `refuge_admin` does not yet exist, create `refuge_admin` first (see
  [`serverpod/refuge_ps_server/README.md`](../../serverpod/refuge_ps_server/README.md)).
  `psql` prompts for the password on stdin when `PGPASSWORD` is unset:

```sh
psql -v ON_ERROR_STOP=1 --single-transaction \
  -h 127.0.0.1 -p "${POSTGRES_PORT:-55433}" \
  -d refuge_powersync -U "${POSTGRES_USER:-postgres}" \
  -c "DO \$\$ BEGIN IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'refuge_admin') THEN CREATE ROLE refuge_admin NOLOGIN; END IF; END \$\$;" \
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
     psql -U "${POSTGRES_USER:-postgres}" -d refuge_powersync -tAc 'SHOW wal_level'
   ```
   Expected: `logical`.
2. **PowerSync Open Edition:**
   ```sh
   curl -fsS "http://127.0.0.1:${PS_HOST_PORT:-8085}/probes/liveness"
   ```
3. **Serverpod web & endpoints:**
   ```sh
   curl -fsS "http://127.0.0.1:${SERVERPOD_WEB_PORT:-8182}/healthz"
   ```
   ```sh
   curl -sS -o /dev/null -w '%{http_code}\n' -X POST "http://127.0.0.1:${SERVERPOD_WEB_PORT:-8182}/api/auth/token" \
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
