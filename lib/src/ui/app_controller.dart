import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:photo_manager/photo_manager.dart';

import '../bootstrap.dart';
import '../domain/models.dart';
import '../media/backup_scanner.dart';
import '../services/backup_coordinator.dart';
import '../telegram/telegram_gateway.dart';
import 'ui_status.dart';

class AppController extends ChangeNotifier {
  AppController(this._services);

  static const int _assetFetchPageSize = 120;

  final AppServices _services;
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

  final List<String> _logs = <String>[];
  List<AssetEntity> _assets = <AssetEntity>[];
  Map<String, JobStatus> _idToStatus = <String, JobStatus>{};
  List<AssetPathEntity> _albums = <AssetPathEntity>[];
  AssetPathEntity? _selectedAlbum;
  AssetPathEntity? _activeAlbum;
  bool _sortNewestFirst = true;
  int _assetPage = 0;
  bool _hasMoreAssets = true;
  bool _loadingMoreAssets = false;
  Timer? _statusRefreshDebounce;
  int _statusRefreshGeneration = 0;

  bool _loading = false;
  String? _statusMessage;
  BackupUiEvent? _lastUiEvent;
  bool _shouldPromptRestore = false;

  AuthState get authState => _authState;
  BackupSettings get settings => _settings;
  UploadJobState get jobState => _jobState;
  bool get loading => _loading;
  bool get hasMoreAssets => _hasMoreAssets;
  bool get loadingMoreAssets => _loadingMoreAssets;
  String? get statusMessage => _statusMessage;
  BackupUiEvent? get lastUiEvent => _lastUiEvent;
  bool get shouldPromptRestore => _shouldPromptRestore;
  bool get needsRestorePrompt => _shouldPromptRestore;
  bool get hasAuth => _authState.isAuthorized;
  bool get hasFailures => _jobState.failed > 0;
  bool get hasQueued => _jobState.queued > 0 || _jobState.uploading > 0;
  double get successRatio {
    final int total =
        _jobState.queued +
        _jobState.uploading +
        _jobState.succeeded +
        _jobState.failed +
        _jobState.paused;
    if (total == 0) {
      return 0;
    }
    return _jobState.succeeded / total;
  }

  String get primaryActionLabel {
    if (!hasAuth) {
      return 'Login to Continue';
    }
    if (needsRestorePrompt) {
      return 'Restore Status';
    }
    if (hasFailures) {
      return 'Fix Failed Uploads';
    }
    return 'Backup Now';
  }

  List<String> get logs => List<String>.unmodifiable(_logs);
  List<AssetEntity> get assets => _assets;
  Map<String, JobStatus> get idToStatus => _idToStatus;
  List<AssetPathEntity> get albums => _albums;
  AssetPathEntity? get selectedAlbum => _selectedAlbum;
  bool get sortNewestFirst => _sortNewestFirst;

  void setSelectedAlbum(AssetPathEntity? album) {
    _selectedAlbum = album;
    fetchAssets();
  }

  void setSortNewestFirst(bool value) {
    _sortNewestFirst = value;
    _sortAssets();
    notifyListeners();
  }

  void _sortAssets() {
    _assets.sort(
      (a, b) => _sortNewestFirst
          ? b.createDateTime.compareTo(a.createDateTime)
          : a.createDateTime.compareTo(b.createDateTime),
    );
  }

  Future<void> initialize() async {
    _setLoading(true);
    try {
      _settings = await _services.settingsStore.loadSettings();
      _authState = await _services.telegramGateway.getAuthState();
      _services.backupCoordinator.setLogger(log);
      _jobsSubscription = _services.uploadQueue.watchJobs().listen((
        UploadJobState state,
      ) {
        _jobState = state;
        _scheduleVisibleStatusRefresh();
        _maybeUpdateLiveProgress(state);
        notifyListeners();
      });
      await _services.uploadQueue.initialize();
      await fetchAssets();
      await _detectRestorePrompt();

      await _services.backgroundScheduler.initialize();
      if (_settings.autoBackupEnabled) {
        await _services.backgroundScheduler.schedulePeriodicTask();
      }

      if (_settings.consentAccepted && _authState.isAuthorized) {
        log('Auto-scanning for new media...');
        unawaited(_performBackupNow(setLoading: false));
      }

      _setUiStatus(UiStatusKind.info, 'Ready', notifyNow: false);
    } on TelegramGatewayException catch (error) {
      _setUiStatus(UiStatusKind.error, error.message, notifyNow: false);
    } catch (error) {
      _setUiStatus(UiStatusKind.error, '$error', notifyNow: false);
    } finally {
      _setLoading(false);
    }
  }

  Future<void> startLogin(String phoneNumber) async {
    if (phoneNumber.trim().isEmpty) {
      _setUiStatus(UiStatusKind.warn, 'Phone number is required.');
      return;
    }

    _setLoading(true);
    try {
      _authState = await _services.telegramGateway.startLogin(
        phoneNumber.trim(),
      );
      _setUiStatus(
        UiStatusKind.info,
        'Verification code sent.',
        notifyNow: false,
      );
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
      if (_authState.stage == AuthStage.awaitingPassword) {
        _setUiStatus(
          UiStatusKind.warn,
          '2FA enabled, submit account password.',
          notifyNow: false,
        );
      } else {
        _setUiStatus(UiStatusKind.success, 'Authenticated.', notifyNow: false);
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
      _setUiStatus(UiStatusKind.success, 'Authenticated.', notifyNow: false);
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
      }
      _setUiStatus(UiStatusKind.success, 'Settings saved.', notifyNow: false);
    } finally {
      _setLoading(false);
    }
  }

  Future<void> scanAndEnqueueNow() async {
    _setLoading(true);
    try {
      _setUiStatus(
        UiStatusKind.info,
        'Scanning media library...',
        notifyNow: false,
      );
      final ScanEnqueueResult result = await _services.backupCoordinator
          .scanAndEnqueue();
      _setUiStatus(
        UiStatusKind.info,
        'Scanned ${result.scanned}, queued ${result.enqueued}.',
        notifyNow: false,
      );
    } on BackupPermissionException catch (error) {
      _setUiStatus(UiStatusKind.warn, error.message, notifyNow: false);
    } catch (error) {
      _setUiStatus(UiStatusKind.error, '$error', notifyNow: false);
    } finally {
      _setLoading(false);
    }
  }

  Future<void> processQueueNow({bool ignoreConstraints = false}) async {
    _setLoading(true);
    try {
      final ProcessQueueResult result = await _services.backupCoordinator
          .processQueue(ignoreConstraints: ignoreConstraints);
      if (result.pausedForConstraints) {
        _setUiStatus(
          UiStatusKind.warn,
          'Paused: network/charging constraints not met.',
          actionHint: 'Connect to Wi-Fi and power, then retry.',
          notifyNow: false,
        );
      } else {
        _setUiStatus(
          result.failed > 0 ? UiStatusKind.warn : UiStatusKind.success,
          'Processed ${result.processed}, success ${result.succeeded}, failed ${result.failed}.',
          notifyNow: false,
        );
      }
    } catch (error) {
      _setUiStatus(UiStatusKind.error, '$error', notifyNow: false);
    } finally {
      _setLoading(false);
    }
  }

  Future<void> backupNow() => _performBackupNow(setLoading: true);

  Future<void> _performBackupNow({required bool setLoading}) async {
    if (setLoading) {
      _setLoading(true);
    }
    try {
      log('Starting backup...');
      _setUiStatus(
        UiStatusKind.info,
        'Scanning media library...',
        notifyNow: false,
      );
      final ScanEnqueueResult scanResult = await _services.backupCoordinator
          .scanAndEnqueue();
      _setUiStatus(
        UiStatusKind.info,
        'Scan done. ${scanResult.enqueued} queued. Uploading in batches...',
        notifyNow: false,
      );
      int processed = 0;
      int succeeded = 0;
      int failed = 0;
      while (true) {
        final ProcessQueueResult batch = await _services.backupCoordinator
            .processQueue(ignoreConstraints: true, maxJobs: 24);
        processed += batch.processed;
        succeeded += batch.succeeded;
        failed += batch.failed;
        if (batch.processed > 0) {
          _setUiStatus(
            UiStatusKind.info,
            'Uploading... processed $processed, success $succeeded, failed $failed.',
            notifyNow: false,
          );
        }
        if (batch.processed == 0) {
          break;
        }
      }
      _setUiStatus(
        failed > 0 ? UiStatusKind.warn : UiStatusKind.success,
        'Backup complete. Scanned ${scanResult.scanned}, queued ${scanResult.enqueued}, '
        'processed $processed, success $succeeded, failed $failed.',
        notifyNow: false,
      );
      log(_statusMessage!);
    } on BackupPermissionException catch (error) {
      _setUiStatus(UiStatusKind.warn, error.message, notifyNow: false);
    } catch (error) {
      _setUiStatus(
        UiStatusKind.error,
        'Backup failed: $error',
        notifyNow: false,
      );
    } finally {
      if (setLoading) {
        _setLoading(false);
      }
    }
  }

  Future<void> scheduleBackgroundRunNow() async {
    _setLoading(true);
    try {
      await _services.backgroundScheduler.runNow();
      _setUiStatus(
        UiStatusKind.info,
        'Background sync task scheduled.',
        notifyNow: false,
      );
    } catch (error) {
      _setUiStatus(UiStatusKind.error, '$error', notifyNow: false);
    } finally {
      _setLoading(false);
    }
  }

  Future<void> reconcileBackupsNow() async {
    _setLoading(true);
    try {
      final ReconcileResult result = await _services.backupCoordinator
          .reconcileFromTelegramV2();
      _shouldPromptRestore = false;
      _setUiStatus(
        result.unmatchedRemote > 0 ? UiStatusKind.warn : UiStatusKind.success,
        'Reconciled ${result.reconciled} items (exact ${result.exactMatched}, '
        'legacy ${result.legacyMatched}, unmatched ${result.unmatchedRemote}, '
        'collisions ${result.collisions}).',
        notifyNow: false,
      );
      log(_statusMessage!);
    } on BackupPermissionException catch (error) {
      _setUiStatus(UiStatusKind.warn, error.message, notifyNow: false);
    } on TelegramGatewayException catch (error) {
      _setUiStatus(UiStatusKind.error, error.message, notifyNow: false);
    } catch (error) {
      _setUiStatus(UiStatusKind.error, '$error', notifyNow: false);
    } finally {
      _setLoading(false);
    }
  }

  Future<void> retryFailedNow() async {
    _setLoading(true);
    try {
      final int moved = await _services.uploadQueue.requeueRetryableFailures();
      if (moved == 0) {
        _setUiStatus(
          UiStatusKind.info,
          'No retryable failed jobs found.',
          notifyNow: false,
        );
      } else {
        final ProcessQueueResult result = await _services.backupCoordinator
            .processQueue(ignoreConstraints: true);
        _setUiStatus(
          result.failed > 0 ? UiStatusKind.warn : UiStatusKind.success,
          'Retried $moved jobs. Processed ${result.processed}, failed ${result.failed}.',
          notifyNow: false,
        );
      }
    } catch (error) {
      _setUiStatus(UiStatusKind.error, '$error', notifyNow: false);
    } finally {
      _setLoading(false);
    }
  }

  Future<void> runPrimaryAction() async {
    if (!hasAuth) {
      _setUiStatus(
        UiStatusKind.warn,
        'Login required before backup.',
        actionHint: 'Open Settings > Authentication.',
      );
      return;
    }
    if (needsRestorePrompt) {
      await reconcileBackupsNow();
      return;
    }
    if (hasFailures) {
      await retryFailedNow();
      return;
    }
    await backupNow();
  }

  Future<void> refreshDashboard() async {
    _setLoading(true);
    try {
      await _services.uploadQueue.initialize();
      await fetchAssets();
      await _detectRestorePrompt();
      _setUiStatus(UiStatusKind.info, 'Dashboard refreshed.', notifyNow: false);
    } catch (error) {
      _setUiStatus(UiStatusKind.error, '$error', notifyNow: false);
    } finally {
      _setLoading(false);
    }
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
      _setUiStatus(
        UiStatusKind.info,
        'Local metadata cleared.',
        notifyNow: false,
      );
    } catch (error) {
      _setUiStatus(UiStatusKind.error, '$error', notifyNow: false);
    } finally {
      _setLoading(false);
    }
  }

  Future<void> resetCheckpoint() async {
    _setLoading(true);
    try {
      await _services.settingsStore.saveCheckpoint(
        DateTime.fromMillisecondsSinceEpoch(0),
      );
      _setUiStatus(
        UiStatusKind.info,
        'Checkpoint reset. Next scan will include all items.',
        notifyNow: false,
      );
    } catch (error) {
      _setUiStatus(UiStatusKind.error, '$error', notifyNow: false);
    } finally {
      _setLoading(false);
    }
  }

  Future<void> uploadSingleItem(BackupCandidate candidate) async {
    _setLoading(true);
    try {
      final int enqueued = await _services.uploadQueue.enqueueSingle(candidate);
      if (enqueued > 0) {
        await _services.backupCoordinator.processQueue(ignoreConstraints: true);
      }
      _setUiStatus(
        UiStatusKind.info,
        enqueued > 0 ? 'Item queued for backup.' : 'Item already in queue.',
        notifyNow: false,
      );
    } catch (error) {
      _setUiStatus(UiStatusKind.error, '$error', notifyNow: false);
    } finally {
      _setLoading(false);
    }
  }

  @override
  void dispose() {
    _statusRefreshDebounce?.cancel();
    _jobsSubscription?.cancel();
    _services.dispose();
    super.dispose();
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
    _statusMessage = message;
    _lastUiEvent = BackupUiEvent(
      kind: kind,
      message: message,
      actionHint: actionHint,
    );
    if (notifyNow) {
      notifyListeners();
    }
  }

  void log(String message) {
    final String timestamp = DateTime.now()
        .toIso8601String()
        .split('T')
        .last
        .split('.')
        .first;
    _logs.insert(0, '[$timestamp] $message');
    if (_logs.length > 100) {
      _logs.removeLast();
    }
    notifyListeners();
  }

  void _scheduleVisibleStatusRefresh() {
    _statusRefreshDebounce?.cancel();
    _statusRefreshDebounce = Timer(const Duration(milliseconds: 250), () {
      unawaited(_refreshVisibleStatuses());
    });
  }

  Future<void> _refreshVisibleStatuses() async {
    final int generation = ++_statusRefreshGeneration;
    if (_assets.isEmpty) {
      if (_idToStatus.isNotEmpty) {
        _idToStatus = <String, JobStatus>{};
        notifyListeners();
      }
      return;
    }
    final List<String> ids = _assets.map((AssetEntity a) => a.id).toList();
    try {
      final Map<String, JobStatus> statuses = await _services.uploadQueue
          .getStatusesForLocalIds(ids);
      if (generation != _statusRefreshGeneration) {
        return;
      }
      if (!mapEquals(_idToStatus, statuses)) {
        _idToStatus = statuses;
        notifyListeners();
      }
    } catch (error) {
      log('Status refresh failed: $error');
    }
  }

  void _maybeUpdateLiveProgress(UploadJobState state) {
    final bool active = state.uploading > 0 || state.queued > 0;
    if (!active) {
      return;
    }

    final String liveMessage =
        'Uploading... ${state.succeeded} done, ${state.uploading} uploading, '
        '${state.queued} queued, ${state.failed} failed.';
    if (_statusMessage == liveMessage) {
      return;
    }

    _setUiStatus(
      UiStatusKind.info,
      liveMessage,
      actionHint: state.failed > 0
          ? 'Failed items can be retried from Settings.'
          : null,
      notifyNow: false,
    );
  }

  Future<void> fetchAssets() async {
    final PermissionState ps = await PhotoManager.requestPermissionExtend();
    if (!ps.isAuth) {
      _setUiStatus(
        UiStatusKind.warn,
        'Photo permission is missing.',
        actionHint: 'Grant permission in system settings.',
      );
      log('Permission denied for photo library.');
      return;
    }

    final List<AssetPathEntity> paths = await PhotoManager.getAssetPathList(
      type: RequestType.common,
      hasAll: true,
    );

    _albums = paths;

    if (paths.isEmpty) {
      log('No media found.');
      _assets = <AssetEntity>[];
      _idToStatus = <String, JobStatus>{};
      notifyListeners();
      return;
    }

    AssetPathEntity albumToUse = _selectedAlbum ?? paths.first;
    if (_selectedAlbum == null) {
      for (final AssetPathEntity album in paths) {
        if (album.isAll) {
          albumToUse = album;
          break;
        }
      }
    }

    log('Loading from album: ${albumToUse.name}');
    _activeAlbum = albumToUse;
    _assetPage = 0;
    _hasMoreAssets = true;
    _assets = <AssetEntity>[];
    _idToStatus = <String, JobStatus>{};
    notifyListeners();

    await loadMoreAssets();
    log('Loaded ${_assets.length} media items from ${albumToUse.name}.');
  }

  Future<void> loadMoreAssets() async {
    final AssetPathEntity? album = _activeAlbum;
    if (album == null || _loadingMoreAssets || !_hasMoreAssets) {
      return;
    }

    _loadingMoreAssets = true;
    notifyListeners();
    try {
      final List<AssetEntity> chunk = await album.getAssetListPaged(
        page: _assetPage,
        size: _assetFetchPageSize,
      );
      if (chunk.isEmpty) {
        _hasMoreAssets = false;
        return;
      }

      _assetPage += 1;
      _assets = <AssetEntity>[..._assets, ...chunk];
      _sortAssets();
      if (chunk.length < _assetFetchPageSize) {
        _hasMoreAssets = false;
      }
      await _refreshVisibleStatuses();
    } finally {
      _loadingMoreAssets = false;
      notifyListeners();
    }
  }

  Future<void> _detectRestorePrompt() async {
    _shouldPromptRestore = false;
    if (!_authState.isAuthorized || _jobState.jobs.isNotEmpty) {
      return;
    }
    try {
      final List<TelegramSavedMessageDocument> remote = await _services
          .telegramGateway
          .listSavedMessageDocuments(limit: 1);
      if (remote.isNotEmpty) {
        _shouldPromptRestore = true;
      }
    } catch (_) {
      // Best effort only.
    }
  }
}
