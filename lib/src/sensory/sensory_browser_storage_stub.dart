/// VM/test fallback when `dart:library.js_interop` is unavailable.
Future<String?> readSensoryBrowserJson() async => null;

/// Returns false when browser storage is not available.
Future<bool> writeSensoryBrowserJson(String json) async => false;
