import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:photo_manager/photo_manager.dart';

import '../domain/models.dart';

class BackupPermissionException implements Exception {
  BackupPermissionException(this.message);

  final String message;

  @override
  String toString() => message;
}

abstract class BackupScanner {
  Stream<BackupCandidate> scanSince(DateTime since, BackupSettings settings);
}

class PhotoManagerBackupScanner implements BackupScanner {
  @override
  Stream<BackupCandidate> scanSince(
    DateTime since,
    BackupSettings settings,
  ) async* {
    final PermissionState permissionState =
        await PhotoManager.requestPermissionExtend();

    if (!permissionState.isAuth) {
      throw BackupPermissionException(
        'Photo library permission is required for backup.',
      );
    }

    final List<AssetPathEntity> paths = await PhotoManager.getAssetPathList(
      type: RequestType.common,
      hasAll: true,
    );

    for (final AssetPathEntity path in paths) {
      int page = 0;
      while (true) {
        final List<AssetEntity> assets = await path.getAssetListPaged(
          page: page,
          size: 200,
        );

        if (assets.isEmpty) {
          break;
        }

        for (final AssetEntity asset in assets) {
          if (asset.createDateTime.isBefore(since)) {
            continue;
          }

          final MediaType? mediaType = _resolveMediaType(asset, settings);
          if (mediaType == null) {
            continue;
          }

          final File? file = await asset.file;
          if (file == null) {
            continue;
          }

          final int sizeBytes = await file.length();
          final String checksum = await _sha256File(file);

          yield BackupCandidate(
            localId: asset.id,
            uri: file.path,
            mediaType: mediaType,
            sizeBytes: sizeBytes,
            createdAt: asset.createDateTime,
            sha256: checksum,
          );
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
