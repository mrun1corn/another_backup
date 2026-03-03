import 'dart:async';

import '../../core/models/backup_item.dart';
import '../../domain/models.dart';
import '../../services/backup_coordinator.dart';

class SyncResult {
  const SyncResult({required this.success, required this.stats, this.error});

  final bool success;
  final SyncStats stats;
  final Object? error;
}

class SyncOrchestrator {
  SyncOrchestrator(this._coordinator);

  final BackupCoordinator _coordinator;
  final StreamController<SyncState> _state =
      StreamController<SyncState>.broadcast();

  Future<void>? _inFlight;
  SmartSyncResult? _lastSmartSyncResult;

  Stream<SyncState> watchState() => _state.stream;

  Future<SyncResult> run({
    required SyncTrigger trigger,
    bool userInitiated = false,
    int maxLocalAssets = 2000,
  }) async {
    try {
      final SmartSyncResult result = await runSmartSync(
        trigger: trigger,
        userInitiated: userInitiated,
        maxLocalAssets: maxLocalAssets,
      );
      final SyncStats stats = SyncStats(
        scanned: result.localScanned,
        enqueued: result.missingLocalQueued,
        uploaded: result.uploadSucceeded,
        failed: result.uploadFailed,
      );
      return SyncResult(success: true, stats: stats);
    } catch (error) {
      const SyncStats empty = SyncStats(
        scanned: 0,
        enqueued: 0,
        uploaded: 0,
        failed: 0,
      );
      return SyncResult(success: false, stats: empty, error: error);
    }
  }

  Future<SmartSyncResult> runSmartSync({
    required SyncTrigger trigger,
    bool userInitiated = false,
    int maxLocalAssets = 2000,
    int uploadBatchSize = 50,
    int maxUploadLoops = 20,
    int scanTargetHint = 0,
    void Function(SmartSyncProgressEvent event)? onProgress,
  }) async {
    if (_inFlight != null) {
      await _inFlight;
      final SmartSyncResult? existing = _lastSmartSyncResult;
      if (existing != null) {
        return existing;
      }
      return SmartSyncResult(
        localScanned: 0,
        matchedBackedUp: 0,
        missingLocalQueued: 0,
        uploadProcessed: 0,
        uploadSucceeded: 0,
        uploadFailed: 0,
        cloudOnlyCount: 0,
        collisions: 0,
        constraintsDeferred: false,
        finishedAt: DateTime.now(),
        cloudOnlyDocuments: const <TelegramSavedMessageDocument>[],
      );
    }

    final Completer<void> lock = Completer<void>();
    _inFlight = lock.future;

    _state.add(
      SyncState(
        running: true,
        trigger: trigger,
        stats: const SyncStats(scanned: 0, enqueued: 0, uploaded: 0, failed: 0),
        constraintState: ConstraintState.ready,
        message: userInitiated ? 'Manual sync started' : 'Sync started',
      ),
    );

    try {
      final SmartSyncResult result = await _coordinator.smartSync(
        maxLocalAssets: maxLocalAssets,
        uploadBatchSize: uploadBatchSize,
        maxUploadLoops: maxUploadLoops,
        scanTargetHint: scanTargetHint,
        onProgress: onProgress,
      );
      _lastSmartSyncResult = result;
      final SyncStats stats = SyncStats(
        scanned: result.localScanned,
        enqueued: result.missingLocalQueued,
        uploaded: result.uploadSucceeded,
        failed: result.uploadFailed,
      );
      _state.add(
        SyncState(
          running: false,
          trigger: trigger,
          stats: stats,
          constraintState: result.constraintsDeferred
              ? ConstraintState.waitingWifiAndCharging
              : ConstraintState.ready,
          message: 'Sync finished',
        ),
      );
      return result;
    } catch (error) {
      const SyncStats stats = SyncStats(
        scanned: 0,
        enqueued: 0,
        uploaded: 0,
        failed: 0,
      );
      _state.add(
        SyncState(
          running: false,
          trigger: trigger,
          stats: stats,
          constraintState: ConstraintState.ready,
          message: 'Sync failed',
        ),
      );
      rethrow;
    } finally {
      if (!lock.isCompleted) {
        lock.complete();
      }
      _inFlight = null;
    }
  }

  Future<ProcessQueueResult> processQueue({
    required bool ignoreConstraints,
  }) {
    return _coordinator.processQueue(ignoreConstraints: ignoreConstraints);
  }

  Future<void> dispose() async {
    await _state.close();
  }
}
