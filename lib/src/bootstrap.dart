import 'background/background_tasks.dart';
import 'config.dart';
import 'media/backup_scanner.dart';
import 'queue/local_database.dart';
import 'queue/upload_queue.dart';
import 'services/backup_coordinator.dart';
import 'services/constraint_checker.dart';
import 'storage/secure_store.dart';
import 'storage/settings_store.dart';
import 'telegram/telegram_gateway.dart';

class AppServices {
  AppServices._({
    required this.config,
    required this.settingsStore,
    required this.uploadQueue,
    required this.backupCoordinator,
    required this.telegramGateway,
    required this.backgroundScheduler,
  });

  final AppConfig config;
  final BackupSettingsStore settingsStore;
  final UploadQueue uploadQueue;
  final BackupCoordinator backupCoordinator;
  final TelegramClientGateway telegramGateway;
  final BackgroundScheduler backgroundScheduler;

  static Future<AppServices> create() async {
    final AppConfig config = AppConfig.fromEnvironment();
    final BackupSettingsStore settingsStore = BackupSettingsStore();
    final UploadQueue uploadQueue = UploadQueue(LocalDatabase());
    await uploadQueue.initialize();

    final TelegramClientGateway telegramGateway = config.useDemoTelegramGateway
        ? InMemoryTelegramGateway()
        : TdlibTelegramGateway(config, SecureStore());

    final BackupCoordinator backupCoordinator = BackupCoordinator(
      telegramGateway: telegramGateway,
      backupScanner: PhotoManagerBackupScanner(),
      uploadQueue: uploadQueue,
      settingsStore: settingsStore,
      constraintChecker: DeviceConstraintChecker(),
    );

    return AppServices._(
      config: config,
      settingsStore: settingsStore,
      uploadQueue: uploadQueue,
      backupCoordinator: backupCoordinator,
      telegramGateway: telegramGateway,
      backgroundScheduler: BackgroundScheduler(),
    );
  }

  Future<void> dispose() async {
    await uploadQueue.dispose();
  }
}
