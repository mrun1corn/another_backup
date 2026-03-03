import 'background/background_tasks.dart';
import 'config.dart';
import 'features/auth/auth_controller.dart';
import 'features/auth/auth_repository.dart';
import 'features/backup_pipeline/sync_orchestrator.dart';
import 'features/cloud_gallery/cloud_repository.dart';
import 'features/gallery/gallery_repository.dart';
import 'features/media_index/media_index_service.dart';
import 'features/media_permission/media_permission_service.dart';
import 'features/settings_policy/settings_policy_repository.dart';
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
    required this.constraintChecker,
    required this.telegramGateway,
    required this.backgroundScheduler,
    required this.authRepository,
    required this.authController,
    required this.settingsPolicyRepository,
    required this.mediaIndexService,
    required this.mediaPermissionService,
    required this.cloudRepository,
    required this.galleryRepository,
    required this.syncOrchestrator,
  });

  final AppConfig config;
  final BackupSettingsStore settingsStore;
  final UploadQueue uploadQueue;
  final BackupCoordinator backupCoordinator;
  final DeviceConstraintChecker constraintChecker;
  final TelegramClientGateway telegramGateway;
  final BackgroundScheduler backgroundScheduler;
  final AuthRepository authRepository;
  final AuthController authController;
  final SettingsPolicyRepository settingsPolicyRepository;
  final MediaIndexService mediaIndexService;
  final MediaPermissionService mediaPermissionService;
  final CloudRepository cloudRepository;
  final GalleryRepository galleryRepository;
  final SyncOrchestrator syncOrchestrator;

  static Future<AppServices> create() async {
    final AppConfig config = AppConfig.fromEnvironment();
    final BackupSettingsStore settingsStore = BackupSettingsStore();
    final UploadQueue uploadQueue = UploadQueue(LocalDatabase());
    await uploadQueue.initialize();

    final TelegramClientGateway telegramGateway = config.useDemoTelegramGateway
        ? InMemoryTelegramGateway()
        : TdlibTelegramGateway(config, SecureStore());

    final DeviceConstraintChecker constraintChecker = DeviceConstraintChecker();
    final MediaPermissionService mediaPermissionService = MediaPermissionService();
    final BackupCoordinator backupCoordinator = BackupCoordinator(
      telegramGateway: telegramGateway,
      backupScanner: PhotoManagerBackupScanner(mediaPermissionService),
      uploadQueue: uploadQueue,
      settingsStore: settingsStore,
      constraintChecker: constraintChecker,
      mediaPermissionService: mediaPermissionService,
    );
    final AuthRepository authRepository = AuthRepository(telegramGateway);
    final AuthController authController = AuthController(authRepository);
    final SettingsPolicyRepository settingsPolicyRepository =
        SettingsPolicyRepository(settingsStore);
    final MediaIndexService mediaIndexService = MediaIndexService();
    final CloudRepository cloudRepository = CloudRepository(telegramGateway);
    const GalleryRepository galleryRepository = GalleryRepository();
    final SyncOrchestrator syncOrchestrator = SyncOrchestrator(
      backupCoordinator,
    );

    return AppServices._(
      config: config,
      settingsStore: settingsStore,
      uploadQueue: uploadQueue,
      backupCoordinator: backupCoordinator,
      constraintChecker: constraintChecker,
      telegramGateway: telegramGateway,
      backgroundScheduler: BackgroundScheduler(),
      authRepository: authRepository,
      authController: authController,
      settingsPolicyRepository: settingsPolicyRepository,
      mediaIndexService: mediaIndexService,
      mediaPermissionService: mediaPermissionService,
      cloudRepository: cloudRepository,
      galleryRepository: galleryRepository,
      syncOrchestrator: syncOrchestrator,
    );
  }

  Future<void> dispose() async {
    await syncOrchestrator.dispose();
    await mediaIndexService.dispose();
    await uploadQueue.dispose();
  }
}
