import 'package:refuge_ps_server/src/auth/powersync_token.dart';

/// Synthetic subject minted by `POST /api/auth/demo-token`.
///
/// The pre-prod client (neiljaywarner/refuge#1215) pins this same id and
/// rejects a response whose `userId` differs.
const preProdDemoUserId = 'demo-preprod-member';

/// Lifetime of a demo JWT. Short, because the client renews it before `exp`.
const preProdDemoTokenTtl = Duration(minutes: 15);

/// Environment flag that turns the demo route on. Off unless exactly `true`.
const preProdDemoFlag = 'ALLOW_PREPROD_DEMO';

/// True only when [value] is `true`, ignoring surrounding space and case.
bool preProdDemoEnabled(String? value) => value?.trim().toLowerCase() == 'true';

/// Mints a demo session for [preProdDemoUserId].
///
/// The JWT uses the same HS256 key, `kid`, and `aud` as `POST /api/auth/token`,
/// so PowerSync and `/batch` verify it unchanged. No Firebase call is made.
/// An unusable [jwtKeyB64Url] returns 500 `token mint unavailable`.
TokenHttpResult issuePreProdDemoToken({
  required bool enabled,
  required String jwtKeyB64Url,
  DateTime? now,
}) {
  if (!enabled) return const TokenHttpResult(404, {'error': 'not found'});
  if (!powerSyncSigningKeyAccepts(jwtKeyB64Url)) {
    return const TokenHttpResult(500, {'error': 'token mint unavailable'});
  }
  final issued = (now ?? DateTime.now()).toUtc();
  return TokenHttpResult(200, {
    'token': signPowerSyncJwt(
      subject: preProdDemoUserId,
      keyB64Url: jwtKeyB64Url,
      now: issued,
      ttl: preProdDemoTokenTtl,
    ),
    'userId': preProdDemoUserId,
    'expiresAt': issued.add(preProdDemoTokenTtl).toIso8601String(),
  });
}
