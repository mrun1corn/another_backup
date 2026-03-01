import 'package:flutter/widgets.dart';
import 'package:workmanager/workmanager.dart';

import '../bootstrap.dart';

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

      final scan = await services.backupCoordinator.scanAndEnqueue();
      debugPrint(
        '[bg] scanned=${scan.scanned} enqueued=${scan.enqueued} maxCreatedAt=${scan.maxScannedCreatedAt?.toIso8601String()}',
      );

      int loops = 0;
      int totalProcessed = 0;
      int totalSucceeded = 0;
      int totalFailed = 0;
      BackgroundDrainDecision decision = BackgroundDrainDecision.continueLoop;

      while (true) {
        final Duration elapsed = DateTime.now().difference(startedAt);
        if (elapsed >= backgroundRuntimeBudget) {
          decision = BackgroundDrainDecision.budget;
          break;
        }
        loops += 1;
        final result = await services.backupCoordinator.processQueue(
          maxJobs: backgroundProcessBatchSize,
        );
        totalProcessed += result.processed;
        totalSucceeded += result.succeeded;
        totalFailed += result.failed;
        debugPrint(
          '[bg] loop=$loops processed=${result.processed} succeeded=${result.succeeded} failed=${result.failed} paused=${result.pausedForConstraints}',
        );
        decision = decideBackgroundDrain(
          pausedForConstraints: result.pausedForConstraints,
          processed: result.processed,
          elapsed: DateTime.now().difference(startedAt),
          budget: backgroundRuntimeBudget,
        );
        if (decision != BackgroundDrainDecision.continueLoop) {
          break;
        }
      }
      debugPrint(
        '[bg] done loops=$loops processed=$totalProcessed succeeded=$totalSucceeded failed=$totalFailed stop=${decision.name} elapsedMs=${DateTime.now().difference(startedAt).inMilliseconds}',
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
