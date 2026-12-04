# Glossary

| Term | Meaning |
| :--- | :--- |
| Sanctuary | The demo community UI: spaces, reflections, comments, and direct messages. |
| Option 2 | 100% self-hosted Postgres 16 + PowerSync Open Edition + pure-Dart gateway. Zero Supabase. |
| PowerSync Open Edition | The self-hosted `journeyapps/powersync-service` image. This demo sets `storage.type` to `postgresql`. |
| Edition 3 | Sync config `config.edition: 3`, using `streams` and `queries`. |
| `powersync_storage` | Postgres database that holds PowerSync bucket data. It is not MongoDB. |
| `refuge_powersync` | App database replicated through the `powersync` publication. |
| Pure-Dart gateway | `server/bin/server.dart`. PBKDF2-HMAC-SHA256 login and idempotent CRUD. No Serverpod and no Supabase Auth. |
| `ON CONFLICT` | Postgres upsert used so a retried `PUT` with the same id stays one row. |
| DeterministicId | Client id in UUIDv4 text form. SHA-256 of author, parent, normalized body, and UTC minute bucket. Same inputs coalesce (#977). |
| `ps_crud` | Local PowerSync queue of uploads that have not been acknowledged. |
| Forgejo hosted pub | `https://pub.refugesite.com/api/packages/refuge/pub`, the intended source of `refuge_core` and `refuge_ui`. |
| Ephemeral Forgejo proof | CI path when `FORGEJO_PUB_TOKEN` is absent. Publishes the two packages to a throwaway Forgejo 15. Exit 2 is not a pass. |
| `bemademo.refugesite.com` | Future isolated host for this stack. `[REQUIRES VPS SSH]`. It must not replace `demo.refugesite.com` routes. |
| Maya, Alex, Jordan | Fictional demo personas. Not real accounts. |
