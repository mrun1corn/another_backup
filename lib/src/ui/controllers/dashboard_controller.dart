import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:photo_manager/photo_manager.dart';

import '../../bootstrap.dart';
import '../../core/models/backup_item.dart';
import '../../domain/models.dart';
import '../../features/media_index/media_index_service.dart';
import '../../features/media_permission/media_permission_models.dart';
import '../../media/backup_scanner.dart';
import '../../services/backup_coordinator.dart';
import '../../services/constraint_checker.dart';
import '../../telegram/telegram_gateway.dart';
import '../workflow_models.dart';
import '../ui_status.dart';

enum GalleryLoadState {
  loading,
  ready,
  permissionLimitedEmpty,
  permissionDenied,
  error,
}

enum DeleteScope { localOnly, cloudOnly, both }

class DashboardController extends ChangeNotifier {
  DashboardController(this._services);

  static const int _assetFetchPageSize = 180;
  static const int _initialLocalAssetTarget = 540;
  static const int _maxInitialPrefetchPages = 6;
  static const Duration _foregroundSyncThrottle = Duration(minutes: 10);
  static const Duration _deepScanInterval = Duration(hours: 6);

  final AppServices _services;

  StreamSubscription<UploadJobState>? _jobsSubscription;
  StreamSubscription<MediaChangeEvent>? _mediaChangeSubscription;
  Timer? _statusRefreshDebounce;
  Timer? _mediaChangeDebounce;

  AuthState _authState = const AuthState(stage: AuthStage.loggedOut);
  BackupSettings _settings = BackupSettings.defaults();
  List<AssetEntity> _assets = <AssetEntity>[];
  Map<String, JobStatus> _idToStatus = <String, JobStatus>{};
  List<AssetPathEntity> _albums = <AssetPathEntity>[];
  AssetPathEntity? _selectedAlbum;
  AssetPathEntity? _activeAlbum;
  bool _sortNewestFirst = true;
  int _assetPage = 0;
  bool _hasMoreAssets = true;
  bool _loadingMoreAssets = false;
  int _statusRefreshGeneration = 0;

  BackupUiEvent? _lastUiEvent;
  List<TelegramSavedMessageDocument> _cloudOnlyDocuments =
      <TelegramSavedMessageDocument>[];
  SmartWorkflowState _workflowState = SmartWorkflowState.idle;
  DateTime? _lastSmartSyncAt;
  ConstraintHint? _activeConstraintHint;
  bool _constraintPromptDismissed = false;
  bool _restorePromptAvailable = false;
  bool _restorePromptDismissed = false;
  Future<void>? _smartSyncInFlight;
  int _lastMatchedBackedUp = 0;
  int _lastUploadedSucceeded = 0;
  int _lastUploadedFailed = 0;
  SyncProgress _syncProgress = const SyncProgress(phase: SyncPhase.idle);

  MediaCursor _mediaCursor = MediaCursor.initial();
  GalleryLoadState _galleryLoadState = GalleryLoadState.loading;
  MediaPermissionSnapshot? _mediaPermissionSnapshot;
  bool _initialPermissionPromptAttempted = false;
  final Map<String, Future<Uint8List?>> _cloudPreviewFutures =
      <String, Future<Uint8List?>>{};
  UploadJobState _jobState = const UploadJobState(
    jobs: <UploadJob>[],
    queued: 0,
    uploading: 0,
    succeeded: 0,
    failed: 0,
    paused: 0,
  );

  SmartWorkflowState get workflowState => _workflowState;
  String get workflowSummary {
    switch (_workflowState) {
      case SmartWorkflowState.syncing:
        return 'Syncing local and cloud media...';
      case SmartWorkflowState.healthy:
        final DateTime? last = _lastSmartSyncAt;
        if (last == null) {
          return 'All set.';
        }
        return 'Up to date • Last sync ${_formatTime(last)}';
      case SmartWorkflowState.deferredConstraints:
        if (_activeConstraintHint != null) {
          final List<String> blockers = <String>[];
          if (_activeConstraintHint!.requiresWifi &&
              !_activeConstraintHint!.onWifi) {
            blockers.add('Wi-Fi');
          }
          if (_activeConstraintHint!.requiresCharging &&
              !_activeConstraintHint!.isCharging) {
            blockers.add('charging');
          }
          if (blockers.isNotEmpty) {
            return 'Waiting for ${blockers.join(' + ')}';
          }
        }
        return 'Sync waiting for policy constraints';
      case SmartWorkflowState.error:
        return 'Sync needs attention';
      case SmartWorkflowState.authRequired:
        return 'Login required for cloud sync';
      case SmartWorkflowState.idle:
        return 'Ready to sync';
    }
  }

  DateTime? get lastSmartSyncAt => _lastSmartSyncAt;
  int get lastMatchedBackedUp => _lastMatchedBackedUp;
  int get lastUploadedSucceeded => _lastUploadedSucceeded;
  int get lastUploadedFailed => _lastUploadedFailed;
  bool get sortNewestFirst => _sortNewestFirst;
  List<AssetEntity> get assets => _assets;
  List<BackupItem> get mergedItems => _services.galleryRepository.buildMergedTimeline(
    localAssets: _assets,
    statuses: _idToStatus,
    cloudOnlyDocuments: _cloudOnlyDocuments,
    newestFirst: _sortNewestFirst,
  );
  List<AssetPathEntity> get albums => _albums;
  AssetPathEntity? get selectedAlbum => _selectedAlbum;
  Map<String, JobStatus> get idToStatus => _idToStatus;
  bool get hasMoreAssets => _hasMoreAssets;
  bool get loadingMoreAssets => _loadingMoreAssets;
  BackupUiEvent? get lastUiEvent => _lastUiEvent;
  SyncProgress get syncProgress => _syncProgress;
  GalleryLoadState get galleryLoadState => _galleryLoadState;
  MediaPermissionSnapshot? get mediaPermissionSnapshot => _mediaPermissionSnapshot;
  bool get showBatteryOptimizationPrompt =>
      _workflowState == SmartWorkflowState.deferredConstraints &&
      !_constraintPromptDismissed;
  ConstraintHint? get activeConstraintHint => _activeConstraintHint;
  bool get shouldPromptRestore => _restorePromptAvailable && !_restorePromptDismissed;

  Future<void> initialize() async {
    _settings = await _services.settingsPolicyRepository.load();
    _mediaCursor = MediaCursor.fromJsonString(
      await _services.settingsStore.loadMediaCursor(),
    );
    _lastSmartSyncAt = await _services.settingsStore.loadLastSmartSyncAt();
    await _services.authController.refresh();
    _authState = _services.authController.state;
    _workflowState = _authState.isAuthorized
        ? SmartWorkflowState.idle
        : SmartWorkflowState.authRequired;
    _syncProgress = const SyncProgress(phase: SyncPhase.idle);

    _services.backupCoordinator.setLogger(_log);
    _jobsSubscription = _services.uploadQueue.watchJobs().listen((UploadJobState state) {
      _jobState = state;
      _scheduleVisibleStatusRefresh();
      _maybeUpdateLiveProgress(state);
      notifyListeners();
    });
    await _services.uploadQueue.initialize();
    await fetchAssets();
    await refreshRestorePrompt();

    await _services.backgroundScheduler.initialize();
    if (_settings.autoBackupEnabled) {
      await _services.backgroundScheduler.schedulePeriodicTask();
    } else {
      await _services.backgroundScheduler.cancelPeriodicTask();
    }

    await _initializeMediaChangeWatch();

    if (_settings.consentAccepted && _authState.isAuthorized) {
      unawaited(maybeRunAutoSmartSync());
    }

    notifyListeners();
  }

  Future<void> onAppResumed() async {
    await refreshAuthState();
    await refreshSettings();
    await _runDeltaAutoBackup(allowDeepFallback: false);
    await refreshRestorePrompt();
    await maybeRunAutoSmartSync();
  }

  Future<void> refreshAuthState() async {
    await _services.authController.refresh();
    _authState = _services.authController.state;
    if (!_authState.isAuthorized) {
      _workflowState = SmartWorkflowState.authRequired;
    }
    notifyListeners();
  }

  Future<void> refreshSettings() async {
    _settings = await _services.settingsPolicyRepository.load();
    notifyListeners();
  }

  Future<void> maybeRunAutoSmartSync({
    bool force = false,
    bool userInitiated = false,
  }) async {
    if (!_authState.isAuthorized) {
      _workflowState = SmartWorkflowState.authRequired;
      notifyListeners();
      return;
    }
    if (!force && !_settings.autoBackupEnabled) {
      return;
    }
    if (_smartSyncInFlight != null) {
      await _smartSyncInFlight;
      return;
    }
    if (!force && _lastSmartSyncAt != null) {
      final Duration elapsed = DateTime.now().difference(_lastSmartSyncAt!);
      if (elapsed < _foregroundSyncThrottle) {
        return;
      }
    }
    await _runSmartSyncNow(userInitiated: userInitiated);
  }

  Future<void> _runSmartSyncNow({bool userInitiated = true}) async {
    if (_smartSyncInFlight != null) {
      await _smartSyncInFlight;
      return;
    }
    final Completer<void> completer = Completer<void>();
    _smartSyncInFlight = completer.future;

    _workflowState = SmartWorkflowState.syncing;
    final int scanTarget = await _estimateScanTarget();
    _syncProgress = SyncProgress(
      phase: SyncPhase.scanning,
      scanned: 0,
      scanTarget: scanTarget,
      uploaded: 0,
      uploadTarget: 0,
    );
    notifyListeners();

    try {
      final int maxLocalAssets = userInitiated ? 3000 : 800;
      final SmartSyncResult result = await _services.syncOrchestrator.runSmartSync(
        trigger: userInitiated
            ? SyncTrigger.userInitiated
            : SyncTrigger.appResume,
        userInitiated: userInitiated,
        maxLocalAssets: maxLocalAssets,
        scanTargetHint: scanTarget,
        onProgress: _onSmartSyncProgress,
      );
      _cloudOnlyDocuments = result.cloudOnlyDocuments;
      _lastSmartSyncAt = result.finishedAt;
      await _services.settingsStore.saveLastSmartSyncAt(result.finishedAt);
      _lastMatchedBackedUp = result.matchedBackedUp;
      _lastUploadedSucceeded = result.uploadSucceeded;
      _lastUploadedFailed = result.uploadFailed;
      _constraintPromptDismissed = false;

      final bool hasWarn = result.uploadFailed > 0 || result.constraintsDeferred;
      _syncProgress = SyncProgress(
        phase: result.constraintsDeferred ? SyncPhase.deferred : SyncPhase.done,
        scanned: result.localScanned,
        scanTarget: scanTarget,
        uploaded: result.uploadProcessed,
        uploadTarget: result.missingLocalQueued,
      );
      if (result.constraintsDeferred) {
        _workflowState = SmartWorkflowState.deferredConstraints;
        final ConstraintSnapshot snapshot = await _services.constraintChecker.snapshot();
        _activeConstraintHint = ConstraintHint(
          requiresCharging: _settings.requireCharging,
          requiresWifi: _settings.wifiOnly,
          isCharging: snapshot.isCharging,
          onWifi: snapshot.onWifi,
        );
      } else {
        _activeConstraintHint = null;
        _workflowState = hasWarn
            ? SmartWorkflowState.error
            : SmartWorkflowState.healthy;
      }

      _setUiStatus(
        hasWarn ? UiStatusKind.warn : UiStatusKind.success,
        'Smart Sync done. Local ${result.localScanned}, matched ${result.matchedBackedUp}, '
        'queued ${result.missingLocalQueued}, uploaded ${result.uploadSucceeded}/${result.uploadProcessed}, '
        'failed ${result.uploadFailed}.',
        actionHint: result.constraintsDeferred
            ? 'Uploads deferred by Wi-Fi/charging settings.'
            : null,
        notifyNow: false,
      );
      await fetchAssets();
      await refreshRestorePrompt();
    } on BackupPermissionException catch (error) {
      _workflowState = SmartWorkflowState.error;
      _syncProgress = SyncProgress(
        phase: SyncPhase.error,
        scanned: _syncProgress.scanned,
        scanTarget: _syncProgress.scanTarget,
        uploaded: _syncProgress.uploaded,
        uploadTarget: _syncProgress.uploadTarget,
      );
      _setUiStatus(UiStatusKind.warn, error.message, notifyNow: false);
    } on TelegramGatewayException catch (error) {
      _workflowState = error.code == 'unauthorized'
          ? SmartWorkflowState.authRequired
          : SmartWorkflowState.error;
      _syncProgress = SyncProgress(
        phase: error.code == 'unauthorized' ? SyncPhase.idle : SyncPhase.error,
        scanned: _syncProgress.scanned,
        scanTarget: _syncProgress.scanTarget,
        uploaded: _syncProgress.uploaded,
        uploadTarget: _syncProgress.uploadTarget,
      );
      _setUiStatus(UiStatusKind.error, error.message, notifyNow: false);
    } catch (error) {
      _workflowState = SmartWorkflowState.error;
      _syncProgress = SyncProgress(
        phase: SyncPhase.error,
        scanned: _syncProgress.scanned,
        scanTarget: _syncProgress.scanTarget,
        uploaded: _syncProgress.uploaded,
        uploadTarget: _syncProgress.uploadTarget,
      );
      _setUiStatus(UiStatusKind.error, '$error', notifyNow: false);
    } finally {
      notifyListeners();
      if (!completer.isCompleted) {
        completer.complete();
      }
      _smartSyncInFlight = null;
    }
  }

  Future<void> fetchAssets({bool userInitiatedPermissionRequest = false}) async {
    _galleryLoadState = GalleryLoadState.loading;
    notifyListeners();

    try {
      MediaPermissionSnapshot permission = await _services.mediaPermissionService
          .getCurrent(probeSelection: true);
      if (!permission.hasAccess &&
          (userInitiatedPermissionRequest || !_initialPermissionPromptAttempted)) {
        _initialPermissionPromptAttempted = true;
        permission = await _services.mediaPermissionService.requestFromUser();
      }
      _mediaPermissionSnapshot = permission;
      debugPrint('[gallery] permission=$permission');

      if (permission.level == MediaAccessLevel.limitedEmpty) {
        _galleryLoadState = GalleryLoadState.permissionLimitedEmpty;
        _assets = <AssetEntity>[];
        _idToStatus = <String, JobStatus>{};
        _setUiStatus(
          UiStatusKind.warn,
          'Selected Photos permission granted but no photos selected.',
          actionHint: 'Use Manage selected photos or switch to Allow all photos.',
          notifyNow: false,
        );
        notifyListeners();
        return;
      }
      if (!permission.hasAccess) {
        _galleryLoadState = GalleryLoadState.permissionDenied;
        _assets = <AssetEntity>[];
        _idToStatus = <String, JobStatus>{};
        _setUiStatus(
          UiStatusKind.warn,
          'Photo permission is missing.',
          actionHint: 'Grant media permission to view and backup photos.',
          notifyNow: false,
        );
        notifyListeners();
        return;
      }

      final List<AssetPathEntity> paths = await _loadAlbumPaths();
      debugPrint('[gallery] albums=${paths.length}');
      _albums = paths;
      if (paths.isEmpty) {
        _galleryLoadState = GalleryLoadState.ready;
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

      _activeAlbum = albumToUse;
      _assetPage = 0;
      _hasMoreAssets = true;
      _assets = <AssetEntity>[];
      _idToStatus = <String, JobStatus>{};
      notifyListeners();

      await loadMoreAssets();
      if (_assets.isEmpty) {
        await _fallbackLoadFromAnyNonEmptyAlbum(paths);
      }
      await _prefetchInitialTimeline();
      _galleryLoadState = GalleryLoadState.ready;
      notifyListeners();
    } catch (error) {
      _galleryLoadState = GalleryLoadState.error;
      _setUiStatus(UiStatusKind.error, '$error', notifyNow: false);
      notifyListeners();
    }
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

  Future<List<AssetPathEntity>> _loadAlbumPaths() async {
    final List<AssetPathEntity> common = await PhotoManager.getAssetPathList(
      type: RequestType.common,
      hasAll: true,
    );
    if (common.isNotEmpty) {
      return common;
    }

    final List<AssetPathEntity> images = await PhotoManager.getAssetPathList(
      type: RequestType.image,
      hasAll: true,
    );
    final List<AssetPathEntity> videos = await PhotoManager.getAssetPathList(
      type: RequestType.video,
      hasAll: true,
    );
    final Map<String, AssetPathEntity> byId = <String, AssetPathEntity>{};
    for (final AssetPathEntity album in <AssetPathEntity>[...images, ...videos]) {
      byId[album.id] = album;
    }
    return byId.values.toList(growable: false);
  }

  Future<void> _fallbackLoadFromAnyNonEmptyAlbum(List<AssetPathEntity> paths) async {
    for (final AssetPathEntity album in paths) {
      final List<AssetEntity> probe = await album.getAssetListPaged(page: 0, size: 1);
      if (probe.isEmpty) {
        continue;
      }
      _activeAlbum = album;
      _assetPage = 0;
      _hasMoreAssets = true;
      _assets = <AssetEntity>[];
      await loadMoreAssets();
      if (_assets.isNotEmpty) {
        _setUiStatus(
          UiStatusKind.info,
          'Showing media from ${album.name}',
          notifyNow: false,
        );
        notifyListeners();
        return;
      }
    }
  }

  Future<void> _prefetchInitialTimeline() async {
    int prefetchPages = 0;
    while (_hasMoreAssets &&
        _assets.length < _initialLocalAssetTarget &&
        prefetchPages < _maxInitialPrefetchPages) {
      prefetchPages += 1;
      await loadMoreAssets();
    }
  }

  void setSelectedAlbum(AssetPathEntity? album) {
    _selectedAlbum = album;
    unawaited(fetchAssets());
  }

  Future<void> requestMediaPermissionFromUser() async {
    await fetchAssets(userInitiatedPermissionRequest: true);
  }

  Future<void> openMediaPermissionSettings() async {
    await _services.mediaPermissionService.openAppSettings();
  }

  Future<void> openLimitedSelectionPicker() async {
    await _services.mediaPermissionService.openLimitedSelectionPicker();
    await fetchAssets();
  }

  Future<void> retryGalleryLoad() async {
    await fetchAssets();
  }

  void setSortNewestFirst(bool value) {
    _sortNewestFirst = value;
    _sortAssets();
    notifyListeners();
  }

  Future<Uint8List?> loadCloudPreview(TelegramSavedMessageDocument doc) {
    final String key = '${doc.remoteChatId}:${doc.remoteMessageId}';
    final bool cacheHit = _cloudPreviewFutures.containsKey(key);
    debugPrint('[preview] cloud key=$key cacheHit=$cacheHit');
    return _cloudPreviewFutures.putIfAbsent(
      key,
      () async {
        try {
          final Uint8List? bytes = await _services.cloudRepository.fetchPreview(
            doc,
          );
          if (bytes == null || bytes.isEmpty) {
            debugPrint('[preview] cloud key=$key empty');
            _cloudPreviewFutures.remove(key);
          } else {
            debugPrint('[preview] cloud key=$key bytes=${bytes.length}');
          }
          return bytes;
        } catch (_) {
          debugPrint('[preview] cloud key=$key failed');
          _cloudPreviewFutures.remove(key);
          rethrow;
        }
      },
    );
  }

  Future<void> downloadCloudItem(TelegramSavedMessageDocument doc) async {
    try {
      final String downloadedPath = await _services.telegramGateway
          .downloadSavedMessageDocument(
            chatId: doc.remoteChatId,
            messageId: doc.remoteMessageId,
            fileNameHint: doc.fileName,
          );
      _setUiStatus(
        UiStatusKind.success,
        'Downloaded to $downloadedPath',
        notifyNow: false,
      );
      notifyListeners();
    } catch (error) {
      _setUiStatus(UiStatusKind.error, '$error', notifyNow: false);
      notifyListeners();
    }
  }

  Future<void> deleteItem(BackupItem item, DeleteScope scope) async {
    await deleteItems(<BackupItem>[item], scope);
  }

  Future<void> deleteItems(List<BackupItem> items, DeleteScope scope) async {
    if (items.isEmpty) {
      return;
    }
    int localDeleted = 0;
    int cloudDeleted = 0;
    try {
      for (final BackupItem item in items) {
        if (scope == DeleteScope.localOnly || scope == DeleteScope.both) {
          final bool deletedLocal = await _deleteLocalSide(item);
          if (deletedLocal) {
            localDeleted += 1;
          }
        }
        if (scope == DeleteScope.cloudOnly || scope == DeleteScope.both) {
          final bool deletedCloud = await _deleteCloudSide(item);
          if (deletedCloud) {
            cloudDeleted += 1;
          }
        }
      }

      if (localDeleted == 0 && cloudDeleted == 0) {
        _setUiStatus(
          UiStatusKind.warn,
          'Nothing deleted. Selected items are missing on selected target.',
          notifyNow: false,
        );
      } else {
        final List<String> parts = <String>[];
        if (localDeleted > 0) {
          parts.add('local $localDeleted');
        }
        if (cloudDeleted > 0) {
          parts.add('cloud $cloudDeleted');
        }
        _setUiStatus(
          UiStatusKind.success,
          'Deleted ${parts.join(', ')}.',
          notifyNow: false,
        );
      }
      await fetchAssets();
    } catch (error) {
      _setUiStatus(UiStatusKind.error, 'Delete failed: $error', notifyNow: false);
      notifyListeners();
    }
  }

  Future<void> uploadSingleItem(BackupCandidate candidate) async {
    try {
      final int enqueued = await _services.uploadQueue.enqueueSingle(candidate);
      if (enqueued > 0) {
        await _services.syncOrchestrator.processQueue(ignoreConstraints: true);
      }
      _setUiStatus(
        UiStatusKind.info,
        enqueued > 0 ? 'Item queued for backup.' : 'Item already in queue.',
        notifyNow: false,
      );
      notifyListeners();
    } catch (error) {
      _setUiStatus(UiStatusKind.error, '$error', notifyNow: false);
      notifyListeners();
    }
  }

  Future<void> openSystemBatteryOptimizationSettings() async {
    try {
      await PhotoManager.openSetting();
    } catch (_) {}
  }

  Future<void> dismissConstraintPrompt() async {
    _constraintPromptDismissed = true;
    notifyListeners();
  }

  Future<void> disableRequireChargingPolicy() async {
    final BackupSettings next = _settings.copyWith(requireCharging: false);
    _settings = next;
    await _services.settingsPolicyRepository.save(next);
    _constraintPromptDismissed = false;
    unawaited(maybeRunAutoSmartSync(force: true));
    notifyListeners();
  }

  Future<void> _initializeMediaChangeWatch() async {
    await _services.mediaIndexService.initialize();
    _mediaChangeSubscription?.cancel();
    _mediaChangeSubscription = _services.mediaIndexService.watchChanges().listen((_) {
      _mediaChangeDebounce?.cancel();
      _mediaChangeDebounce = Timer(const Duration(seconds: 6), () {
        unawaited(_handleMediaLibraryChanged());
      });
    });
  }

  Future<void> _handleMediaLibraryChanged() async {
    if (!_authState.isAuthorized || !_settings.autoBackupEnabled) {
      return;
    }
    try {
      await _runDeltaAutoBackup(allowDeepFallback: true);
    } catch (_) {}
  }

  Future<void> _runDeltaAutoBackup({required bool allowDeepFallback}) async {
    if (!_authState.isAuthorized || !_settings.autoBackupEnabled) {
      return;
    }

    final DateTime now = DateTime.now();
    final MediaPermissionSnapshot permission = await _services
        .mediaPermissionService
        .getCurrent(probeSelection: true);
    if (!permission.hasAccess) {
      debugPrint('[media-scan] skipped no-access permission=$permission');
      return;
    }
    final List<LocalMediaRef> quickDelta = await _services.mediaIndexService
        .scanDelta(
          cursor: _mediaCursor,
          policy: _settings,
          permission: permission,
          deepScan: false,
          recentLookback: const Duration(days: 30),
          quickPageLimit: 8,
          deepPageLimit: 48,
        );

    bool deepRan = false;
    List<LocalMediaRef> delta = quickDelta;
    if (allowDeepFallback &&
        delta.isEmpty &&
        _mediaCursor.shouldRunDeepScan(now: now, interval: _deepScanInterval)) {
      deepRan = true;
      delta = await _services.mediaIndexService.scanDelta(
        cursor: _mediaCursor,
        policy: _settings,
        permission: permission,
        deepScan: true,
        recentLookback: const Duration(days: 30),
        quickPageLimit: 8,
        deepPageLimit: 48,
      );
    }

    final List<BackupCandidate> candidates = await _buildCandidatesFromDelta(delta);
    int queued = 0;
    if (candidates.isNotEmpty) {
      queued = await _services.uploadQueue.enqueue(candidates);
      if (queued > 0) {
        await _services.syncOrchestrator.processQueue(ignoreConstraints: false);
      }
    }

    if (delta.isNotEmpty) {
      _mediaCursor = _mediaCursor.withSeen(
        delta.map((LocalMediaRef ref) => ref.localId).toList(growable: false),
        scannedAt: now,
      );
    }
    if (deepRan) {
      _mediaCursor = _mediaCursor.markDeepScan(now);
    }
    if (delta.isNotEmpty || deepRan) {
      await _services.settingsStore.saveMediaCursor(_mediaCursor.toJsonString());
    }

    if (queued > 0) {
      _setUiStatus(
        UiStatusKind.info,
        'Auto scan: quick ${quickDelta.length}, deep ${deepRan ? delta.length : 0}, queued $queued.',
        notifyNow: false,
      );
      await _services.uploadQueue.initialize();
      await fetchAssets();
      await refreshRestorePrompt();
      return;
    }
    if (deepRan && delta.isNotEmpty) {
      _setUiStatus(
        UiStatusKind.info,
        'Auto scan: quick 0, deep ${delta.length} found.',
        notifyNow: false,
      );
      notifyListeners();
    }
  }

  Future<List<BackupCandidate>> _buildCandidatesFromDelta(
    List<LocalMediaRef> delta,
  ) async {
    final List<BackupCandidate> candidates = <BackupCandidate>[];
    for (final LocalMediaRef ref in delta) {
      final File? file = await ref.asset.file;
      if (file == null || !file.existsSync()) {
        continue;
      }
      final String sha = await _sha256File(file);
      candidates.add(
        BackupCandidate(
          localId: ref.localId,
          uri: file.path,
          mediaType: ref.mediaType,
          sizeBytes: await file.length(),
          createdAt: ref.createdAt,
          sha256: sha,
        ),
      );
    }
    return candidates;
  }

  Future<void> refreshRestorePrompt() async {
    bool available = false;
    if (_authState.isAuthorized) {
      if (_jobState.jobs.isEmpty) {
        try {
          final List<TelegramSavedMessageDocument> remote = await _services
              .telegramGateway
              .listSavedMessageDocuments(limit: 1);
          available = remote.isNotEmpty;
        } catch (_) {
          available = false;
        }
      }
    }

    _restorePromptAvailable = available;
    if (!available) {
      _restorePromptDismissed = false;
    }
    notifyListeners();
  }

  void dismissRestorePrompt() {
    _restorePromptDismissed = true;
    notifyListeners();
  }

  Future<void> runRestoreNow() async {
    _restorePromptDismissed = true;
    notifyListeners();
    await maybeRunAutoSmartSync(force: true, userInitiated: true);
  }

  Future<bool> _deleteLocalSide(BackupItem item) async {
    final LocalMediaRef? local = item.local;
    if (local == null) {
      return false;
    }

    bool deleted = false;
    try {
      final dynamic result = await PhotoManager.editor.deleteWithIds(<String>[
        local.localId,
      ]);
      if (result is List<String>) {
        deleted = result.contains(local.localId);
      } else if (result is List) {
        deleted = result.map((dynamic e) => '$e').contains(local.localId);
      } else if (result is bool) {
        deleted = result;
      }
    } catch (_) {
      deleted = false;
    }

    if (deleted) {
      await _services.uploadQueue.deleteByLocalIds(<String>[local.localId]);
    }
    return deleted;
  }

  Future<bool> _deleteCloudSide(BackupItem item) async {
    final TelegramSavedMessageDocument? doc = await _resolveCloudDocument(item);
    if (doc == null) {
      return false;
    }
    await _services.cloudRepository.deleteItem(doc);
    return true;
  }

  Future<TelegramSavedMessageDocument?> _resolveCloudDocument(
    BackupItem item,
  ) async {
    if (item.cloud != null) {
      return item.cloud!.document;
    }
    final LocalMediaRef? local = item.local;
    if (local == null) {
      return null;
    }

    final Map<String, UploadJob> jobs = await _services.uploadQueue.getJobsByLocalIds(
      <String>[local.localId],
    );
    final UploadJob? job = jobs[local.localId];
    if (job == null ||
        job.remoteChatId == null ||
        job.remoteMessageId == null ||
        job.remoteChatId! <= 0 ||
        job.remoteMessageId! <= 0) {
      return null;
    }

    return TelegramSavedMessageDocument(
      remoteChatId: job.remoteChatId!,
      remoteMessageId: job.remoteMessageId!,
      fileName: item.id,
      sizeBytes: job.sizeBytes,
      mediaType: local.mediaType,
      createdAt: local.createdAt,
      fingerprint: null,
    );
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

  void _maybeUpdateLiveProgress(UploadJobState state) {
    final bool active = state.uploading > 0 || state.queued > 0;
    if (!active) {
      return;
    }

    _setUiStatus(
      UiStatusKind.info,
      'Uploading... ${state.succeeded} done, ${state.uploading} uploading, '
      '${state.queued} queued, ${state.failed} failed.',
      actionHint: state.failed > 0
          ? 'Failed items can be retried from Settings.'
          : null,
      notifyNow: false,
    );
  }

  void _onSmartSyncProgress(SmartSyncProgressEvent event) {
    final SyncPhase phase = switch (event.phase) {
      SmartSyncProgressPhase.scanning => SyncPhase.scanning,
      SmartSyncProgressPhase.uploading => SyncPhase.uploading,
      SmartSyncProgressPhase.deferred => SyncPhase.deferred,
      SmartSyncProgressPhase.done => SyncPhase.done,
    };

    _syncProgress = SyncProgress(
      phase: phase,
      scanned: event.scanned,
      scanTarget: event.scanTarget,
      uploaded: event.uploadProcessed,
      uploadTarget: event.uploadTarget,
    );
    notifyListeners();
  }

  Future<int> _estimateScanTarget() async {
    try {
      AssetPathEntity? album = _activeAlbum;
      if (album == null && _albums.isNotEmpty) {
        album = _albums.firstWhere(
          (AssetPathEntity p) => p.isAll,
          orElse: () => _albums.first,
        );
      }
      if (album == null) {
        return 0;
      }
      final int count = await album.assetCountAsync;
      return count < 0 ? 0 : count;
    } catch (_) {
      return 0;
    }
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
    final Map<String, JobStatus> statuses = await _services.uploadQueue
        .getStatusesForLocalIds(ids);
    if (generation != _statusRefreshGeneration) {
      return;
    }
    if (!mapEquals(_idToStatus, statuses)) {
      _idToStatus = statuses;
      notifyListeners();
    }
  }

  void _scheduleVisibleStatusRefresh() {
    _statusRefreshDebounce?.cancel();
    _statusRefreshDebounce = Timer(const Duration(milliseconds: 250), () {
      unawaited(_refreshVisibleStatuses());
    });
  }

  void _sortAssets() {
    _assets.sort(
      (AssetEntity a, AssetEntity b) => _sortNewestFirst
          ? b.createDateTime.compareTo(a.createDateTime)
          : a.createDateTime.compareTo(b.createDateTime),
    );
  }

  String _formatTime(DateTime time) {
    final String hh = time.hour.toString().padLeft(2, '0');
    final String mm = time.minute.toString().padLeft(2, '0');
    return '$hh:$mm';
  }

  Future<String> _sha256File(File file) async {
    final Digest digest = await sha256.bind(file.openRead()).first;
    return digest.toString();
  }

  void _log(String _) {}

  @override
  void dispose() {
    _statusRefreshDebounce?.cancel();
    _mediaChangeDebounce?.cancel();
    _mediaChangeSubscription?.cancel();
    _jobsSubscription?.cancel();
    super.dispose();
  }
}
