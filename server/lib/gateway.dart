import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

/// Thrown when a JWT cannot be trusted.
class JwtException implements Exception {
  /// Creates a JWT error.
  const JwtException(this.message);

  /// Short reason, safe to log.
  final String message;

  @override
  String toString() => 'JwtException: $message';
}

/// Thrown when the caller does not own the row.
class OwnershipException implements Exception {
  /// Creates an ownership error.
  const OwnershipException(this.message);

  /// Short reason, safe to return to the client.
  final String message;

  @override
  String toString() => 'OwnershipException: $message';
}

/// A verified demo token.
class JwtClaims {
  /// Creates claims.
  const JwtClaims({required this.subject, required this.audience});

  /// User id (`sub`).
  final String subject;

  /// Expected PowerSync audience.
  final String audience;
}

/// One idempotent write.
class CrudResult {
  /// Creates a write result.
  const CrudResult(this.applied);

  /// Rows written. A repeated id still reports one applied row.
  final int applied;
}

/// SQL plus named parameters for an upsert.
class CrudPlan {
  /// Creates a plan.
  const CrudPlan(this.sql, this.parameters);

  /// Statement using `@name` parameters.
  final String sql;

  /// Parameter values.
  final Map<String, Object?> parameters;
}

/// Demo account.
class AppUser {
  /// Creates a user.
  const AppUser({
    required this.id,
    required this.handle,
    required this.displayName,
  });

  /// Stable id used as the JWT subject.
  final String id;

  /// Login handle.
  final String handle;

  /// Name shown in the community.
  final String displayName;
}

const _ownedBy = {
  'sanctuary_reflections': 'author_id',
  'sanctuary_comments': 'author_id',
  'direct_messages': 'sender_id',
};

const _columns = {
  'sanctuary_spaces': ['id', 'slug', 'title', 'description', 'sort_order'],
  'sanctuary_reflections': [
    'id',
    'space_id',
    'author_id',
    'author_name',
    'body',
  ],
  'sanctuary_comments': [
    'id',
    'reflection_id',
    'parent_comment_id',
    'author_id',
    'author_name',
    'body',
  ],
  'direct_messages': ['id', 'sender_id', 'recipient_id', 'sender_name', 'body'],
};

const _requiredColumns = {
  'sanctuary_spaces': ['slug', 'title', 'description', 'sort_order'],
  'sanctuary_reflections': ['space_id', 'author_id', 'author_name', 'body'],
  'sanctuary_comments': ['reflection_id', 'author_id', 'author_name', 'body'],
  'direct_messages': ['sender_id', 'recipient_id', 'sender_name', 'body'],
};

/// Returns true when [values] includes every non-null column needed for insert.
bool isFullRow(String table, Map<String, Object?> values) {
  final required = _requiredColumns[table];
  if (required == null) {
    throw ArgumentError('unknown table');
  }
  return required.every((column) => values[column] != null);
}

/// Encodes [password] as `pbkdf2-sha256$iterations$salt$hash`.
String encodePassword(
  String password, {
  List<int>? salt,
  int iterations = 10000,
}) {
  final usedSalt = salt ?? _randomBytes(16);
  final digest = _pbkdf2(
    password: utf8.encode(password),
    salt: usedSalt,
    iterations: iterations,
    length: 32,
  );
  return 'pbkdf2-sha256\$$iterations\$${_b64(usedSalt)}\$${_hex(digest)}';
}

/// Returns true when [password] matches an [encodePassword] string.
bool verifyPassword(String password, String encoded) {
  final parts = encoded.split('\$');
  if (parts.length != 4 || parts[0] != 'pbkdf2-sha256') return false;
  final iterations = int.tryParse(parts[1]);
  if (iterations == null || iterations < 1) return false;
  final salt = _b64Decode(parts[2]);
  final expected = _hexDecode(parts[3]);
  final actual = _pbkdf2(
    password: utf8.encode(password),
    salt: salt,
    iterations: iterations,
    length: expected.length,
  );
  return _fixedEquals(actual, expected);
}

/// Signs an HS256 JWT for PowerSync (`aud` is `powersync`).
String signJwt({
  required String subject,
  required String keyB64Url,
  DateTime? now,
  Duration ttl = const Duration(hours: 1),
}) {
  final issued = now ?? DateTime.now().toUtc();
  final header = _b64Json({'alg': 'HS256', 'typ': 'JWT', 'kid': 'demo'});
  final payload = _b64Json({
    'sub': subject,
    'aud': 'powersync',
    'iat': issued.millisecondsSinceEpoch ~/ 1000,
    'exp': issued.add(ttl).millisecondsSinceEpoch ~/ 1000,
  });
  final signingInput = '$header.$payload';
  final mac = Hmac(
    sha256,
    _b64Decode(keyB64Url),
  ).convert(utf8.encode(signingInput));
  return '$signingInput.${_b64(mac.bytes)}';
}

/// Verifies [token] with the same key material PowerSync uses.
JwtClaims verifyJwt({
  required String token,
  required String keyB64Url,
  DateTime? now,
}) {
  final parts = token.split('.');
  if (parts.length != 3) {
    throw const JwtException('malformed');
  }
  final mac = Hmac(
    sha256,
    _b64Decode(keyB64Url),
  ).convert(utf8.encode('${parts[0]}.${parts[1]}'));
  final signature = _decodeTokenPart(parts[2]);
  if (!_fixedEquals(mac.bytes, signature)) {
    throw const JwtException('badSignature');
  }
  final Object? payload;
  try {
    payload = jsonDecode(utf8.decode(_decodeTokenPart(parts[1])));
  } on FormatException {
    throw const JwtException('malformed');
  }
  if (payload is! Map) throw const JwtException('malformed');
  final iat = payload['iat'];
  if (iat is! int) throw const JwtException('missingIat');
  final exp = payload['exp'];
  final current =
      (now ?? DateTime.now().toUtc()).millisecondsSinceEpoch ~/ 1000;
  if (exp is! int || exp < current) throw const JwtException('expired');
  if (payload['aud'] != 'powersync') throw const JwtException('badAudience');
  final sub = payload['sub'];
  if (sub is! String || sub.isEmpty) throw const JwtException('missingSubject');
  return JwtClaims(subject: sub, audience: 'powersync');
}

/// Builds an idempotent upsert. The table name must be on the allowlist.
CrudPlan planUpsert({
  required String table,
  required String id,
  required String subject,
  required Map<String, Object?> values,
}) {
  final columns = _columns[table];
  if (columns == null) {
    throw ArgumentError('unknown table');
  }
  final ownerColumn = _ownedBy[table];
  if (ownerColumn != null && values[ownerColumn] != subject) {
    throw OwnershipException('$ownerColumn must match the caller');
  }
  final parameters = <String, Object?>{'id': id, 'subject': subject};
  final names = <String>[];
  final holders = <String>[];
  final updates = <String>[];
  for (final column in columns) {
    if (column == 'id') continue;
    names.add(column);
    holders.add('@$column');
    parameters[column] = values[column];
    updates.add('$column = EXCLUDED.$column');
  }
  final ownerGuard = ownerColumn == null
      ? ''
      : ' WHERE $table.$ownerColumn = @subject';
  final sql =
      '''
INSERT INTO $table (id, ${names.join(', ')})
VALUES (@id, ${holders.join(', ')})
ON CONFLICT (id) DO UPDATE SET ${updates.join(', ')}$ownerGuard
''';
  return CrudPlan(sql, parameters);
}

/// Builds a partial update preserving omitted NOT NULL columns.
CrudPlan planPatch({
  required String table,
  required String id,
  required String subject,
  required Map<String, Object?> values,
}) {
  final columns = _columns[table];
  if (columns == null) {
    throw ArgumentError('unknown table');
  }
  final ownerColumn = _ownedBy[table];
  if (ownerColumn != null &&
      values.containsKey(ownerColumn) &&
      values[ownerColumn] != subject) {
    throw OwnershipException('$ownerColumn must match the caller');
  }
  final parameters = <String, Object?>{'id': id};
  if (ownerColumn != null) {
    parameters['subject'] = subject;
  }
  final sets = <String>[];
  for (final column in columns) {
    if (column == 'id' || column == ownerColumn) continue;
    if (!values.containsKey(column)) continue;
    parameters[column] = values[column];
    sets.add('$column = @$column');
  }
  if (sets.isEmpty) {
    throw ArgumentError('no fields to update');
  }
  final ownerGuard = ownerColumn == null
      ? ''
      : ' AND $table.$ownerColumn = @subject';
  final sql = 'UPDATE $table SET ${sets.join(', ')} WHERE id = @id$ownerGuard';
  return CrudPlan(sql, parameters);
}

/// In-memory stand-in for the gateway rules.
class MemoryGatewayStore {
  final Map<String, _SeedUser> _users = {};
  final Map<String, Map<String, Map<String, Object?>>> _tables = {};

  /// Seeds maya, alex, and jordan with [password].
  void seedDemoUsers({required String password}) {
    const people = [('maya', 'Maya'), ('alex', 'Alex'), ('jordan', 'Jordan')];
    for (final person in people) {
      _users[person.$1] = _SeedUser(
        AppUser(id: person.$1, handle: person.$1, displayName: person.$2),
        encodePassword(
          password,
          salt: utf8.encode('demo-${person.$1}'),
          iterations: 1000,
        ),
      );
    }
  }

  /// Returns the user when the password matches.
  Future<AppUser?> login({
    required String handle,
    required String password,
  }) async {
    final user = _users[handle];
    if (user == null || !verifyPassword(password, user.hash)) return null;
    return user.profile;
  }

  /// Inserts or replaces one row.
  Future<CrudResult> upsert({
    required String table,
    required String id,
    required String subject,
    required Map<String, Object?> values,
  }) async {
    final existing = _tables[table]?[id];
    final ownerColumn = _ownedBy[table];
    if (ownerColumn != null &&
        existing != null &&
        existing[ownerColumn] != subject) {
      throw OwnershipException('row is owned by someone else');
    }
    planUpsert(table: table, id: id, subject: subject, values: values);
    final row = {...values, 'id': id};
    _tables.putIfAbsent(table, () => {})[id] = row;
    return const CrudResult(1);
  }

  /// Number of stored rows in [table].
  int rowCount(String table) => _tables[table]?.length ?? 0;

  /// Stored rows in [table].
  List<Map<String, Object?>> rows(String table) =>
      _tables[table]?.values.toList() ?? [];

  /// Rows the sync rule would give [subject].
  List<Map<String, Object?>> visibleRows({
    required String table,
    required String subject,
  }) {
    final all = rows(table);
    if (table != 'direct_messages') return all;
    return all
        .where(
          (row) =>
              row['sender_id'] == subject || row['recipient_id'] == subject,
        )
        .toList();
  }
}

class _SeedUser {
  const _SeedUser(this.profile, this.hash);
  final AppUser profile;
  final String hash;
}

List<int> _pbkdf2({
  required List<int> password,
  required List<int> salt,
  required int iterations,
  required int length,
}) {
  final hmac = Hmac(sha256, password);
  final blockCount = (length / 32).ceil();
  final out = BytesBuilder(copy: false);
  for (var block = 1; block <= blockCount; block++) {
    final saltBlock = Uint8List(salt.length + 4)
      ..setAll(0, salt)
      ..[salt.length] = (block >> 24) & 0xff
      ..[salt.length + 1] = (block >> 16) & 0xff
      ..[salt.length + 2] = (block >> 8) & 0xff
      ..[salt.length + 3] = block & 0xff;
    var u = Uint8List.fromList(hmac.convert(saltBlock).bytes);
    final t = Uint8List.fromList(u);
    for (var i = 1; i < iterations; i++) {
      u = Uint8List.fromList(hmac.convert(u).bytes);
      for (var j = 0; j < t.length; j++) {
        t[j] ^= u[j];
      }
    }
    out.add(t);
  }
  return out.takeBytes().sublist(0, length);
}

List<int> _randomBytes(int length) {
  final random = Random.secure();
  return List<int>.generate(length, (_) => random.nextInt(256));
}

String _b64(List<int> bytes) => base64Url.encode(bytes).replaceAll('=', '');

List<int> _decodeTokenPart(String value) {
  try {
    return _b64Decode(value);
  } on FormatException {
    throw const JwtException('malformed');
  }
}

List<int> _b64Decode(String value) {
  final normalized = value.padRight(
    value.length + ((4 - value.length % 4) % 4),
    '=',
  );
  return base64Url.decode(normalized);
}

String _b64Json(Map<String, Object?> value) =>
    _b64(utf8.encode(jsonEncode(value)));

String _hex(List<int> bytes) =>
    bytes.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();

List<int> _hexDecode(String value) {
  final out = <int>[];
  for (var i = 0; i < value.length; i += 2) {
    out.add(int.parse(value.substring(i, i + 2), radix: 16));
  }
  return out;
}

bool _fixedEquals(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  var diff = 0;
  for (var i = 0; i < a.length; i++) {
    diff |= a[i] ^ b[i];
  }
  return diff == 0;
}
