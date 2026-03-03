import 'package:shared_preferences/shared_preferences.dart';

import '../domain/models.dart';

class BackupSettingsStore {
  static const String _settingsKey = 'backup_settings_v1';
  static const String _checkpointKey = 'last_scan_checkpoint_ms_v1';
  static const String _lastSmartSyncKey = 'last_smart_sync_ms_v1';
  static const String _mediaCursorKey = 'media_cursor_v1';

  Future<BackupSettings> loadSettings() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    return BackupSettings.fromJsonString(prefs.getString(_settingsKey));
  }

  Future<void> saveSettings(BackupSettings settings) async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.setString(_settingsKey, settings.toJsonString());
  }

  Future<DateTime> loadCheckpoint() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final int? millis = prefs.getInt(_checkpointKey);
    if (millis == null) {
      return DateTime.fromMillisecondsSinceEpoch(0);
    }
    return DateTime.fromMillisecondsSinceEpoch(millis);
  }

  Future<void> saveCheckpoint(DateTime timestamp) async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_checkpointKey, timestamp.millisecondsSinceEpoch);
  }

  Future<DateTime?> loadLastSmartSyncAt() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final int? millis = prefs.getInt(_lastSmartSyncKey);
    if (millis == null) {
      return null;
    }
    return DateTime.fromMillisecondsSinceEpoch(millis);
  }

  Future<void> saveLastSmartSyncAt(DateTime timestamp) async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_lastSmartSyncKey, timestamp.millisecondsSinceEpoch);
  }

  Future<void> clear() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.remove(_settingsKey);
    await prefs.remove(_checkpointKey);
    await prefs.remove(_lastSmartSyncKey);
    await prefs.remove(_mediaCursorKey);
  }

  Future<String?> loadMediaCursor() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    return prefs.getString(_mediaCursorKey);
  }

  Future<void> saveMediaCursor(String cursorJson) async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.setString(_mediaCursorKey, cursorJson);
  }
}
