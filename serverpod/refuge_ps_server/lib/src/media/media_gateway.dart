import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:refuge_ps_server/src/crud/powersync_bearer.dart';

/// Largest avatar upload, matching `GatewayStorageRepository.maxAvatarBytes`.
const mediaMaxAvatarBytes = 5 * 1024 * 1024;

/// Largest non-avatar upload, matching `GatewayStorageRepository.maxMediaBytes`.
const mediaMaxBytes = 10 * 1024 * 1024;

/// Largest accepted JSON body: a 10 MiB file grows by 4/3 in base64, plus fields.
const mediaMaxBodyBytes = 15 * 1024 * 1024;

/// URL path prefix that serves stored files.
const mediaFilePrefix = '/api/media/file/';

const _imageMimeByExt = {
  '.png': 'image/png',
  '.jpg': 'image/jpeg',
  '.jpeg': 'image/jpeg',
  '.webp': 'image/webp',
  '.gif': 'image/gif',
};

const _logMimeByExt = {
  '.log': 'text/plain',
  '.txt': 'text/plain',
  '.json': 'application/json',
};

/// Required path prefix and limits for each upload category.
const _categories = {
  'avatar': (prefix: 'avatars/', mime: _imageMimeByExt, maxBytes: mediaMaxAvatarBytes),
  'post_media': (prefix: 'spaces/', mime: _imageMimeByExt, maxBytes: mediaMaxBytes),
  'feedback_attachment': (
    prefix: 'feedback/attachments/',
    mime: _imageMimeByExt,
    maxBytes: mediaMaxBytes,
  ),
  'diagnostic_log': (prefix: 'diagnostics/logs/', mime: _logMimeByExt, maxBytes: mediaMaxBytes),
};

final _segment = RegExp(r'^[A-Za-z0-9_-][A-Za-z0-9._-]*$');

/// JSON result of an upload or delete.
final class MediaJsonResult {
  const MediaJsonResult(this.status, this.body);

  final int status;
  final Map<String, Object?> body;
}

/// Result of reading a stored file.
final class MediaFileResult {
  const MediaFileResult(this.status, {this.bytes, this.contentType});

  final int status;
  final Uint8List? bytes;
  final String? contentType;
}

/// Stores uploaded media on the local filesystem under [root].
///
/// Files live at `<root>/<owner>/<path>`, where `<owner>` is the verified token
/// subject, so one member can never overwrite or delete another member's file.
/// Metadata (content type) is kept beside each file as `<file>.meta.json`.
class MediaStore {
  MediaStore({required this.root, required this.publicBaseUrl});

  /// Directory that holds every stored file.
  final Directory root;

  /// Public origin prepended to returned URLs, without a trailing slash.
  final String publicBaseUrl;

  /// Handles `POST /api/media/upload`.
  Future<MediaJsonResult> upload({
    required String? authorization,
    required String rawBody,
    required String jwtKeyB64Url,
    required PowerSyncBearerVerifier verifier,
    DateTime? now,
  }) async {
    final subject = _subject(authorization, jwtKeyB64Url, verifier, now);
    if (subject == null) return _error(401, 'Sign in is required to upload media.');

    final Object? decoded;
    try {
      decoded = jsonDecode(rawBody);
    } on FormatException {
      return _error(400, 'Upload body must be JSON.');
    }
    if (decoded is! Map<String, Object?>) return _error(400, 'Upload body must be a JSON object.');

    final category = decoded['category'];
    final path = decoded['path'];
    final filename = decoded['filename'];
    final contentType = decoded['contentType'];
    final contentBase64 = decoded['contentBase64'];
    if (category is! String ||
        path is! String ||
        filename is! String ||
        contentType is! String ||
        contentBase64 is! String) {
      return _error(400, 'Upload needs category, path, filename, contentType, and contentBase64.');
    }

    final spec = _categories[category];
    if (spec == null) return _error(400, 'Unknown media category.');
    if (!_safeFilename(filename) || _isMetadataName(filename)) {
      return _error(400, 'Invalid media filename.');
    }
    if (!_safePath(path) ||
        !path.startsWith(spec.prefix) ||
        !path.endsWith('/$filename') ||
        _isMetadataName(path)) {
      return _error(400, 'Invalid media path.');
    }
    if (category == 'avatar' && !path.startsWith('avatars/$subject/')) {
      return _error(403, 'Avatars can only be uploaded for the signed-in member.');
    }
    if (spec.mime[_extension(filename)] != contentType) {
      return _error(415, 'Unsupported file type.');
    }

    final Uint8List bytes;
    try {
      bytes = base64Decode(contentBase64);
    } on FormatException {
      return _error(400, 'contentBase64 is not valid base64.');
    }
    if (bytes.isEmpty) return _error(400, 'Cannot upload an empty file.');
    if (bytes.length > spec.maxBytes) {
      return _error(413, 'File exceeds the ${spec.maxBytes ~/ (1024 * 1024)} MiB upload limit.');
    }

    final file = _fileFor(subject, path);
    await file.parent.create(recursive: true);
    await _writeAtomically(file, bytes);
    await _writeAtomically(
      File('${file.path}.meta.json'),
      utf8.encode(jsonEncode({'contentType': contentType})),
    );
    return MediaJsonResult(200, {'url': '$publicBaseUrl$mediaFilePrefix$subject/$path'});
  }

  /// Handles `DELETE /api/media?url=...`.
  Future<MediaJsonResult> delete({
    required String? authorization,
    required String? url,
    required String jwtKeyB64Url,
    required PowerSyncBearerVerifier verifier,
    DateTime? now,
  }) async {
    final subject = _subject(authorization, jwtKeyB64Url, verifier, now);
    if (subject == null) return _error(401, 'Sign in is required to delete media.');
    final target = url == null ? null : _locate(url);
    if (target == null) return _error(400, 'Invalid media URL.');
    if (target.owner != subject) {
      return _error(403, 'Only the member who uploaded a file can delete it.');
    }

    final file = _fileFor(target.owner, target.path);
    if (!file.existsSync()) return _error(404, 'Media not found.');
    await file.delete();
    final meta = File('${file.path}.meta.json');
    if (meta.existsSync()) await meta.delete();
    return const MediaJsonResult(200, {'deleted': true});
  }

  /// Handles `GET /api/media/file/<owner>/<path>`.
  Future<MediaFileResult> read(String requestPath) async {
    if (!requestPath.startsWith(mediaFilePrefix)) return const MediaFileResult(404);
    final rest = requestPath.substring(mediaFilePrefix.length);
    final slash = rest.indexOf('/');
    if (slash <= 0) return const MediaFileResult(404);
    final owner = rest.substring(0, slash);
    final path = rest.substring(slash + 1);
    if (!_segment.hasMatch(owner) || !_safePath(path) || _isMetadataName(path)) {
      return const MediaFileResult(404);
    }

    final file = _fileFor(owner, path);
    if (!file.existsSync()) return const MediaFileResult(404);
    // Serve only types the upload allowlist accepts, whatever the metadata says.
    var contentType = 'application/octet-stream';
    final meta = File('${file.path}.meta.json');
    if (meta.existsSync()) {
      try {
        final parsed = jsonDecode(await meta.readAsString());
        if (parsed is Map &&
            parsed['contentType'] is String &&
            _allowedServedTypes.contains(parsed['contentType'])) {
          contentType = parsed['contentType'] as String;
        }
      } on FormatException {
        // Fall back to the opaque type.
      }
    }
    return MediaFileResult(200, bytes: await file.readAsBytes(), contentType: contentType);
  }

  ({String owner, String path})? _locate(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null || !uri.path.startsWith(mediaFilePrefix)) return null;
    final rest = uri.path.substring(mediaFilePrefix.length);
    final slash = rest.indexOf('/');
    if (slash <= 0) return null;
    final owner = rest.substring(0, slash);
    final path = rest.substring(slash + 1);
    if (!_segment.hasMatch(owner) || !_safePath(path)) return null;
    return (owner: owner, path: path);
  }

  File _fileFor(String owner, String path) => File('${root.path}/$owner/$path');
}

String? _subject(
  String? authorization,
  String key,
  PowerSyncBearerVerifier verifier,
  DateTime? now,
) {
  if (authorization == null) return null;
  final parts = authorization.trim().split(RegExp(r'\s+'));
  if (parts.length != 2 || parts.first.toLowerCase() != 'bearer' || parts.last.isEmpty) return null;
  try {
    final subject = verifier.verify(token: parts.last, keyB64Url: key, now: now).subject;
    return _segment.hasMatch(subject) ? subject : null;
  } on JwtException {
    return null;
  }
}

const _allowedServedTypes = {
  'image/png',
  'image/jpeg',
  'image/webp',
  'image/gif',
  'text/plain',
  'application/json',
};

/// Metadata sidecars are `<file>.meta.json`; uploads may never use that suffix.
bool _isMetadataName(String name) => name.toLowerCase().endsWith('.meta.json');

/// Writes [bytes] to a sibling temp file, then renames it over [target].
Future<void> _writeAtomically(File target, List<int> bytes) async {
  final temp = File('${target.path}.${DateTime.now().microsecondsSinceEpoch}.tmp');
  try {
    await temp.writeAsBytes(bytes, flush: true);
    await temp.rename(target.path);
  } finally {
    if (temp.existsSync()) await temp.delete();
  }
}

bool _safeFilename(String name) =>
    name.isNotEmpty && !name.contains('..') && _segment.hasMatch(name);

/// Relative path of safe segments, with no empty, `.`, `..`, or backslash parts.
bool _safePath(String path) {
  if (path.isEmpty || path.length > 512 || path.contains('\\') || path.contains('..')) {
    return false;
  }
  final parts = path.split('/');
  return parts.length >= 2 && parts.every(_segment.hasMatch);
}

String _extension(String filename) {
  final dot = filename.lastIndexOf('.');
  return dot == -1 ? '' : filename.substring(dot).toLowerCase();
}

MediaJsonResult _error(int status, String message) => MediaJsonResult(status, {'error': message});
