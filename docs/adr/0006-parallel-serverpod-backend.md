# ADR 0006: Serverpod replaces the plain-Dart gateway

## TL;DR

Serverpod will replace the plain Dart gateway, because keeping two servers would add clutter this demo does not need. We still move one job at a time, each with its own tests, so the app keeps working during the change. Sign-in still comes from Firebase: the server checks a Firebase token, then gives the app a PowerSync token for that same person. The new server is for preprod only until you explicitly approve any production change. The same behavior tests run against both servers until they match, and only then does a last change remove the old gateway and its checks. Production Cloud Functions are a separate track: simple web endpoints move first, one at a time, with a switch back to today's function, and functions that start from a database or account event stay in Firebase until a safe handoff exists. Nothing here is deployed, and the live site config stays as it is.

## Status

Accepted. Replaces the parallel-backend wording adopted earlier on Dec 6, 2026.

The file name still says `parallel`, from the first commit on this pull request. The decision in this document is the migration below.

## Decision change

On Dec 6, 2026, at 3:27 PM CT, the owner changed this decision. Earlier that day the plan was a permanent second backend beside the plain-Dart gateway. Serverpod now takes over. The reason is less clutter than two backends. The owner approved moving one endpoint or function per pull request when that is the clearer cut.

## Context

The demo's plain-Dart gateway signs a PowerSync JWT and writes community rows with idempotent `ON CONFLICT` SQL. That gateway lives in `server/` on PR #10. It is not on `main` yet. This ADR does not edit #10, #6, #7, #9, or #13.

ADR `0001` through `0005` are on unmerged PR #7. This record is `0006` so the series stays in order when that PR lands.

Firebase Auth remains the identity source. Postgres 16 with logical replication and PowerSync Open Edition (`storage: type: postgresql`) remain the data plane. The VPS is IPv4-only. Production Caddy and the live sync config stay untouched. Production deploys and Firestore rule changes wait for an explicit owner approval. This work does not deploy anything.

## Decision

Build the replacement under a new top-level `serverpod/` directory. Migrate one endpoint or function per pull request. Each pull request carries the tests for that function.

The gateway, its tests, and its CI stay until a shared contract suite passes on Serverpod. That suite runs against both base URLs until the results match. A final pull request then removes the gateway and its CI job. That removal is the last gateway step, and it waits on the green suite.

Serverpod verifies a Firebase ID token and mints a PowerSync JWT whose `sub` is that same Firebase uid. The JWT matches the gateway's PowerSync shape: HS256, `kid` of `demo`, `aud` of `powersync`, signed with the placeholder `PS_JWK_K`. Serverpod does not grow a password store. The gateway's login route stays until the removal pull request.

CRUD upload mirrors the gateway contract: `PUT` and `DELETE` on `/api/crud/{table}/{id}` for `sanctuary_spaces`, `sanctuary_reflections`, `sanctuary_comments`, and `direct_messages`, with the same ownership rules and `ON CONFLICT (id) DO UPDATE`.

Refuge packages, when imported, come from the Forgejo pub at `pub.refugesite.com`. Preprod compose for Serverpod is its own project, `refuge_ps_serverpod`, separate from the gateway compose and from `refuge_ps_live`.

## Reasons

Serverpod gives typed endpoints and generated client code, so the phone app and the server stay in Dart. It includes an ORM and migrations, which the hand-written gateway SQL does not. It has an active community and documentation.

One server at the end is less to run and less to keep in agreement than a permanent pair. The temporary overlap exists only so each function can be proved before the old one is deleted.

## Alternatives considered

Keep the plain-Dart gateway as the only server. That avoids a move. It also forgoes Serverpod's codegen, ORM, and migrations.

Keep both backends permanently. That was the decision earlier on Dec 6, 2026. It was set aside the same day because two backends are more clutter than this demo should carry.

Move every endpoint in one pull request and delete `server/` immediately. The owner asked for one function per pull request, with tests on each, so a single cutover is the wrong size.

Use Supabase Auth or a hosted database. Already rejected for this demo: the host we care about is IPv4-only, and the demo stays on self-hosted Postgres 16 with PowerSync Open Edition.

Stand up another hand-written Dart process with no Serverpod. That adds maintenance cost without typed endpoints or migrations.

## Consequences

Until the removal pull request, two implementations of token minting and CRUD have to stay in agreement. The shared contract tests are the check. A skip is not a pass. The gateway leg fails closed while `server/` is absent from the branch under test. Do not copy the gateway off PR #10 to paper over that gap.

The VPS is IPv4-only. Serverpod must bind IPv4, and Firebase certificate fetches must succeed over IPv4.

PowerSync compatibility is a risk. Serverpod migrations must stay additive and must leave the logical-replication publication and the gateway's tables usable until the gateway is removed. Migrations live under `serverpod/`. They do not edit the gateway's init SQL on #10.

Firebase token verification can fail closed on a bad signature, the wrong project audience, or an expired token. Tests inject certificates and a clock so CI does not depend on Google. Tokens are not logged. The repo holds placeholders only.

Preprod compose for Serverpod does not change existing compose services. It does not write `/opt/refuge-demo/infra/Caddyfile` or `/opt/refuge-demo/infra/powersync/sync-config.yaml`.

## Production Firebase Cloud Functions

Read-only inventory of `functions/src/index.js` on the default branch of the refuge repo, taken Dec 6, 2026. The functions package exports two functions. No callable, Auth, or scheduled trigger appears in that file.

| Function | Trigger | Migration |
| --- | --- | --- |
| `mintStreamCallToken` | HTTPS `onRequest` (public invoker) | First. One pull request. A flag defaults to the existing Cloud Function. |
| `calmDirectMessageEmail` | Firestore `onDocumentCreated` on `direct_messages/{messageId}` | Stays in Firebase until a safe bridge is designed. |

HTTPS and callable functions move before trigger-based ones. Each moved function is one pull request and keeps a fallback to the Cloud Function that already runs. Trigger-based functions stay in Firebase unless that bridge exists. No production deploy and no Firestore rule change ships in these pull requests. Both wait for an explicit owner approval.

## Exit criteria

The gateway removal pull request merges only after the shared contract suite has passed on Serverpod. Until that run is green, the gateway and its CI job stay. Production Cloud Function deploys and Firestore rule changes are a separate approval. A Firestore-triggered function stays where it is until a bridge issue designs a safe handoff and the owner approves the change.

"But all things should be done decently and in order." — 1 Corinthians 14:40 (ESV)

> Tiny Prayer: Lead this move one function at a time, and keep production and the old gateway in place until the tests say the new server is ready.
