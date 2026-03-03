import 'dart:async';

import 'package:flutter/material.dart';
import 'package:photo_manager/photo_manager.dart';

import '../../bootstrap.dart';
import '../../core/models/backup_item.dart';
import '../../domain/models.dart';
import '../../telegram/telegram_gateway.dart';
import '../ui_status.dart';

class BackupAlbumOption {
  const BackupAlbumOption({
    required this.id,
    required this.name,
    required this.assetCount,
  });

  final String id;
  final String name;
  final int assetCount;
}

class SettingsController extends ChangeNotifier {
  SettingsController(
    this._services, {
    this.onAuthChanged,
    this.onSettingsChanged,
    this.onSyncRequested,
  });

  final AppServices _services;
  final ValueChanged<AuthState>? onAuthChanged;
  final ValueChanged<BackupSettings>? onSettingsChanged;
  final Future<void> Function({bool force, bool userInitiated})? onSyncRequested;

  AuthState _authState = const AuthState(stage: AuthStage.loggedOut);
  BackupSettings _settings = BackupSettings.defaults();

  bool _loading = false;
  BackupUiEvent? _lastUiEvent;

  AuthState get authState => _authState;
  BackupSettings get settings => _settings;
  BackupUiEvent? get lastUiEvent => _lastUiEvent;
  bool get loading => _loading;
  ThemeMode get themeMode {
    switch (_settings.themePreference) {
      case ThemePreference.light:
        return ThemeMode.light;
      case ThemePreference.dark:
        return ThemeMode.dark;
      case ThemePreference.system:
        return ThemeMode.system;
    }
  }

  Future<void> initialize() async {
    _setLoading(true);
    try {
      _settings = await _services.settingsPolicyRepository.load();
      await _services.authController.refresh();
      _authState = _services.authController.state;
      await _services.uploadQueue.initialize();
      onAuthChanged?.call(_authState);
      onSettingsChanged?.call(_settings);
    } on TelegramGatewayException catch (error) {
      _setUiStatus(UiStatusKind.error, error.message, notifyNow: false);
    } catch (error) {
      _setUiStatus(UiStatusKind.error, '$error', notifyNow: false);
    } finally {
      _setLoading(false);
    }
  }

  Future<void> onAppResumed() async {
    await _refreshFromSources();
  }

  Future<void> _refreshFromSources() async {
    _settings = await _services.settingsPolicyRepository.load();
    await _services.authController.refresh();
    _authState = _services.authController.state;
    onAuthChanged?.call(_authState);
    onSettingsChanged?.call(_settings);
    notifyListeners();
  }

  Future<void> startLogin(String phone) async {
    if (phone.trim().isEmpty) {
      _setUiStatus(UiStatusKind.warn, 'Phone number is required.');
      return;
    }

    _setLoading(true);
    try {
      _authState = await _services.authController.startLogin(phone.trim());
      _setUiStatus(UiStatusKind.info, 'Verification code sent.', notifyNow: false);
      onAuthChanged?.call(_authState);
    } on TelegramGatewayException catch (error) {
      _setUiStatus(UiStatusKind.error, error.message, notifyNow: false);
    } finally {
      _setLoading(false);
    }
  }

  Future<void> submitCode(String code) async {
    _setLoading(true);
    try {
      _authState = await _services.authController.submitCode(code.trim());
      onAuthChanged?.call(_authState);
      if (_authState.stage == AuthStage.awaitingPassword) {
        _setUiStatus(
          UiStatusKind.warn,
          '2FA enabled, submit account password.',
          notifyNow: false,
        );
      } else {
        _setUiStatus(UiStatusKind.success, 'Authenticated.', notifyNow: false);
        if (onSyncRequested != null) {
          await onSyncRequested!(force: true, userInitiated: false);
        }
      }
    } on TelegramGatewayException catch (error) {
      _setUiStatus(UiStatusKind.error, error.message, notifyNow: false);
    } finally {
      _setLoading(false);
    }
  }

  Future<void> submitPassword(String password) async {
    _setLoading(true);
    try {
      _authState = await _services.authController.submitPassword(password);
      onAuthChanged?.call(_authState);
      _setUiStatus(UiStatusKind.success, 'Authenticated.', notifyNow: false);
      if (onSyncRequested != null) {
        await onSyncRequested!(force: true, userInitiated: false);
      }
    } on TelegramGatewayException catch (error) {
      _setUiStatus(UiStatusKind.error, error.message, notifyNow: false);
    } finally {
      _setLoading(false);
    }
  }

  Future<void> logout() async {
    _setLoading(true);
    try {
      _authState = await _services.authController.logout();
      _setUiStatus(UiStatusKind.info, 'Logged out.', notifyNow: false);
      onAuthChanged?.call(_authState);
    } on TelegramGatewayException catch (error) {
      _setUiStatus(UiStatusKind.error, error.message, notifyNow: false);
    } finally {
      _setLoading(false);
    }
  }

  Future<void> updateSettings(BackupSettings next) async {
    _setLoading(true);
    try {
      _settings = next;
      await _services.settingsPolicyRepository.save(next);
      if (next.autoBackupEnabled) {
        await _services.backgroundScheduler.schedulePeriodicTask();
      } else {
        await _services.backgroundScheduler.cancelPeriodicTask();
      }
      _setUiStatus(UiStatusKind.success, 'Settings saved.', notifyNow: false);
      onSettingsChanged?.call(_settings);
    } finally {
      _setLoading(false);
    }
  }

  Future<void> updateThemePreference(ThemePreference pref) async {
    await updateSettings(_settings.copyWith(themePreference: pref));
  }

  Future<List<BackupAlbumOption>> loadBackupAlbumOptions() async {
    final permission = await _services.mediaPermissionService.getCurrent(
      probeSelection: true,
    );
    if (!permission.hasAccess) {
      return <BackupAlbumOption>[];
    }

    final List<AssetPathEntity> common = await PhotoManager.getAssetPathList(
      type: RequestType.common,
      hasAll: false,
    );
    final List<AssetPathEntity> albums = common
        .where((AssetPathEntity p) => !p.isAll)
        .toList(growable: false);
    final List<BackupAlbumOption> options = <BackupAlbumOption>[];
    for (final AssetPathEntity album in albums) {
      final int count = await album.assetCountAsync;
      options.add(
        BackupAlbumOption(
          id: album.id,
          name: album.name,
          assetCount: count < 0 ? 0 : count,
        ),
      );
    }
    options.sort((BackupAlbumOption a, BackupAlbumOption b) {
      final int countCmp = b.assetCount.compareTo(a.assetCount);
      if (countCmp != 0) {
        return countCmp;
      }
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return options;
  }

  Future<void> updateSelectedBackupAlbums(List<String> selectedAlbumIds) async {
    final List<String> normalized = selectedAlbumIds
        .where((String id) => id.trim().isNotEmpty)
        .toSet()
        .toList(growable: false);
    await updateSettings(
      _settings.copyWith(selectedBackupAlbumIds: normalized),
    );
  }

  Future<void> maybeRunAutoSmartSync({
    bool force = false,
    bool userInitiated = false,
  }) async {
    if (onSyncRequested != null) {
      await onSyncRequested!(force: force, userInitiated: userInitiated);
      return;
    }

    await _services.syncOrchestrator.run(
      trigger: userInitiated ? SyncTrigger.userInitiated : SyncTrigger.periodic,
      userInitiated: userInitiated,
    );
  }

  Future<void> clearLocalMetadata() async {
    _setLoading(true);
    try {
      await _services.backupCoordinator.clearLocalMetadata();
      _settings = BackupSettings.defaults();
      _setUiStatus(UiStatusKind.info, 'Local metadata cleared.', notifyNow: false);
      onSettingsChanged?.call(_settings);
    } catch (error) {
      _setUiStatus(UiStatusKind.error, '$error', notifyNow: false);
    } finally {
      _setLoading(false);
    }
  }

  void _setLoading(bool value) {
    _loading = value;
    notifyListeners();
  }

  void _setUiStatus(
    UiStatusKind kind,
    String message, {
    String? actionHint,
    bool notifyNow = true,
  }) {
    _lastUiEvent = BackupUiEvent(
      kind: kind,
      message: message,
      actionHint: actionHint,
    );
    if (notifyNow) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    super.dispose();
  }
}
