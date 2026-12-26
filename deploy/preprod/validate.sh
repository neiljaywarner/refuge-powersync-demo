#!/usr/bin/env bash
# Structural checks, then Compose config and Caddy snippet syntax.
# Exits non-zero when the preprod package is incomplete or invalid.
set -euo pipefail

root="$(cd "$(dirname "$0")/../.." && pwd)"
preprod="$root/deploy/preprod"
fail() {
  printf 'FAIL: %s\n' "$*" >&2
  exit 1
}

require_file() {
  [[ -f "$1" ]] || fail "missing $1"
}

require_file "$preprod/compose.yaml"
require_file "$preprod/Caddyfile.snippet"
require_file "$preprod/Caddyfile.serverpod.snippet"
require_file "$preprod/.env.example"
require_file "$preprod/.gitignore"
require_file "$preprod/RUNBOOK.md"
require_file "$root/.github/workflows/preprod.yml"

has() {
  local file="$1"
  local needle="$2"
  grep -F -q -- "$needle" "$file" || fail "$file missing [$needle]"
}

has "$preprod/compose.yaml" "name: refuge_ps_live"
has "$preprod/compose.yaml" "refuge_ps_live_net"
has "$preprod/compose.yaml" "refuge_ps_live_pgdata"
has "$preprod/compose.yaml" "refuge_ps_live_postgres"
has "$preprod/compose.yaml" "refuge_ps_live_powersync"
has "$preprod/compose.yaml" "refuge_ps_live_gateway"
has "$preprod/compose.yaml" "postgres:16"
has "$preprod/compose.yaml" "journeyapps/powersync-service"
has "$preprod/compose.yaml" "start"
has "$preprod/compose.yaml" "unified"
has "$preprod/compose.yaml" "wal_level=logical"
has "$preprod/compose.yaml" "max_wal_senders=10"
has "$preprod/compose.yaml" "max_replication_slots=10"
has "$preprod/compose.yaml" "max_slot_wal_keep_size=1GB"
has "$preprod/compose.yaml" "infra/powersync"
has "$preprod/compose.yaml" "infra/postgres/01-init.sql"
has "$preprod/compose.yaml" "POWERSYNC_CONFIG_PATH"
has "$preprod/compose.yaml" "/probes/liveness"
has "$preprod/compose.yaml" "GATEWAY_IMAGE"
has "$preprod/compose.yaml" "POSTGRES_PASSWORD_URI"
if grep -F -q '${POSTGRES_PASSWORD}@' "$preprod/compose.yaml"; then
  fail "database URLs must not embed the literal POSTGRES_PASSWORD"
fi
python3 - "$preprod/compose.yaml" <<'PY'
import sys

text = open(sys.argv[1], encoding="utf-8").read()
start = text.find("\n  gateway:\n")
end = text.find("\nnetworks:\n", start)
gateway = text[start:end]
if "CMD-SHELL" in gateway or "wget" in gateway or "curl" in gateway or "bash" in gateway:
    raise SystemExit(
        "gateway service must not probe with a shell or an HTTP client inside the image"
    )
PY

if grep -qi 'mongo' "$preprod/compose.yaml"; then
  fail "compose.yaml must not declare a second bucket-storage service"
fi
if grep -Eq '^[[:space:]]*ports:' "$preprod/compose.yaml"; then
  fail "compose.yaml must not publish host ports"
fi
if grep -Eq '0\.0\.0\.0' "$preprod/compose.yaml"; then
  fail "compose.yaml must not bind every interface"
fi

has "$preprod/Caddyfile.snippet" "(refuge_ps_live_routes)"
has "$preprod/Caddyfile.snippet" "bemademo.refugesite.com"
has "$preprod/Caddyfile.snippet" "/sync*"
has "$preprod/Caddyfile.snippet" "/write-checkpoint*"
has "$preprod/Caddyfile.snippet" "/probes*"
has "$preprod/Caddyfile.snippet" "/powersync*"
has "$preprod/Caddyfile.snippet" "/api/*"
has "$preprod/Caddyfile.snippet" "/healthz"
has "$preprod/Caddyfile.snippet" "refuge_ps_live_powersync:8080"
has "$preprod/Caddyfile.snippet" "refuge_ps_live_gateway:8080"
has "$preprod/Caddyfile.snippet" "demo.refugesite.com"

has "$preprod/Caddyfile.serverpod.snippet" "(refuge_ps_serverpod_routes)"
has "$preprod/Caddyfile.serverpod.snippet" "/sync*"
has "$preprod/Caddyfile.serverpod.snippet" "/write-checkpoint*"
has "$preprod/Caddyfile.serverpod.snippet" "/probes*"
has "$preprod/Caddyfile.serverpod.snippet" "/powersync {"
has "$preprod/Caddyfile.serverpod.snippet" "/powersync/*"
if grep -F -q "/powersync*" "$preprod/Caddyfile.serverpod.snippet"; then
  fail "Serverpod Caddy snippet must not use /powersync* (would shadow /powersync_db.worker.js)"
fi
has "$preprod/Caddyfile.serverpod.snippet" "/healthz"
has "$preprod/Caddyfile.serverpod.snippet" "/batch"
has "$preprod/Caddyfile.serverpod.snippet" "/api/*"
has "$preprod/Caddyfile.serverpod.snippet" "refuge_ps_serverpod_powersync:8080"
has "$preprod/Caddyfile.serverpod.snippet" "refuge_ps_serverpod_api:8082"
has "$preprod/Caddyfile.serverpod.snippet" "refuge_ps_serverpod_net"
has "$preprod/Caddyfile.serverpod.snippet" "SPA fallback"
if grep -Eq 'refuge_ps_live_(powersync|gateway|postgres|net)' \
  "$preprod/Caddyfile.serverpod.snippet"; then
  fail "Serverpod Caddy snippet must not target refuge_ps_live containers"
fi
if grep -Eq 'belong-dev\.refugesite\.com[[:space:]]*\{' \
  "$preprod/Caddyfile.serverpod.snippet"; then
  fail "Serverpod Caddy snippet must not open a belong-dev site block"
fi
if grep -Eq 'bemademo\.refugesite\.com[[:space:]]*\{' \
  "$preprod/Caddyfile.serverpod.snippet"; then
  fail "Serverpod Caddy snippet must not open a bemademo site block"
fi
python3 - "$preprod/Caddyfile.serverpod.snippet" <<'PY'
import sys

text = open(sys.argv[1], encoding="utf-8").read()
routes_at = text.find("(refuge_ps_serverpod_routes)")
if routes_at < 0:
    raise SystemExit("Serverpod snippet missing (refuge_ps_serverpod_routes)")
block = text[routes_at:]
needed = (
    "handle /sync*",
    "handle /write-checkpoint*",
    "handle /probes*",
    "handle /powersync {",
    "handle /powersync/*",
    "handle /healthz",
    "handle /batch",
    "handle /api/*",
    "refuge_ps_serverpod_powersync:8080",
    "refuge_ps_serverpod_api:8082",
)
for needle in needed:
    if needle not in block:
        raise SystemExit(f"Serverpod routes missing {needle}")
if "try_files" in block:
    raise SystemExit(
        "Serverpod named routes must not include the SPA try_files fallback"
    )
PY

if grep -Eq '(^|[^A-Za-z0-9])demo\.refugesite\.com[[:space:]]*\{' "$preprod/Caddyfile.snippet"; then
  fail "Caddy snippet must not open a demo.refugesite.com site block"
fi
if grep -Eq 'belong-qa\.refugesite\.com[[:space:]]*\{' "$preprod/Caddyfile.snippet"; then
  fail "Caddy snippet must not open a second belong-qa site block"
fi
has "$preprod/Caddyfile.snippet" "(refuge_ps_bemademo_isolation)"
has "$preprod/Caddyfile.snippet" 'Cross-Origin-Opener-Policy "same-origin"'
has "$preprod/Caddyfile.snippet" 'Cross-Origin-Embedder-Policy "require-corp"'
has "$preprod/Caddyfile.snippet" "import refuge_ps_bemademo_isolation"
if grep -Pzo '(?s)root \* /srv/sites/bemademo\n\ttry_files' "$preprod/Caddyfile.snippet" \
  >/dev/null 2>&1; then
  fail "bemademo try_files must live inside handle after refuge_ps_live_routes"
fi
has "$preprod/RUNBOOK.md" "flutter build web"
has "$preprod/RUNBOOK.md" "Path C"
has "$preprod/RUNBOOK.md" "(refuge_ps_bemademo_isolation)"
has "$preprod/RUNBOOK.md" "curl -I https://bemademo.refugesite.com/"
has "$preprod/RUNBOOK.md" "web/index.html"
has "$preprod/RUNBOOK.md" "Cross-Origin-Opener-Policy: same-origin"
has "$preprod/RUNBOOK.md" "Cross-Origin-Embedder-Policy: require-corp"

has "$preprod/.gitignore" ".env"
has "$preprod/.env.example" "COMPOSE_PROJECT_NAME=refuge_ps_live"
has "$preprod/.env.example" "POSTGRES_PASSWORD='replace-me'"
has "$preprod/.env.example" "POSTGRES_PASSWORD_URI='replace-me'"
has "$preprod/.env.example" "PS_JWK_K=replace-me"
has "$preprod/.env.example" "GATEWAY_IMAGE=refuge-powersync-gateway:m2"
if grep -Eq '[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}' "$preprod/.env.example"; then
  fail ".env.example must not contain an email address"
fi

has "$preprod/RUNBOOK.md" "/opt/refuge-demo/infra/Caddyfile"
has "$preprod/RUNBOOK.md" "/opt/refuge-demo/infra/powersync/sync-config.yaml"
has "$preprod/RUNBOOK.md" "caddy validate"
has "$preprod/RUNBOOK.md" "demo.refugesite.com"
has "$preprod/RUNBOOK.md" "/sync/stream"
has "$preprod/RUNBOOK.md" "git pull"
has "$preprod/RUNBOOK.md" "/opt/refuge-powersync-demo"
has "$preprod/RUNBOOK.md" "Psalm 46:1"
has "$preprod/RUNBOOK.md" "Tiny Prayer"
has "$preprod/RUNBOOK.md" "belong-qa.refugesite.com"
has "$preprod/RUNBOOK.md" "bemademo.refugesite.com"
has "$preprod/RUNBOOK.md" "POSTGRES_PASSWORD_URI"
has "$preprod/RUNBOOK.md" "before every site block"
has "$preprod/RUNBOOK.md" "single quotes"
has "$preprod/RUNBOOK.md" 'refuge_ps_live_net'
if grep -F -q 'docker exec refuge_ps_live_gateway' "$preprod/RUNBOOK.md"; then
  fail "runbook must not exec a shell inside the gateway image"
fi
if grep -F -q 'append only the `(refuge_ps_live_routes)` block, then add `import refuge_ps_live_routes` inside' "$preprod/RUNBOOK.md"; then
  fail "runbook imports refuge_ps_live_routes before that snippet is defined"
fi
python3 - "$preprod/RUNBOOK.md" "$preprod/.env.example" <<'PY'
import re
import sys

ipv4 = re.compile(
    r"\b(?:(?:25[0-5]|2[0-4]\d|[01]?\d\d?)\.){3}(?:25[0-5]|2[0-4]\d|[01]?\d\d?)\b"
)
for path in sys.argv[1:]:
    text = open(path, encoding="utf-8").read()
    for match in ipv4.finditer(text):
        if match.group(0) in {"127.0.0.1", "0.0.0.0"}:
            continue
        raise SystemExit(f"{path} contains raw IP {match.group(0)}")
PY

has "$root/.github/workflows/preprod.yml" "deploy/preprod/validate.sh"
if ! grep -Eq 'ubuntu-latest' "$root/.github/workflows/preprod.yml"; then
  fail "preprod workflow must run on a GitHub-hosted runner"
fi

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/powersync"
printf 'storage:\n  type: postgresql\n' >"$tmp/powersync/service.yaml"
printf 'config:\n  edition: 3\n' >"$tmp/powersync/sync-config.yaml"
printf 'SELECT 1;\n' >"$tmp/init.sql"

if command -v docker >/dev/null 2>&1 && docker compose version >/dev/null 2>&1; then
  compose_bin=(docker compose)
elif command -v docker-compose >/dev/null 2>&1; then
  compose_bin=(docker-compose)
else
  fail "docker compose is required to validate the compose file"
fi

rendered="$tmp/compose-config.json"
M2_POWERSYNC_DIR="$tmp/powersync" \
M2_POSTGRES_INIT="$tmp/init.sql" \
POSTGRES_PASSWORD='alpha#beta' \
POSTGRES_PASSWORD_URI='alpha%23beta' \
  "${compose_bin[@]}" \
  --project-name refuge_ps_live \
  --env-file "$preprod/.env.example" \
  -f "$preprod/compose.yaml" \
  config --format json \
  >"$rendered"

python3 - "$rendered" <<'PY'
import json
import sys

with open(sys.argv[1], encoding="utf-8") as handle:
    doc = json.load(handle)

name = doc.get("name")
if name != "refuge_ps_live":
    raise SystemExit(f"rendered project name is {name!r}")

services = doc.get("services") or {}
for required in ("postgres", "powersync", "gateway"):
    if required not in services:
        raise SystemExit(f"rendered compose missing service {required}")

for service_name, service in services.items():
    if service.get("ports"):
        raise SystemExit(f"{service_name} publishes host ports")
    image = service.get("image") or ""
    if "mongo" in image.lower():
        raise SystemExit(f"{service_name} uses a forbidden image")

postgres = services["postgres"]
if "postgres:16" not in (postgres.get("image") or ""):
    raise SystemExit("postgres image must stay on 16")
command = " ".join(postgres.get("command") or [])
for flag in (
    "wal_level=logical",
    "max_wal_senders=10",
    "max_replication_slots=10",
    "max_slot_wal_keep_size=1GB",
):
    if flag not in command:
        raise SystemExit(f"postgres command missing {flag}")

powersync = services["powersync"]
if "journeyapps/powersync-service" not in (powersync.get("image") or ""):
    raise SystemExit("powersync image must be the Open Edition service image")
ps_command = powersync.get("command") or []
if ps_command[:3] != ["start", "-r", "unified"]:
    raise SystemExit(f"powersync command is {ps_command!r}")

networks = doc.get("networks") or {}
names = {item.get("name") for item in networks.values()}
if "refuge_ps_live_net" not in names:
    raise SystemExit(f"networks are {names!r}")

volumes = doc.get("volumes") or {}
volume_names = {item.get("name") for item in volumes.values()}
if "refuge_ps_live_pgdata" not in volume_names:
    raise SystemExit(f"volumes are {volume_names!r}")


def env_map(service):
    env = service.get("environment") or {}
    if isinstance(env, dict):
        return {str(key): "" if value is None else str(value) for key, value in env.items()}
    parsed = {}
    for item in env:
        if isinstance(item, str) and "=" in item:
            key, value = item.split("=", 1)
            parsed[key] = value
    return parsed


raw_password = "alpha#beta"
encoded_password = "alpha%23beta"
if env_map(postgres).get("POSTGRES_PASSWORD") != raw_password:
    raise SystemExit("postgres must keep the literal password")
for service_name, keys in (
    ("powersync", ("PS_REPLICATION_URI", "PS_STORAGE_URI")),
    ("gateway", ("DATABASE_URL",)),
):
    env = env_map(services[service_name])
    for key in keys:
        value = env.get(key, "")
        if encoded_password not in value or raw_password in value:
            raise SystemExit(f"{service_name} {key} must use the URI-encoded password")
PY

caddyfile="$tmp/Caddyfile"
if command -v caddy >/dev/null 2>&1; then
  cat >"$caddyfile" <<EOF
{
	admin off
	auto_https off
}
import ${preprod}/Caddyfile.snippet
EOF
  caddy validate --config "$caddyfile" --adapter caddyfile
  serverpod_caddyfile="$tmp/Caddyfile.serverpod"
  cat >"$serverpod_caddyfile" <<EOF
{
	admin off
	auto_https off
}
import ${preprod}/Caddyfile.serverpod.snippet
:80 {
	root * /srv/sites/belong-dev
	import refuge_ps_serverpod_routes
	handle {
		try_files {path} /index.html
		file_server
	}
}
EOF
  python3 - "$serverpod_caddyfile" <<'PY'
import sys

text = open(sys.argv[1], encoding="utf-8").read()
import_at = text.find("import refuge_ps_serverpod_routes")
spa_at = text.find("try_files {path} /index.html")
if import_at < 0 or spa_at < 0 or import_at > spa_at:
    raise SystemExit(
        "Serverpod routes must be imported before the SPA try_files fallback"
    )
PY
  caddy validate --config "$serverpod_caddyfile" --adapter caddyfile
elif command -v docker >/dev/null 2>&1; then
  cat >"$caddyfile" <<EOF
{
	admin off
	auto_https off
}
import /snippet/Caddyfile.snippet
EOF
  docker run --rm \
    -v "$caddyfile:/etc/caddy/Caddyfile:ro" \
    -v "$preprod/Caddyfile.snippet:/snippet/Caddyfile.snippet:ro" \
    caddy:2 \
    caddy validate --config /etc/caddy/Caddyfile --adapter caddyfile
  serverpod_caddyfile="$tmp/Caddyfile.serverpod"
  cat >"$serverpod_caddyfile" <<EOF
{
	admin off
	auto_https off
}
import /snippet/Caddyfile.serverpod.snippet
:80 {
	root * /srv/sites/belong-dev
	import refuge_ps_serverpod_routes
	handle {
		try_files {path} /index.html
		file_server
	}
}
EOF
  python3 - "$serverpod_caddyfile" <<'PY'
import sys

text = open(sys.argv[1], encoding="utf-8").read()
import_at = text.find("import refuge_ps_serverpod_routes")
spa_at = text.find("try_files {path} /index.html")
if import_at < 0 or spa_at < 0 or import_at > spa_at:
    raise SystemExit(
        "Serverpod routes must be imported before the SPA try_files fallback"
    )
PY
  docker run --rm \
    -v "$serverpod_caddyfile:/etc/caddy/Caddyfile:ro" \
    -v "$preprod/Caddyfile.serverpod.snippet:/snippet/Caddyfile.serverpod.snippet:ro" \
    caddy:2 \
    caddy validate --config /etc/caddy/Caddyfile --adapter caddyfile
else
  fail "caddy is required to validate the snippet"
fi

printf 'preprod validation passed\n'
