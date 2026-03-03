import 'package:flutter/foundation.dart';
import 'package:photo_manager/photo_manager.dart';

import 'media_permission_models.dart';

class MediaPermissionService {
  DateTime? _grantedAt;

  Future<MediaPermissionSnapshot> getCurrent({bool probeSelection = true}) async {
    PermissionState state = PermissionState.denied;
    try {
      state = await PhotoManager.getPermissionState(
        requestOption: const PermissionRequestOption(),
      );
    } catch (_) {
      state = PermissionState.denied;
    }

    final int probeCount = probeSelection && state == PermissionState.limited
        ? await _probeSelectedAssetCount()
        : 0;

    final MediaAccessLevel level = _mapLevel(state, probeCount);
    if (level == MediaAccessLevel.full ||
        level == MediaAccessLevel.limitedWithSelection) {
      _grantedAt ??= DateTime.now();
    }

    final MediaPermissionSnapshot snapshot = MediaPermissionSnapshot(
      level: level,
      hasAccess: level == MediaAccessLevel.full ||
          level == MediaAccessLevel.limitedWithSelection,
      isLimited: level == MediaAccessLevel.limitedWithSelection ||
          level == MediaAccessLevel.limitedEmpty,
      selectedAssetProbeCount: probeCount,
      grantedAt: _grantedAt,
    );

    if (kDebugMode) {
      debugPrint('[permission] current=$snapshot raw=$state');
    }
    return snapshot;
  }

  Future<MediaPermissionSnapshot> requestFromUser() async {
    try {
      await PhotoManager.requestPermissionExtend();
    } catch (_) {
      // Request errors are normalized by getCurrent below.
    }
    final MediaPermissionSnapshot snapshot = await getCurrent(probeSelection: true);
    if (kDebugMode) {
      debugPrint('[permission] requestFromUser=$snapshot');
    }
    return snapshot;
  }

  Future<void> openAppSettings() async {
    try {
      await PhotoManager.openSetting();
    } catch (_) {}
  }

  Future<void> openLimitedSelectionPicker() async {
    try {
      await PhotoManager.presentLimited(type: RequestType.common);
      return;
    } catch (_) {
      // Android often does not support presentLimited; fallback below.
    }
    await openAppSettings();
  }

  Future<int> _probeSelectedAssetCount() async {
    try {
      final List<AssetPathEntity> common = await PhotoManager.getAssetPathList(
        type: RequestType.common,
        hasAll: true,
      );
      final List<AssetPathEntity> paths = common.isNotEmpty
          ? common
          : await _loadFallbackPaths();
      if (paths.isEmpty) {
        return 0;
      }
      AssetPathEntity target = paths.first;
      for (final AssetPathEntity path in paths) {
        if (path.isAll) {
          target = path;
          break;
        }
      }
      final List<AssetEntity> first = await target.getAssetListPaged(page: 0, size: 1);
      return first.length;
    } catch (_) {
      return 0;
    }
  }

  Future<List<AssetPathEntity>> _loadFallbackPaths() async {
    final List<AssetPathEntity> images = await PhotoManager.getAssetPathList(
      type: RequestType.image,
      hasAll: true,
    );
    final List<AssetPathEntity> videos = await PhotoManager.getAssetPathList(
      type: RequestType.video,
      hasAll: true,
    );
    final Map<String, AssetPathEntity> byId = <String, AssetPathEntity>{};
    for (final AssetPathEntity album in <AssetPathEntity>[...images, ...videos]) {
      byId[album.id] = album;
    }
    return byId.values.toList(growable: false);
  }

  MediaAccessLevel _mapLevel(PermissionState state, int probeCount) {
    switch (state) {
      case PermissionState.authorized:
        return MediaAccessLevel.full;
      case PermissionState.limited:
        return probeCount > 0
            ? MediaAccessLevel.limitedWithSelection
            : MediaAccessLevel.limitedEmpty;
      case PermissionState.restricted:
        return MediaAccessLevel.permanentlyDenied;
      case PermissionState.notDetermined:
      case PermissionState.denied:
        return MediaAccessLevel.denied;
    }
  }
}
