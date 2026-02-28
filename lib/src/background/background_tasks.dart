import 'package:flutter/widgets.dart';
import 'package:workmanager/workmanager.dart';

import '../bootstrap.dart';

const String periodicBackupTaskName = 'periodicTelegramBackup';
const String periodicBackupUniqueName = 'periodicTelegramBackupUnique';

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
      // Scan for new media first
      await services.backupCoordinator.scanAndEnqueue();
      // Then process a larger chunk of the queue
      await services.backupCoordinator.processQueue(maxJobs: 10);
      await services.dispose();
      return true;
    } catch (_) {
      return false;
    }
  });
}
