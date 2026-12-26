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
`replace-me` placeholders. `tool/ci_guard.dart` enforces `replace-me`
placeholders for the Forgejo token and `PS_JWK_K`; keep database password
entries as `replace-me` as well.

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

Read only the non-secret connection values needed by the operator shell without
sourcing `serverpod/.env` as shell code (Compose `.env` values are not shell-
escaped and must never be evaluated with `.` / `source`):

```sh
read_env_var() {
  python3 -c '
import sys
key = sys.argv[1]
val = ""
with open("serverpod/.env", encoding="utf-8") as f:
    for line in f:
        line = line.rstrip("\r\n")
        if not line or line.lstrip().startswith("#") or "=" not in line:
            continue
        k, v = line.split("=", 1)
        if k.strip() == key:
            if len(v) >= 2 and v[0] == v[-1] and v[0] in ("\"", "\x27"):
                v = v[1:-1]
            val = v
print(val, end="")
' "$1"
}

POSTGRES_USER="$(read_env_var POSTGRES_USER)"
POSTGRES_USER="${POSTGRES_USER:-postgres}"
POSTGRES_PORT="$(read_env_var POSTGRES_PORT)"
POSTGRES_PORT="${POSTGRES_PORT:-55433}"
PS_HOST_PORT="$(read_env_var PS_HOST_PORT)"
PS_HOST_PORT="${PS_HOST_PORT:-8085}"
SERVERPOD_WEB_PORT="$(read_env_var SERVERPOD_WEB_PORT)"
SERVERPOD_WEB_PORT="${SERVERPOD_WEB_PORT:-8182}"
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

PGPASSWORD="$(read_env_var POSTGRES_PASSWORD)"
export PGPASSWORD
deadline=$(( $(date +%s) + 60 ))
until timeout 5 docker compose -f serverpod/compose.yaml --env-file serverpod/.env exec -T \
  -e PGPASSWORD postgres \
  psql -h 127.0.0.1 -U "${POSTGRES_USER}" -d refuge_powersync -tAc 'SELECT 1' >/dev/null 2>&1; do
  if [ "$(date +%s)" -ge "${deadline}" ]; then
    echo "Timed out waiting for postgres TCP readiness after 60s." >&2
    unset PGPASSWORD
    exit 1
  fi
  sleep 1
done

# Install echo restoration before disabling echo so Ctrl-C restores the terminal.
trap 'stty echo' EXIT INT TERM
stty -echo
printf 'New password for powersync_role: '; IFS= read -r POWERSYNC_ROLE_PASSWORD; printf '\n'
printf 'New password for refuge_app: '; IFS= read -r REFUGE_APP_PASSWORD; printf '\n'
stty echo
trap - EXIT INT TERM
export POWERSYNC_ROLE_PASSWORD REFUGE_APP_PASSWORD

# Pass passwords via container env + stdin \getenv + psql :'var' literal quoting
# so special characters never undergo shell or SQL expansion. Preserve psql's
# exit status across cleanup.
docker compose -f serverpod/compose.yaml --env-file serverpod/.env exec -T \
  -e PGPASSWORD -e POWERSYNC_ROLE_PASSWORD -e REFUGE_APP_PASSWORD postgres \
  psql -h 127.0.0.1 -U "${POSTGRES_USER}" -d refuge_powersync -v ON_ERROR_STOP=1 <<'SQL'
\getenv powersync_pw POWERSYNC_ROLE_PASSWORD
\getenv app_pw REFUGE_APP_PASSWORD
ALTER ROLE powersync_role WITH PASSWORD :'powersync_pw';
ALTER ROLE refuge_app WITH PASSWORD :'app_pw';
SQL
rc=$?
unset PGPASSWORD POWERSYNC_ROLE_PASSWORD REFUGE_APP_PASSWORD
(exit "$rc")
```

- An **existing database** that lacks `crud_upload_receipts` or sanctuary tables
  must be prepared once by a privileged role in a single transaction. If
  `refuge_app` or `powersync_role` owns schema `public` (or `crud_upload_receipts`)
  and `refuge_admin` does not yet exist, create `refuge_admin` first (see
  [`serverpod/refuge_ps_server/README.md`](../../serverpod/refuge_ps_server/README.md)).
  `psql` prompts for the password on stdin when `PGPASSWORD` is unset:

```sh
psql -v ON_ERROR_STOP=1 --single-transaction \
  -h 127.0.0.1 -p "${POSTGRES_PORT}" \
  -d refuge_powersync -U "${POSTGRES_USER}" \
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
     psql -U "${POSTGRES_USER}" -d refuge_powersync -tAc 'SHOW wal_level'
   ```
   Expected: `logical`.
2. **PowerSync Open Edition:**
   ```sh
   curl -fsS "http://127.0.0.1:${PS_HOST_PORT}/probes/liveness"
   ```
3. **Serverpod web & endpoints:**
   ```sh
   curl -fsS "http://127.0.0.1:${SERVERPOD_WEB_PORT}/healthz"
   ```
   ```sh
   curl -sS -o /dev/null -w '%{http_code}\n' -X POST "http://127.0.0.1:${SERVERPOD_WEB_PORT}/api/auth/token" \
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
