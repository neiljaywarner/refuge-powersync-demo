import 'dart:io';

/// Override path for widget, BDD, and unit tests on IO targets.
String? testMemberProfileStoragePath;

String? _deviceStoragePath;

/// Points device persistence at the platform application-support directory.
void setMemberProfileDeviceStoragePath(String path) =>
    _deviceStoragePath = path;

String _resolveLegacyPath() {
  final test = testMemberProfileStoragePath;
  if (test != null) return test;
  final device = _deviceStoragePath;
  if (device != null) return device;
  return '${Directory.systemTemp.path}/refuge_powersync_demo/member_profiles.json';
}

String _resolvePath() {
  final legacy = _resolveLegacyPath();
  if (legacy.endsWith('.json')) {
    return '${legacy.substring(0, legacy.length - 5)}_v2.json';
  }
  return legacy;
}

/// Reads the persisted JSON blob from disk (falling back read-only to v1).
String? readMemberProfilesJson() {
  try {
    final v2 = File(_resolvePath());
    if (v2.existsSync()) return v2.readAsStringSync();
    final legacy = File(_resolveLegacyPath());
    if (legacy.existsSync()) return legacy.readAsStringSync();
    return null;
  } on FileSystemException {
    return null;
  }
}

/// Writes the JSON blob to the isolated v2 file on disk.
void writeMemberProfilesJson(String json) {
  try {
    final file = File(_resolvePath());
    file.parent.createSync(recursive: true);
    file.writeAsStringSync(json);
  } on FileSystemException {
    rethrow;
  }
}

/// Clears persisted v2 and legacy v1 rows (scenario reset).
void clearMemberProfilesJsonStorage() {
  for (final path in {_resolvePath(), _resolveLegacyPath()}) {
    try {
      final file = File(path);
      if (file.existsSync()) file.deleteSync();
    } on FileSystemException {
      // Ignore missing or locked files.
    }
  }
}
