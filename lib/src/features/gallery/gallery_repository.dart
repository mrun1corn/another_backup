import 'package:path/path.dart' as p;
import 'package:photo_manager/photo_manager.dart';

import '../../core/models/backup_item.dart';
import '../../domain/models.dart';

class GalleryRepository {
  const GalleryRepository();

  List<BackupItem> buildMergedTimeline({
    required List<AssetEntity> localAssets,
    required Map<String, JobStatus> statuses,
    required List<TelegramSavedMessageDocument> cloudOnlyDocuments,
    required bool newestFirst,
  }) {
    final List<BackupItem> items = <BackupItem>[];

    for (final AssetEntity asset in localAssets) {
      final MediaType mediaType =
          asset.type == AssetType.video ? MediaType.video : MediaType.photo;
      final JobStatus? status = statuses[asset.id];
      items.add(
        BackupItem.local(
          id: 'local:${asset.id}',
          createdAt: asset.createDateTime,
          mediaType: mediaType,
          backupState: _backupStateFromJob(status),
          local: LocalMediaRef(
            localId: asset.id,
            asset: asset,
            createdAt: asset.createDateTime,
            mediaType: mediaType,
          ),
        ),
      );
    }

    for (final TelegramSavedMessageDocument doc in cloudOnlyDocuments) {
      items.add(
        BackupItem.cloud(
          id: 'cloud:${doc.remoteChatId}:${doc.remoteMessageId}',
          createdAt: doc.createdAt,
          mediaType: doc.mediaType,
          cloud: CloudMediaRef(
            remoteChatId: doc.remoteChatId,
            remoteMessageId: doc.remoteMessageId,
            fileName: doc.fileName,
            sizeBytes: doc.sizeBytes,
            mediaType: doc.mediaType,
            createdAt: doc.createdAt,
            document: doc,
          ),
        ),
      );
    }

    items.sort((BackupItem a, BackupItem b) {
      final int cmp = b.createdAt.compareTo(a.createdAt);
      return newestFirst ? cmp : -cmp;
    });

    return items;
  }

  String displayTitle(BackupItem item) {
    if (item.origin == BackupItemOrigin.local) {
      return item.createdAt.toLocal().toString().split('.').first;
    }
    final String name = item.cloud?.fileName ?? '';
    if (name.trim().isNotEmpty) {
      return p.basename(name);
    }
    return item.createdAt.toLocal().toString().split('.').first;
  }

  BackupItemBackupState _backupStateFromJob(JobStatus? status) {
    if (status == JobStatus.succeeded) {
      return BackupItemBackupState.backedUp;
    }
    if (status == JobStatus.uploading) {
      return BackupItemBackupState.uploading;
    }
    if (status == JobStatus.queued) {
      return BackupItemBackupState.pending;
    }
    if (status == JobStatus.failed) {
      return BackupItemBackupState.failed;
    }
    if (status == JobStatus.paused) {
      return BackupItemBackupState.deferred;
    }
    return BackupItemBackupState.localOnly;
  }
}
