import 'package:shared_preferences/shared_preferences.dart';

import '../domain/models.dart';

class BackupSettingsStore {
  static const String _settingsKey = 'backup_settings_v1';
  static const String _checkpointKey = 'last_scan_checkpoint_ms_v1';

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

  Future<void> clear() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.remove(_settingsKey);
    await prefs.remove(_checkpointKey);
  }
}
