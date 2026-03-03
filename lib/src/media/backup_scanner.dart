import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:photo_manager/photo_manager.dart';

import '../domain/models.dart';
import '../features/media_permission/media_permission_service.dart';

class BackupPermissionException implements Exception {
  BackupPermissionException(this.message);

  final String message;

  @override
  String toString() => message;
}

abstract class BackupScanner {
  Stream<BackupCandidate> scanSince(
    DateTime since,
    BackupSettings settings, {
    bool includeHashes = true,
  });
}

class PhotoManagerBackupScanner implements BackupScanner {
  PhotoManagerBackupScanner(this._mediaPermissionService);

  final MediaPermissionService _mediaPermissionService;

  @override
  Stream<BackupCandidate> scanSince(
    DateTime since,
    BackupSettings settings, {
    bool includeHashes = true,
  }) async* {
    final snapshot = await _mediaPermissionService.getCurrent();
    if (!snapshot.hasAccess) {
      throw BackupPermissionException(
        'Photo library permission is required for backup.',
      );
    }

    final Set<String> selectedAlbumIds = settings.selectedBackupAlbumIds.toSet();
    if (selectedAlbumIds.isEmpty) {
      return;
    }

    final List<AssetPathEntity> paths = await PhotoManager.getAssetPathList(
      type: RequestType.common,
      hasAll: true,
    );
    final Map<String, AssetPathEntity> byId = <String, AssetPathEntity>{
      for (final AssetPathEntity p in paths) p.id: p,
    };
    final List<AssetPathEntity> pathsToScan = selectedAlbumIds
        .map((String id) => byId[id])
        .whereType<AssetPathEntity>()
        .toList(growable: false);
    if (pathsToScan.isEmpty) {
      return;
    }

    final Set<String> seenLocalIds = <String>{};

    for (final AssetPathEntity path in pathsToScan) {
      int page = 0;
      while (true) {
        final List<AssetEntity> assets = await path.getAssetListPaged(
          page: page,
          size: 200,
        );

        if (assets.isEmpty) {
          break;
        }

        bool foundAssetAtOrAfterCheckpoint = false;
        for (final AssetEntity asset in assets) {
          if (!seenLocalIds.add(asset.id)) {
            continue;
          }
          if (asset.createDateTime.isBefore(since)) {
            continue;
          }
          foundAssetAtOrAfterCheckpoint = true;

          final MediaType? mediaType = _resolveMediaType(asset, settings);
          if (mediaType == null) {
            continue;
          }

          final File? file = await asset.file;
          if (file == null) {
            continue;
          }

          final int sizeBytes = await file.length();
          final String checksum = includeHashes ? await _sha256File(file) : '';

          yield BackupCandidate(
            localId: asset.id,
            uri: file.path,
            mediaType: mediaType,
            sizeBytes: sizeBytes,
            createdAt: asset.createDateTime,
            sha256: checksum,
          );
        }

        // photo_manager returns paged assets in descending creation time.
        // Once a page contains nothing newer than the checkpoint, later pages
        // will be older and can be skipped.
        if (!foundAssetAtOrAfterCheckpoint) {
          break;
        }

        page += 1;
      }
    }
  }

  MediaType? _resolveMediaType(AssetEntity asset, BackupSettings settings) {
    if (asset.type == AssetType.image && settings.includePhotos) {
      return MediaType.photo;
    }
    if (asset.type == AssetType.video && settings.includeVideos) {
      return MediaType.video;
    }
    return null;
  }

  Future<String> _sha256File(File file) async {
    final Digest digest = await sha256.bind(file.openRead()).first;
    return digest.toString();
  }
}
