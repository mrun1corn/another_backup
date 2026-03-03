import 'package:flutter/widgets.dart';
import 'package:workmanager/workmanager.dart';

import '../bootstrap.dart';
import '../core/models/backup_item.dart';

const String periodicBackupTaskName = 'periodicTelegramBackup';
const String periodicBackupUniqueName = 'periodicTelegramBackupUnique';
const int backgroundProcessBatchSize = 24;
const Duration backgroundRuntimeBudget = Duration(seconds: 60);

enum BackgroundDrainDecision { continueLoop, emptyQueue, constraints, budget }

class BackgroundScheduler {
  Future<void> initialize() async {
    await Workmanager().initialize(callbackDispatcher);
  }

  Future<void> schedulePeriodicTask() async {
    await Workmanager().registerPeriodicTask(
      periodicBackupUniqueName,
      periodicBackupTaskName,
      frequency: const Duration(minutes: 15),
      existingWorkPolicy: ExistingPeriodicWorkPolicy.keep,
      constraints: Constraints(
        networkType: NetworkType.connected,
        requiresBatteryNotLow: true,
      ),
      backoffPolicy: BackoffPolicy.exponential,
      backoffPolicyDelay: const Duration(minutes: 1),
      tag: 'telegram-backup',
    );
  }

  Future<void> cancelPeriodicTask() async {
    await Workmanager().cancelByUniqueName(periodicBackupUniqueName);
  }

  Future<void> runNow() async {
    await Workmanager().registerOneOffTask(
      'manual-${DateTime.now().millisecondsSinceEpoch}',
      periodicBackupTaskName,
      constraints: Constraints(networkType: NetworkType.connected),
      backoffPolicy: BackoffPolicy.exponential,
      backoffPolicyDelay: const Duration(minutes: 1),
      tag: 'telegram-backup-manual',
    );
  }
}

@pragma('vm:entry-point')
void callbackDispatcher() {
  Workmanager().executeTask((
    String taskName,
    Map<String, dynamic>? inputData,
  ) async {
    WidgetsFlutterBinding.ensureInitialized();

    if (taskName != periodicBackupTaskName &&
        taskName != Workmanager.iOSBackgroundTask) {
      return true;
    }

    try {
      final AppServices services = await AppServices.create();
      final DateTime startedAt = DateTime.now();

      final sync = await services.syncOrchestrator.runSmartSync(
        trigger: SyncTrigger.periodic,
        uploadBatchSize: backgroundProcessBatchSize,
        maxUploadLoops: 6,
      );
      debugPrint(
        '[bg] smartSync local=${sync.localScanned} matched=${sync.matchedBackedUp} queued=${sync.missingLocalQueued} uploaded=${sync.uploadSucceeded}/${sync.uploadProcessed} deferred=${sync.constraintsDeferred}',
      );
      debugPrint(
        '[bg] done elapsedMs=${DateTime.now().difference(startedAt).inMilliseconds}',
      );
      await services.dispose();
      return true;
    } catch (_) {
      return false;
    }
  });
}

BackgroundDrainDecision decideBackgroundDrain({
  required bool pausedForConstraints,
  required int processed,
  required Duration elapsed,
  required Duration budget,
}) {
  if (pausedForConstraints) {
    return BackgroundDrainDecision.constraints;
  }
  if (elapsed >= budget) {
    return BackgroundDrainDecision.budget;
  }
  if (processed == 0) {
    return BackgroundDrainDecision.emptyQueue;
  }
  return BackgroundDrainDecision.continueLoop;
}
