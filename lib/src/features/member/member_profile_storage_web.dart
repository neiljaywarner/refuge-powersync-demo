import 'dart:js_interop';

@JS('window.localStorage')
external _JSStorage? get _localStorage;

extension type _JSStorage(JSObject _) implements JSObject {
  external JSString? getItem(JSString key);
  external void setItem(JSString key, JSString value);
  external void removeItem(JSString key);
}

const _storageKey = 'refuge_powersync_member_profiles_v2';
const _legacyStorageKey = 'refuge_powersync_member_profiles_v1';

/// IO-only hook; unused on web builds.
void setMemberProfileDeviceStoragePath(String path) {}

/// IO-only hook; unused on web builds.
String? testMemberProfileStoragePath;

/// Reads the persisted JSON blob from `localStorage` (read-only v1 fallback).
String? readMemberProfilesJson() {
  try {
    return _localStorage?.getItem(_storageKey.toJS)?.toDart ??
        _localStorage?.getItem(_legacyStorageKey.toJS)?.toDart;
  } catch (_) {
    return null;
  }
}

/// Writes the JSON blob to the isolated v2 `localStorage` key.
void writeMemberProfilesJson(String json) {
  try {
    _localStorage?.setItem(_storageKey.toJS, json.toJS);
  } catch (error) {
    throw MemberProfileStorageException(error);
  }
}

/// Surfaces a failed `localStorage` write to the profile save caller.
class MemberProfileStorageException implements Exception {
  /// Creates an exception wrapping [cause].
  const MemberProfileStorageException(this.cause);

  /// Underlying storage error.
  final Object cause;

  @override
  String toString() => 'MemberProfileStorageException: $cause';
}

/// Clears persisted v2 and legacy v1 rows (scenario reset).
void clearMemberProfilesJsonStorage() {
  try {
    _localStorage?.removeItem(_storageKey.toJS);
    _localStorage?.removeItem(_legacyStorageKey.toJS);
  } catch (_) {
    // Ignore storage access errors.
  }
}
