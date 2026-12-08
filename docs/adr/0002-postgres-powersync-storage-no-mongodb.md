# ADR 0002: PowerSync Open Edition uses postgresql storage, not MongoDB

## Status

Accepted

## Decision

PowerSync Open Edition (`journeyapps/powersync-service`) stores sync buckets
in Postgres. `infra/powersync/service.yaml` sets `storage.type: postgresql`
and points at the `powersync_storage` database on the same Postgres 16
server. MongoDB is not part of the compose file, the sync config, or the
client.

Sync rules are Edition 3 (`config.edition: 3`) in `sync-config.yaml`, with
`sanctuary_community` and `member_private` streams. `member_private` filters
direct messages with `auth.user_id()`, which is the JWT `sub` claim.

## Consequences

One Postgres server is enough on Postgres 14 and newer. The storage role can
create its schema. CI and the verifier must fail closed if a config
reintroduces a Mongo connection URL. `tool/ci_guard.dart` rejects that scheme.
