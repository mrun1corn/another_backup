enum SmartWorkflowState {
  idle,
  syncing,
  healthy,
  deferredConstraints,
  error,
  authRequired,
}

enum SyncPhase { idle, scanning, uploading, finalizing, done, deferred, error }

class SyncProgress {
  const SyncProgress({
    required this.phase,
    this.scanned = 0,
    this.scanTarget = 0,
    this.uploaded = 0,
    this.uploadTarget = 0,
  });

  final SyncPhase phase;
  final int scanned;
  final int scanTarget;
  final int uploaded;
  final int uploadTarget;

  double get fraction {
    if (phase == SyncPhase.done) {
      return 1;
    }
    final double scanFraction = scanTarget > 0
        ? (scanned / scanTarget).clamp(0, 1)
        : (phase.index >= SyncPhase.uploading.index ? 1 : 0);
    final double uploadFraction = uploadTarget > 0
        ? (uploaded / uploadTarget).clamp(0, 1)
        : (phase.index >= SyncPhase.done.index ? 1 : 0);
    final double value = (scanFraction * 0.4) + (uploadFraction * 0.6);
    return value.clamp(0, 1);
  }

  bool get indeterminate => phase == SyncPhase.scanning && scanTarget == 0;

  String get label {
    switch (phase) {
      case SyncPhase.scanning:
        if (scanTarget > 0) {
          return 'Scanning $scanned/$scanTarget';
        }
        return 'Scanning local media...';
      case SyncPhase.uploading:
        if (uploadTarget > 0) {
          return 'Uploading $uploaded/$uploadTarget';
        }
        return 'Uploading...';
      case SyncPhase.finalizing:
        return 'Finalizing...';
      case SyncPhase.done:
        return 'Completed';
      case SyncPhase.deferred:
        return 'Deferred by constraints';
      case SyncPhase.error:
        return 'Sync error';
      case SyncPhase.idle:
        return 'Idle';
    }
  }
}

class ConstraintHint {
  const ConstraintHint({
    required this.requiresCharging,
    required this.requiresWifi,
    required this.isCharging,
    required this.onWifi,
  });

  final bool requiresCharging;
  final bool requiresWifi;
  final bool isCharging;
  final bool onWifi;
}
