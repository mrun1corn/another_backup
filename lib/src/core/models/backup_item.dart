import 'package:photo_manager/photo_manager.dart';

import '../../domain/models.dart';

enum BackupItemOrigin { local, cloud }

enum BackupItemBackupState { localOnly, pending, uploading, backedUp, failed, deferred }

class LocalMediaRef {
  const LocalMediaRef({
    required this.localId,
    required this.asset,
    required this.createdAt,
    required this.mediaType,
  });

  final String localId;
  final AssetEntity asset;
  final DateTime createdAt;
  final MediaType mediaType;
}

class CloudMediaRef {
  const CloudMediaRef({
    required this.remoteChatId,
    required this.remoteMessageId,
    required this.fileName,
    required this.sizeBytes,
    required this.mediaType,
    required this.createdAt,
    required this.document,
  });

  final int remoteChatId;
  final int remoteMessageId;
  final String fileName;
  final int sizeBytes;
  final MediaType mediaType;
  final DateTime createdAt;
  final TelegramSavedMessageDocument document;
}

class BackupItem {
  const BackupItem._({
    required this.id,
    required this.origin,
    required this.createdAt,
    required this.mediaType,
    required this.backupState,
    this.local,
    this.cloud,
  });

  factory BackupItem.local({
    required String id,
    required DateTime createdAt,
    required MediaType mediaType,
    required BackupItemBackupState backupState,
    required LocalMediaRef local,
  }) {
    return BackupItem._(
      id: id,
      origin: BackupItemOrigin.local,
      createdAt: createdAt,
      mediaType: mediaType,
      backupState: backupState,
      local: local,
    );
  }

  factory BackupItem.cloud({
    required String id,
    required DateTime createdAt,
    required MediaType mediaType,
    required CloudMediaRef cloud,
  }) {
    return BackupItem._(
      id: id,
      origin: BackupItemOrigin.cloud,
      createdAt: createdAt,
      mediaType: mediaType,
      backupState: BackupItemBackupState.backedUp,
      cloud: cloud,
    );
  }

  final String id;
  final BackupItemOrigin origin;
  final DateTime createdAt;
  final MediaType mediaType;
  final BackupItemBackupState backupState;
  final LocalMediaRef? local;
  final CloudMediaRef? cloud;

  bool get isCloudOnly => origin == BackupItemOrigin.cloud;
  bool get isVideo => mediaType == MediaType.video;
}

class SyncStats {
  const SyncStats({
    required this.scanned,
    required this.enqueued,
    required this.uploaded,
    required this.failed,
  });

  final int scanned;
  final int enqueued;
  final int uploaded;
  final int failed;
}

enum ConstraintState { ready, waitingWifi, waitingCharging, waitingWifiAndCharging }

enum SyncTrigger { appResume, periodic, mediaChange, userInitiated }

class SyncState {
  const SyncState({
    required this.running,
    required this.trigger,
    required this.stats,
    required this.constraintState,
    this.message,
  });

  final bool running;
  final SyncTrigger trigger;
  final SyncStats stats;
  final ConstraintState constraintState;
  final String? message;
}
