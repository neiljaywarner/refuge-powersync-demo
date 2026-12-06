# Serverpod backend, in brief

Serverpod will replace the plain Dart gateway, because keeping two servers would add clutter this demo does not need. We still move one job at a time, each with its own tests, so the app keeps working during the change. Sign-in still comes from Firebase: the server checks a Firebase token, then gives the app a PowerSync token for that same person. The new server is for preprod only until you explicitly approve any production change. The same behavior tests run against both servers until they match, and only then does a last change remove the old gateway and its checks. Production Cloud Functions are a separate track: simple web endpoints move first, one at a time, with a switch back to today's function, and functions that start from a database or account event stay in Firebase until a safe handoff exists. Nothing here is deployed, and the live site config stays as it is.

The decision record is [ADR 0006](adr/0006-parallel-serverpod-backend.md).
