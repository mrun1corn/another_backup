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

  Stream<SyncState> watchState() => _state.stream;

  Future<SyncResult> run({
    required SyncTrigger trigger,
    bool userInitiated = false,
    int maxLocalAssets = 2000,
  }) async {
    if (_inFlight != null) {
      await _inFlight;
      return const SyncResult(
        success: true,
        stats: SyncStats(scanned: 0, enqueued: 0, uploaded: 0, failed: 0),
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
      );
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
      return SyncResult(success: true, stats: stats);
    } catch (error) {
      const SyncStats empty = SyncStats(
        scanned: 0,
        enqueued: 0,
        uploaded: 0,
        failed: 0,
      );
      _state.add(
        SyncState(
          running: false,
          trigger: trigger,
          stats: empty,
          constraintState: ConstraintState.ready,
          message: 'Sync failed',
        ),
      );
      return SyncResult(success: false, stats: empty, error: error);
    } finally {
      if (!lock.isCompleted) {
        lock.complete();
      }
      _inFlight = null;
    }
  }

  Future<void> dispose() async {
    await _state.close();
  }
}
