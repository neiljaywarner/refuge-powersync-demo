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
    export DATABASE_PASSWORD='your-password'
    serverpod start

`DATABASE_PASSWORD` is required. For a local demo database only, set
`CRUD_ALLOW_DEMO_PASSWORD=true` and `DATABASE_PASSWORD=demo-only`. Do not set
that flag anywhere else. The sample env leaves both empty.

`POST /batch` does not create tables. Run `sql/sanctuary_crud.sql` as the
table owner on a database that already has `refuge_app`, or start from
`infra/postgres/01-init.sql`. The server only checks that the sanctuary
tables and `crud_upload_receipts` are readable. `refuge_app` may `SELECT`
and `INSERT` receipts. `UPDATE`, `DELETE`, and `TRUNCATE` stay revoked.
`sql/sanctuary_crud.sql` also grants `powersync_role` `SELECT` on the
sanctuary tables and adds any of those tables that are missing from the
`powersync` publication. Receipts are not published.

When `DATABASE_SSLMODE` is unset, localhost uses `disable` and every other
host uses `verifyFull`. Set `DATABASE_SSLMODE=require` only for a deployment
that must encrypt without checking the server certificate, or `disable` to
turn TLS off.

Press `Q` to stop the server and quit.
