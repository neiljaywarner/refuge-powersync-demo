# ADR 0003: Consume refuge_core and refuge_ui from Forgejo hosted pub

## Status

Accepted

## Decision

`pubspec.yaml` depends on `refuge_core` and `refuge_ui` at `^0.1.0` from:

`https://pub.refugesite.com/api/packages/refuge/pub`

That URL shape matches `tool/forgejo_pub_cli.dart` on refuge-demo: the hosted
base ends in `/api/packages/refuge/pub`, and package metadata is
`{base}/api/packages/{name}`.

When `FORGEJO_PUB_TOKEN` is missing, CI does not fail closed on the secret.
`tool/ci_guard.dart forgejo-fallback` starts Forgejo 15, publishes the
packages from refuge-demo commit `730231c`, checks anonymous 401/403 and
authenticated 200, then runs `flutter pub get` against that ephemeral host.
Exit code 2 means Docker or the image was missing. That is not a pass.

A gitignored path override is allowed on a developer machine so the analyzer
can run before the registry is public. It is not the committed source.

## Consequences

CI needs Docker to prove hosted resolution until a real token and published
packages exist. The token is an environment variable and is masked in Actions
logs.
