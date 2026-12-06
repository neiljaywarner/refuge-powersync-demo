# ADR 0006: Run a parallel Serverpod backend alongside the Dart gateway

## TL;DR

This work adds a second server, built with Serverpod, beside the Dart gateway that already checks sign-in and saves community data. Serverpod keeps the app and the server in Dart, with typed endpoints, generated client code, and database migrations included. The current gateway stays in place, including its tests and CI, and both servers have to keep working side by side. Sign-in still comes from Firebase: the server checks a Firebase token, then gives the app a PowerSync token for that same person. The new server is for preprod only, on the self-hosted Postgres 16 and PowerSync stack, and it must leave production and the live site config alone. Tickets follow this order: record this decision, scaffold Serverpod and a separate CI job, add Firebase checks and PowerSync tokens, add the save endpoint, run the same behavior tests against both servers, then add a separate preprod compose service and a runbook. Both servers stay until those shared tests pass on each and someone explicitly chooses one.

## Status

Accepted

## Context

The demo's plain-Dart gateway signs a PowerSync JWT and writes
community rows with idempotent `ON CONFLICT` SQL. That gateway lives
in `server/` on PR #10. It is not on `main` yet. This ADR does not
edit #10, #6, #7, #9, or #13.

ADR `0001` through `0005` are on unmerged PR #7. This record is
`0006` so the series stays in order when that PR lands.

The owner asked for a duplicate Serverpod backend, running beside the
gateway, for preprod only. Firebase Auth remains the identity source.
Postgres 16 with logical replication and PowerSync Open Edition
(`storage: type: postgresql`) remain the data plane. The VPS is
IPv4-only. Production Caddy and the live sync config stay untouched.

## Decision

Add a second backend under a new top-level `serverpod/` directory.
Leave the gateway, its tests, and its CI in place. Both must keep
working.

Serverpod verifies a Firebase ID token and mints a PowerSync JWT
whose `sub` is that same Firebase uid. The JWT matches the gateway's
PowerSync shape: HS256, `kid` of `demo`, `aud` of `powersync`, signed
with the placeholder `PS_JWK_K`. Serverpod does not grow a password
store. The gateway's existing login route stays on the gateway.

CRUD upload mirrors the gateway contract: `PUT` and `DELETE` on
`/api/crud/{table}/{id}` for `sanctuary_spaces`,
`sanctuary_reflections`, `sanctuary_comments`, and `direct_messages`,
with the same ownership rules and `ON CONFLICT (id) DO UPDATE`.

One shared contract suite will run against both base URLs. A later
slice adds compose project `refuge_ps_serverpod`, separate from the
gateway compose and from `refuge_ps_live`. Refuge packages, when
imported, come from the Forgejo pub at `pub.refugesite.com`.

## Reasons

Serverpod gives typed endpoints and generated client code, so the
phone app and the server stay in Dart. It includes an ORM and
migrations, which the hand-written gateway SQL does not. It has an
active community and documentation. Those are the reasons to build
the duplicate in Serverpod while the gateway keeps serving.

## Alternatives considered

Keep the plain-Dart gateway as the only server. That avoids a second
implementation. It also forgoes Serverpod's codegen, ORM, and
migrations, which is what this trial is for.

Move the gateway to Serverpod now and delete `server/`. The owner
asked for a duplicate first, so both paths stay until the exit
criteria below are met.

Use Supabase Auth or a hosted database. Already rejected for this
demo: the host we care about is IPv4-only, and the demo stays on
self-hosted Postgres 16 with PowerSync Open Edition.

Stand up a second hand-written Dart process with no Serverpod. That
copies maintenance cost without the typed endpoints or migrations.

## Consequences

Two implementations of token minting and CRUD have to be kept in
agreement. The shared contract tests are the check. Until those tests
exist, drift is a real risk.

The VPS is IPv4-only. Serverpod must bind IPv4, and Firebase
certificate fetches must succeed over IPv4.

PowerSync compatibility is a risk. Serverpod migrations must stay
additive and must leave the logical-replication publication and the
gateway's tables usable. Migrations live under `serverpod/`. They do
not edit the gateway's init SQL on #10.

Firebase token verification can fail closed on a bad signature, the
wrong project audience, or an expired token. Tests inject
certificates and a clock so CI does not depend on Google. Tokens are
not logged. The repo holds placeholders only.

Preprod compose for Serverpod is its own project. It does not change
existing compose services. It does not write
`/opt/refuge-demo/infra/Caddyfile` or
`/opt/refuge-demo/infra/powersync/sync-config.yaml`.

## Exit criteria

Keep both backends until a follow-up ADR records a choice, and only
after all of these are true:

- The shared contract tests have passed against the gateway and
  against Serverpod (JWT claim shape and CRUD rules).
- A preprod PowerSync replication check has shown a write from each
  backend. That check needs VPS access and is outside these pull
  requests.
- The owner accepts which backend remains.

"Two are better than one, because they have a good reward for their toil." — Ecclesiastes 4:9 (ESV)

> Tiny Prayer: Keep this second server honest beside the first, and keep production and every secret outside its reach.
