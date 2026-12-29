# refuge_ps_server

Start the server from the `serverpod/` directory. `serverpod start` reads
the process environment. It does not load `.env`, and
`serverpod/refuge_ps_server/docker-compose.yaml` only starts Postgres.
Export `PS_JWK_K` first, the same variable `infra/compose.yaml` and the
preprod compose file require. An empty or invalid key stops startup before
any route is registered. The key must be unpadded base64url (`A-Z`, `a-z`,
`0-9`, `-`, `_`) and decode to at least 32 bytes. `+`, `/`, and `=` are
rejected. Tokens whose `aud` is the string `powersync` or a list containing
that string are accepted. Any other audience is 401.

A fresh setup with no key yet can create one. Install that same value on
PowerSync, the token issuer, and this server:

    python3 -c 'import secrets,base64; print(base64.urlsafe_b64encode(secrets.token_bytes(32)).decode().rstrip("="))'

    cd refuge_ps_server
    export PS_JWK_K='the-shared-key'
    export DATABASE_HOST='127.0.0.1'
    export DATABASE_PORT='5432'
    export DATABASE_PASSWORD='your-password'
    serverpod start

`DATABASE_PORT` defaults to 5432 when it is unset or empty. When Postgres is
published on another host port (`POSTGRES_PORT`, such as 55432), set
`DATABASE_PORT` to that host port. Do not set it to a blank value.

`DATABASE_PASSWORD` is required. For a local database only (`localhost`,
`127.0.0.1`, or `::1`), an empty password becomes `demo-only` when
`CRUD_ALLOW_DEMO_PASSWORD` is exactly `true`. A remote host ignores that
flag. The sample env leaves both empty. Replace those two assignments for a
local demo. A later empty line overrides an earlier one.

`POST /batch` writes `refuge_powersync` through `DATABASE_HOST`. It does not
write the Serverpod scaffold database `refuge_ps`. A 200 means the
publication database committed. `DATABASE_NAME` is ignored.

`POST /batch` does not create tables. Apply the additive script to that
database, as a superuser or another role that owns the tables and the
publication, in one transaction that stops on the first error:

    psql -v ON_ERROR_STOP=1 --single-transaction \
      -h "${DATABASE_HOST:-127.0.0.1}" -p "${DATABASE_PORT:-5432}" \
      -d refuge_powersync -U postgres \
      -f sql/sanctuary_crud.sql

`ALTER PUBLICATION ... ADD TABLE` requires ownership of both the publication
and the table. `refuge_app` cannot run the script. If `refuge_app` or
`powersync_role` owns schema `public` or `crud_upload_receipts`, create
`refuge_admin` first (`CREATE ROLE refuge_admin NOLOGIN;`) and run the
script again. That role owns the schema and the receipts table. The
replication role does not. A fresh database can start from
`infra/postgres/01-init.sql`, which creates `refuge_admin` and assigns that
ownership. The server only checks that the sanctuary tables and
`crud_upload_receipts` are readable. `refuge_app` may `SELECT` and `INSERT`
receipts. `UPDATE`, `DELETE`, and `TRUNCATE` stay revoked.
`sql/sanctuary_crud.sql` also grants `powersync_role` `SELECT` on the
sanctuary tables and adds any missing `public` sanctuary table to the
`powersync` publication. Membership is that relation, not a same-named
table in another schema. The script refuses a `FOR ALL TABLES` publication, a publication that
includes `FOR TABLES IN SCHEMA public`, and an existing receipt member, by
relation, before it creates receipts. Any of those would publish them.
Receipts are not published.

When `DATABASE_SSLMODE` is unset, localhost uses `disable` and every other
host uses `verifyFull`. Set `DATABASE_SSLMODE=require` only for a deployment
that must encrypt without checking the server certificate, or `disable` to
turn TLS off.

Press `Q` to stop the server and quit.


## Direct-message push (neiljaywarner/refuge#1240)

The preprod gateway already routes /api/* to this Serverpod service.
POST `/api/push/register` accepts {enabled, schedule, fcmToken} and
POST `/api/push/direct-message` accepts only {messageId}. Both require a
Firebase ID token in Authorization: Bearer ... . The server reads the message
from Firestore using that token and requires the caller to be its sender.

push_devices and push_deliveries are created idempotently on the first
authenticated push request in Serverpod's internal database (serverpod_db).
This database is separate from the PowerSync publication database. Do not add
these tables to PowerSync or the /batch allowlist.

Set FCM_SERVICE_ACCOUNT_FILE to the path of a read-only mounted service-account
file. Only the preprod server receives this credential. Without a readable,
valid file, delivery returns sent: 0. Startup checks the configured file and
OAuth authentication and logs only whether each step succeeded.

Back up serverpod/compose.yaml, the internal database, and the previous server
image before deploying. Rebuild and recreate only the serverpod service after
merging; do not change the existing .env. Roll back by restoring the backed-up
Compose file and previous image. The additive tables can remain for a later retry.
