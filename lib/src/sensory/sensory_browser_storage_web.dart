import 'package:web/web.dart' as web;

const _storageKey = 'refuge_powersync_demo.sensory_prefs';

/// Reads persisted sensory JSON from `localStorage`, or null when missing.
Future<String?> readSensoryBrowserJson() async {
  try {
    return web.window.localStorage.getItem(_storageKey);
  } on Object {
    return null;
  }
}

/// Persists sensory JSON to `localStorage`.
Future<bool> writeSensoryBrowserJson(String json) async {
  try {
    web.window.localStorage.setItem(_storageKey, json);
    return true;
  } on Object {
    return false;
  }
}
