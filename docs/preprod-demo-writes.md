# Pre-prod demo writes (refuge#1329)

Pre-prod only. This applies to the belong-dev Serverpod stack, where
`ALLOW_PREPROD_DEMO=true` enables `POST /api/auth/demo-token`.

## Decision

Demo sessions may write their own posts, comments, saved posts, direct messages,
and care reactions, and may change only their own feature vote, through
`POST /batch`. This replaces the blanket refusal added for refuge#1239.

## Scope

- Every demo visitor shares the synthetic subject `demo-preprod-member`, and
  the Belong client pins that id, so per-visitor ids are not possible without
  a client change. Demo writes are scoped to rows owned by that subject.
- A demo batch may touch only `belong_posts`, `belong_comments`,
  `belong_saved_posts`, `direct_messages`, `feature_votes`, and
  `belong_care_reactions`. Any other table, including the sanctuary tables,
  is refused with 403 `demo session cannot write this table`.
- `direct_messages` is owned by `sender_id`. A demo session can insert, edit,
  and delete only messages it sent. It cannot change or delete a message sent
  by a real member, and it cannot insert a message that names another sender.
- `feature_votes` is a shared tally with no owner column. A demo PUT or PATCH
  does not replace the row. The server keeps every stored voter except
  `demo-preprod-member`, and adds that id only when the incoming `voter_ids`
  includes it. `votes` is recomputed from the merged list. A demo DELETE of a
  tally is refused with 403.
- `belong_care_reactions` stores one row per member reaction, owned by
  `user_id`. A demo session can insert and delete only its own rows. The
  pre-prod app role cannot create tables, so deploy creates this table and
  grants it before the new server starts. The Belong client does not upload
  reactions yet, so this only allows the write if a client sends it.
- The normal owner guards still apply. A PUT, PATCH, or DELETE only affects a
  row whose owner column equals the caller, and an insert must name the caller
  as owner. A demo session therefore cannot change a real member's rows, and a
  real member cannot change demo rows.
- The seeded sample saved posts (`belong-sample-saved-demo-preprod-member-*`)
  are shared by every demo visitor and stay read-only for demo sessions.
- When `ALLOW_PREPROD_DEMO` is not `true`, demo sessions stay read-only with
  403 `demo session is read-only`, and the demo-token route answers 404.
- Unauthenticated or invalid tokens still get 401 before the body is read.

## Reset

Demo-authored rows, including direct messages the demo member sent and care reactions,
expire after 24 hours.
Before each demo upload the server
deletes rows in the Belong tables, including `belong_care_reactions`,
whose owner is `demo-preprod-member`
and whose `created_at` or `saved_at` is an ISO UTC timestamp older than 24
hours. Seeded sample rows are never removed. No scheduled job or extra VPS
change is needed. To clear demo content immediately, run as the database owner
on the pre-prod database only:

```sql
DELETE FROM belong_posts WHERE author_id = 'demo-preprod-member';
DELETE FROM belong_comments WHERE author_id = 'demo-preprod-member';
DELETE FROM belong_saved_posts
 WHERE user_id = 'demo-preprod-member'
   AND id NOT LIKE 'belong-sample-saved-demo-preprod-member-%';
DELETE FROM belong_care_reactions WHERE user_id = 'demo-preprod-member';
```

## Known limit

Because all demo visitors share one subject, one demo visitor can edit or
delete another demo visitor's recent demo rows until they expire. Real member
rows are not affected.
