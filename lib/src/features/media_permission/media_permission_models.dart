enum MediaAccessLevel {
  full,
  limitedWithSelection,
  limitedEmpty,
  denied,
  permanentlyDenied,
}

class MediaPermissionSnapshot {
  const MediaPermissionSnapshot({
    required this.level,
    required this.hasAccess,
    required this.isLimited,
    required this.selectedAssetProbeCount,
    required this.grantedAt,
  });

  final MediaAccessLevel level;
  final bool hasAccess;
  final bool isLimited;
  final int selectedAssetProbeCount;
  final DateTime? grantedAt;

  bool get isDenied =>
      level == MediaAccessLevel.denied ||
      level == MediaAccessLevel.permanentlyDenied;

  @override
  String toString() {
    return 'MediaPermissionSnapshot(level: $level, hasAccess: $hasAccess, '
        'isLimited: $isLimited, selectedAssetProbeCount: $selectedAssetProbeCount, '
        'grantedAt: $grantedAt)';
  }
}
