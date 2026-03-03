import '../../domain/models.dart';
import '../../storage/settings_store.dart';

class SettingsPolicyRepository {
  const SettingsPolicyRepository(this._store);

  final BackupSettingsStore _store;

  Future<BackupSettings> load() => _store.loadSettings();

  Future<void> save(BackupSettings settings) => _store.saveSettings(settings);
}
