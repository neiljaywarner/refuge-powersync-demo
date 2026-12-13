# refuge_ps_server

Start the server from the `serverpod/` directory. Reuse the `PS_JWK_K`
already configured for PowerSync and the token issuer, and pass that same
value here. An empty or invalid key stops startup before the route is
registered. The key must be unpadded base64url (`A-Z`, `a-z`, `0-9`, `-`,
`_`) and decode to at least 32 bytes. `+`, `/`, and `=` are rejected.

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

`POST /batch` does not create tables. Apply the additive script in one
transaction and stop on the first error:

    psql -v ON_ERROR_STOP=1 --single-transaction -f sql/sanctuary_crud.sql

Run it as a role that owns the tables and, when the `powersync` publication
exists, owns that publication too. `ALTER PUBLICATION ... ADD TABLE` requires
both. `refuge_app` cannot run the script. A fresh database can start from
`infra/postgres/01-init.sql`. That initializer gives `powersync_role`
ownership of `crud_upload_receipts` and of schema `public`, because
`refuge_app` owns the database and could otherwise drop the schema. The
additive script gives `powersync_role` ownership of the receipts table when
that role exists, and leaves schema `public` with its current owner. The
server only checks that the sanctuary tables and `crud_upload_receipts` are
readable. `refuge_app` may `SELECT`
and `INSERT` receipts. `UPDATE`, `DELETE`, and `TRUNCATE` stay revoked.
`sql/sanctuary_crud.sql` also grants `powersync_role` `SELECT` on the
sanctuary tables and adds any missing `public` sanctuary table to the
`powersync` publication. Membership is that relation, not a same-named
table in another schema. The script refuses a `FOR ALL TABLES` publication, and a publication that
includes `FOR TABLES IN SCHEMA public`, before it creates receipts. Either
one would publish them.
Receipts are not published.

When `DATABASE_SSLMODE` is unset, localhost uses `disable` and every other
host uses `verifyFull`. Set `DATABASE_SSLMODE=require` only for a deployment
that must encrypt without checking the server certificate, or `disable` to
turn TLS off.

Press `Q` to stop the server and quit.
