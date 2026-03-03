import 'dart:async';

import 'package:flutter/material.dart';

import '../../bootstrap.dart';
import '../../core/models/backup_item.dart';
import '../../domain/models.dart';
import '../../telegram/telegram_gateway.dart';
import '../ui_status.dart';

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

  StreamSubscription<UploadJobState>? _jobsSubscription;

  AuthState _authState = const AuthState(stage: AuthStage.loggedOut);
  BackupSettings _settings = BackupSettings.defaults();
  UploadJobState _jobState = const UploadJobState(
    jobs: <UploadJob>[],
    queued: 0,
    uploading: 0,
    succeeded: 0,
    failed: 0,
    paused: 0,
  );

  bool _loading = false;
  BackupUiEvent? _lastUiEvent;
  bool _shouldPromptRestore = false;

  AuthState get authState => _authState;
  BackupSettings get settings => _settings;
  BackupUiEvent? get lastUiEvent => _lastUiEvent;
  bool get loading => _loading;
  bool get shouldPromptRestore => _shouldPromptRestore;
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
      _settings = await _services.settingsStore.loadSettings();
      _authState = await _services.telegramGateway.getAuthState();
      _jobsSubscription = _services.uploadQueue.watchJobs().listen((UploadJobState s) {
        _jobState = s;
      });
      await _services.uploadQueue.initialize();
      await _detectRestorePrompt();
      _setUiStatus(UiStatusKind.info, 'Ready', notifyNow: false);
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
    _settings = await _services.settingsStore.loadSettings();
    _authState = await _services.telegramGateway.getAuthState();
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
      _authState = await _services.telegramGateway.startLogin(phone.trim());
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
      await _services.telegramGateway.submitCode(code.trim());
      _authState = await _services.telegramGateway.getAuthState();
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
      await _detectRestorePrompt();
    } on TelegramGatewayException catch (error) {
      _setUiStatus(UiStatusKind.error, error.message, notifyNow: false);
    } finally {
      _setLoading(false);
    }
  }

  Future<void> submitPassword(String password) async {
    _setLoading(true);
    try {
      await _services.telegramGateway.submitPassword(password);
      _authState = await _services.telegramGateway.getAuthState();
      onAuthChanged?.call(_authState);
      _setUiStatus(UiStatusKind.success, 'Authenticated.', notifyNow: false);
      if (onSyncRequested != null) {
        await onSyncRequested!(force: true, userInitiated: false);
      }
      await _detectRestorePrompt();
    } on TelegramGatewayException catch (error) {
      _setUiStatus(UiStatusKind.error, error.message, notifyNow: false);
    } finally {
      _setLoading(false);
    }
  }

  Future<void> logout() async {
    _setLoading(true);
    try {
      await _services.telegramGateway.logout();
      _authState = await _services.telegramGateway.getAuthState();
      _shouldPromptRestore = false;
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
      await _services.settingsStore.saveSettings(next);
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

  void dismissRestorePrompt() {
    _shouldPromptRestore = false;
    notifyListeners();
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

  Future<void> _detectRestorePrompt() async {
    _shouldPromptRestore = false;
    if (!_authState.isAuthorized || _jobState.jobs.isNotEmpty) {
      return;
    }
    try {
      final List<TelegramSavedMessageDocument> remote =
          await _services.telegramGateway.listSavedMessageDocuments(limit: 1);
      if (remote.isNotEmpty) {
        _shouldPromptRestore = true;
      }
    } catch (_) {}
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
    _jobsSubscription?.cancel();
    super.dispose();
  }
}
