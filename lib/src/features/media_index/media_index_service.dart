import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:photo_manager/photo_manager.dart';

import '../../core/models/backup_item.dart';
import '../../domain/models.dart';
import '../media_permission/media_permission_models.dart';

class MediaChangeEvent {
  const MediaChangeEvent({required this.changedAt, required this.rawEvent});

  final DateTime changedAt;
  final MethodCall rawEvent;
}

class MediaCursor {
  const MediaCursor({
    required this.lastScanAt,
    required this.lastDeepScanAt,
    required this.recentLocalIds,
    required this.schemaVersion,
  });

  static const int currentSchemaVersion = 1;

  factory MediaCursor.initial() {
    return const MediaCursor(
      lastScanAt: null,
      lastDeepScanAt: null,
      recentLocalIds: <String>[],
      schemaVersion: currentSchemaVersion,
    );
  }

  factory MediaCursor.fromJsonString(String? raw) {
    if (raw == null || raw.trim().isEmpty) {
      return MediaCursor.initial();
    }
    try {
      final Object? decoded = json.decode(raw);
      if (decoded is! Map<String, dynamic>) {
        return MediaCursor.initial();
      }
      final int? lastScanMs = decoded['lastScanMs'] as int?;
      final int? lastDeepScanMs = decoded['lastDeepScanMs'] as int?;
      final int version = decoded['v'] as int? ?? 1;
      final List<String> recent =
          ((decoded['recentLocalIds'] as List<dynamic>?) ?? <dynamic>[])
              .whereType<String>()
              .toList(growable: false);
      return MediaCursor(
        lastScanAt: lastScanMs == null
            ? null
            : DateTime.fromMillisecondsSinceEpoch(lastScanMs),
        lastDeepScanAt: lastDeepScanMs == null
            ? null
            : DateTime.fromMillisecondsSinceEpoch(lastDeepScanMs),
        recentLocalIds: recent,
        schemaVersion: version,
      );
    } catch (_) {
      return MediaCursor.initial();
    }
  }

  final DateTime? lastScanAt;
  final DateTime? lastDeepScanAt;
  final List<String> recentLocalIds;
  final int schemaVersion;

  String toJsonString() {
    return json.encode(<String, Object?>{
      'lastScanMs': lastScanAt?.millisecondsSinceEpoch,
      'lastDeepScanMs': lastDeepScanAt?.millisecondsSinceEpoch,
      'recentLocalIds': recentLocalIds,
      'v': schemaVersion,
    });
  }

  bool shouldRunDeepScan({
    required DateTime now,
    required Duration interval,
  }) {
    if (lastDeepScanAt == null) {
      return true;
    }
    return now.difference(lastDeepScanAt!) >= interval;
  }

  MediaCursor markDeepScan(DateTime at) {
    return MediaCursor(
      lastScanAt: lastScanAt,
      lastDeepScanAt: at,
      recentLocalIds: recentLocalIds,
      schemaVersion: schemaVersion,
    );
  }

  MediaCursor withSeen(
    List<String> localIds, {
    int maxRecentIds = 5000,
    DateTime? scannedAt,
  }) {
    final List<String> ordered = List<String>.from(recentLocalIds);
    final Set<String> seen = ordered.toSet();
    for (final String id in localIds) {
      if (seen.add(id)) {
        ordered.add(id);
      }
    }
    final int start = ordered.length > maxRecentIds
        ? ordered.length - maxRecentIds
        : 0;
    final List<String> compact = ordered.sublist(start);
    return MediaCursor(
      lastScanAt: scannedAt ?? DateTime.now(),
      lastDeepScanAt: lastDeepScanAt,
      recentLocalIds: compact,
      schemaVersion: schemaVersion,
    );
  }
}

class MediaIndexService {
  static const int _pageSize = 160;

  final StreamController<MediaChangeEvent> _changes =
      StreamController<MediaChangeEvent>.broadcast();
  bool _initialized = false;
  bool _notifyStarted = false;

  Stream<MediaChangeEvent> watchChanges() => _changes.stream;

  Future<void> initialize() async {
    if (_initialized) {
      return;
    }
    _initialized = true;
    PhotoManager.addChangeCallback(_onRawChange);
    try {
      await PhotoManager.startChangeNotify();
      _notifyStarted = true;
    } catch (_) {
      _notifyStarted = false;
    }
  }

  Future<void> dispose() async {
    if (!_initialized) {
      return;
    }
    PhotoManager.removeChangeCallback(_onRawChange);
    if (_notifyStarted) {
      try {
        await PhotoManager.stopChangeNotify();
      } catch (_) {
        // Best effort.
      }
    }
    await _changes.close();
  }

  void _onRawChange(MethodCall call) {
    if (_changes.isClosed) {
      return;
    }
    _changes.add(MediaChangeEvent(changedAt: DateTime.now(), rawEvent: call));
  }

  Future<List<LocalMediaRef>> scanDelta({
    required MediaCursor cursor,
    required BackupSettings policy,
    required MediaPermissionSnapshot permission,
    bool deepScan = false,
    Duration recentLookback = const Duration(days: 30),
    int quickPageLimit = 8,
    int deepPageLimit = 48,
    int maxItems = 320,
  }) async {
    if (!permission.hasAccess) {
      return <LocalMediaRef>[];
    }
    if (policy.selectedBackupAlbumIds.isEmpty) {
      return <LocalMediaRef>[];
    }

    final int pageLimit = deepScan ? deepPageLimit : quickPageLimit;
    final List<AssetPathEntity> paths = await _loadAssetPaths();
    final AssetPathEntity? allPath = paths.cast<AssetPathEntity?>().firstWhere(
      (AssetPathEntity? p) => p?.isAll == true,
      orElse: () => null,
    );
    if (paths.isEmpty) {
      return <LocalMediaRef>[];
    }
    final Map<String, AssetPathEntity> byId = <String, AssetPathEntity>{
      for (final AssetPathEntity p in paths) p.id: p,
    };
    final Set<String> selectedIds = policy.selectedBackupAlbumIds.toSet();
    final List<AssetPathEntity> targets = <AssetPathEntity>[
      if (allPath != null && selectedIds.contains(allPath.id))
        allPath
      else
        ...selectedIds
            .map((String id) => byId[id])
            .whereType<AssetPathEntity>(),
    ];
    if (targets.isEmpty) {
      return <LocalMediaRef>[];
    }

    final Set<String> seen = cursor.recentLocalIds.toSet();
    final List<LocalMediaRef> out = <LocalMediaRef>[];
    final DateTime? recentThreshold = cursor.lastScanAt?.subtract(recentLookback);
    int scannedPages = 0;
    int skippedSeen = 0;
    int skippedPolicy = 0;

    for (final AssetPathEntity target in targets) {
      int page = 0;
      while (out.length < maxItems && scannedPages < pageLimit) {
        final List<AssetEntity> assets = await target.getAssetListPaged(
          page: page,
          size: _pageSize,
        );
        if (assets.isEmpty) {
          break;
        }

        for (final AssetEntity asset in assets) {
          final bool unseen = seen.add(asset.id);
          final bool inLookback = recentThreshold != null &&
              !asset.createDateTime.isBefore(recentThreshold);
          if (!unseen && !inLookback) {
            skippedSeen += 1;
            continue;
          }

          final MediaType? mediaType = _resolveMediaType(asset, policy);
          if (mediaType == null) {
            skippedPolicy += 1;
            continue;
          }

          out.add(
            LocalMediaRef(
              localId: asset.id,
              asset: asset,
              createdAt: asset.createDateTime,
              mediaType: mediaType,
            ),
          );

          if (out.length >= maxItems) {
            break;
          }
        }

        page += 1;
        scannedPages += 1;
      }
    }

    debugPrint(
      '[media-index] mode=${deepScan ? 'deep' : 'quick'} pages=$scannedPages '
      'found=${out.length} skippedSeen=$skippedSeen skippedPolicy=$skippedPolicy',
    );
    return out;
  }

  Future<List<AssetPathEntity>> _loadAssetPaths() async {
    final List<AssetPathEntity> common = await PhotoManager.getAssetPathList(
      type: RequestType.common,
      hasAll: true,
    );
    if (common.isNotEmpty) {
      return common;
    }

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

  MediaType? _resolveMediaType(AssetEntity asset, BackupSettings settings) {
    if (asset.type == AssetType.image && settings.includePhotos) {
      return MediaType.photo;
    }
    if (asset.type == AssetType.video && settings.includeVideos) {
      return MediaType.video;
    }
    return null;
  }
}
