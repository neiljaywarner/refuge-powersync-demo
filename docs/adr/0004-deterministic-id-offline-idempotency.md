# ADR 0004: Deterministic client ids for offline idempotency

## Status

Accepted

## Decision

Client-created row ids are deterministic, in the sense of PowerSync Dart
discussion #977: the same logical write must not become two rows when the
client retries or the user double-taps.

`DeterministicId` is the first 16 bytes of SHA-256 over

`authorId | parentOrSpaceId | normalizedBody | utcMinuteBucket`

formatted as a UUID string. The version nibble is set to 4 and the variant
bits to the RFC 4122 pattern so Postgres `TEXT` primary keys and PowerSync
row ids stay in UUIDv4 form. The id is not a random UUID v4. Random ids would
split one double-tap into two rows.

The local write is `INSERT OR REPLACE` on that id. The gateway write is
`INSERT ... ON CONFLICT (id) DO UPDATE`. Both paths keep a single row.

The minute bucket is intentional for separate submissions. Rapid
double-taps or retries that cross a UTC minute boundary retain one shared
operation identity so identical taps coalesce into one row, while a later
intentional reflection receives a distinct identity.

## Consequences

Tests must show one SQLite row and one server row for two identical writes.
A second client may sync that single row and must not see another user's
direct messages.
