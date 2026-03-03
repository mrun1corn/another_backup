import 'package:flutter_test/flutter_test.dart';

import 'package:t_new/src/domain/models.dart';

void main() {
  group('backup settings theme preference', () {
    test('defaults to system when key missing', () {
      final BackupSettings settings = BackupSettings.fromJsonString(
        '{"wifiOnly":true,"requireCharging":true,"autoBackupEnabled":false,"includeVideos":true,"includePhotos":true,"consentAccepted":false}',
      );

      expect(settings.themePreference, ThemePreference.system);
    });

    test('parses valid theme preference values', () {
      final BackupSettings light = BackupSettings.fromJsonString(
        '{"themePreference":"light"}',
      );
      final BackupSettings dark = BackupSettings.fromJsonString(
        '{"themePreference":"dark"}',
      );
      final BackupSettings system = BackupSettings.fromJsonString(
        '{"themePreference":"system"}',
      );

      expect(light.themePreference, ThemePreference.light);
      expect(dark.themePreference, ThemePreference.dark);
      expect(system.themePreference, ThemePreference.system);
    });

    test('falls back to system for unknown values', () {
      final BackupSettings settings = BackupSettings.fromJsonString(
        '{"themePreference":"unknown"}',
      );

      expect(settings.themePreference, ThemePreference.system);
    });

    test('serializes themePreference field', () {
      final BackupSettings settings = BackupSettings.defaults().copyWith(
        themePreference: ThemePreference.dark,
      );

      final BackupSettings parsed = BackupSettings.fromJsonString(
        settings.toJsonString(),
      );

      expect(parsed.themePreference, ThemePreference.dark);
    });
  });
}
