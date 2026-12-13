# refuge_ps_server

Start the server from the `serverpod/` directory with a PowerSync HMAC key and
the publication database password. An empty or invalid `PS_JWK_K` stops
startup before the route is registered. The key must be base64url and decode
to at least 32 bytes.

    cd refuge_ps_server
    export PS_JWK_K="$(python3 -c 'import secrets,base64; print(base64.urlsafe_b64encode(secrets.token_bytes(32)).decode().rstrip("="))')"
    export DATABASE_HOST='127.0.0.1'
    export DATABASE_PASSWORD='your-password'
    serverpod start

`DATABASE_PASSWORD` is required. For a local demo database only, set
`CRUD_ALLOW_DEMO_PASSWORD=true` to use the password `demo-only`. Do not set
that flag anywhere else.

When `DATABASE_SSLMODE` is unset, localhost uses `disable` and every other
host uses `verifyFull`. Set `DATABASE_SSLMODE=require` only for a deployment
that must encrypt without checking the server certificate, or `disable` to
turn TLS off.

Press `Q` to stop the server and quit.
