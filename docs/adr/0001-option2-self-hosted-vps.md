# ADR 0001: Self-hosted Postgres 16, zero Supabase, public MIT demo

## Status

Accepted

## Decision

This demo runs on self-hosted Postgres 16 with `wal_level=logical`. It does
not use Supabase for auth, database, or storage. Supabase Free direct
Postgres is IPv6-only, and the demo host we care about is IPv4-only.

The app lives in this public MIT repository. It is isolated from
`neiljaywarner/refuge-demo` production Caddy. A later deploy may sit behind
`bemademo.refugesite.com`. That step is `[REQUIRES VPS SSH]` and must not
overwrite `/opt/refuge-demo/infra/Caddyfile` or the live
`demo.refugesite.com` sync routes.

## Consequences

Auth and CRUD are our pure-Dart gateway (ADR 0005), not Supabase Auth.
Operators keep a separate compose project from the refuge-demo stack.
