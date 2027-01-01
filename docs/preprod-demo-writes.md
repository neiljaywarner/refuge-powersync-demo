# Pre-prod demo writes (refuge#1329)

Pre-prod only. This applies to the belong-dev Serverpod stack, where
`ALLOW_PREPROD_DEMO=true` enables `POST /api/auth/demo-token`.

## Decision

Demo sessions may write their own posts, comments, saved posts, and direct messages through
`POST /batch`. This replaces the blanket refusal added for refuge#1239.

## Scope

- Every demo visitor shares the synthetic subject `demo-preprod-member`, and
  the Belong client pins that id, so per-visitor ids are not possible without
  a client change. Demo writes are scoped to rows owned by that subject.
- A demo batch may touch only `belong_posts`, `belong_comments`,
  `belong_saved_posts`, and `direct_messages`. Any other table, including
  `feature_votes` and the sanctuary tables, is refused with 403
  `demo session cannot write this table`.
- `direct_messages` is owned by `sender_id`. A demo session can insert, edit,
  and delete only messages it sent. It cannot change or delete a message sent
  by a real member, and it cannot insert a message that names another sender.
- `feature_votes` stays refused for demo sessions. Each row is a shared tally
  (`votes` plus `voter_ids`) with no owner column, so a demo write would
  replace other members' votes. Scoping a vote to the demo member needs a
  server-side aggregate (neiljaywarner/refuge#1206), which is outside this
  change.
- Care reactions have no Postgres table. They are still Firestore, or
  local-only in the client, so there is no server row for a demo session to
  own. Adding that table is neiljaywarner/refuge#1258.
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

Demo-authored rows, including direct messages the demo member sent, expire after 24 hours.
Before each demo upload the server
deletes rows in the three Belong tables whose owner is `demo-preprod-member`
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
```

## Known limit

Because all demo visitors share one subject, one demo visitor can edit or
delete another demo visitor's recent demo rows until they expire. Real member
rows are not affected.
