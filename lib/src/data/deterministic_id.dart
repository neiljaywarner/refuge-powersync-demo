import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

/// Client id in UUIDv4 form.
///
/// The same author, parent, normalized body, and UTC minute always hash to
/// the same id, so a double tap in that minute is one row.
String deterministicId({
  required String authorId,
  required String parentOrSpaceId,
  required String body,
  required DateTime at,
}) {
  final normalized = body.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
  final utc = at.toUtc();
  final minute = DateTime.utc(
    utc.year,
    utc.month,
    utc.day,
    utc.hour,
    utc.minute,
  );
  final payload = utf8.encode(
    '$authorId\u001f$parentOrSpaceId\u001f$normalized\u001f'
    '${minute.millisecondsSinceEpoch}',
  );
  final digest = sha256.convert(payload).bytes;
  final bytes = Uint8List.fromList(digest.sublist(0, 16));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  final hex = bytes
      .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
      .join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
      '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
}
