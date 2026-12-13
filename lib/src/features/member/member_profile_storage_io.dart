import 'dart:io';

/// Override path for widget, BDD, and unit tests on IO targets.
String? testMemberProfileStoragePath;

String? _deviceStoragePath;

/// Points device persistence at the platform application-support directory.
void setMemberProfileDeviceStoragePath(String path) =>
    _deviceStoragePath = path;

String _resolvePath() {
  final test = testMemberProfileStoragePath;
  if (test != null) return test;
  final device = _deviceStoragePath;
  if (device != null) return device;
  return '${Directory.systemTemp.path}/refuge_powersync_demo/member_profiles.json';
}

/// Reads the persisted JSON blob from disk.
String? readMemberProfilesJson() {
  try {
    final file = File(_resolvePath());
    if (!file.existsSync()) return null;
    return file.readAsStringSync();
  } on FileSystemException {
    return null;
  }
}

/// Writes the JSON blob to disk.
void writeMemberProfilesJson(String json) {
  try {
    final file = File(_resolvePath());
    file.parent.createSync(recursive: true);
    file.writeAsStringSync(json);
  } on FileSystemException {
    // Ignore read-only media or permission failures.
  }
}

/// Clears persisted rows (scenario reset).
void clearMemberProfilesJsonStorage() {
  try {
    final file = File(_resolvePath());
    if (file.existsSync()) file.deleteSync();
  } on FileSystemException {
    // Ignore missing or locked files.
  }
}
