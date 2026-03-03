import 'dart:async';
import 'dart:collection';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:photo_manager/photo_manager.dart';

import '../core/models/backup_item.dart';
import '../domain/models.dart';
import 'controllers/dashboard_controller.dart';
import 'controllers/settings_controller.dart';
import 'settings_page.dart';
import 'workflow_models.dart';
import 'widgets/constraint_prompt_card.dart';
import 'widgets/date_scrubber.dart';
import 'widgets/status_banner.dart';
import 'widgets/workflow_status_icon.dart';
import 'widgets/workflow_status_sheet.dart';

class HomePage extends StatefulWidget {
  const HomePage({
    required this.controller,
    required this.settingsController,
    super.key,
  });

  final DashboardController controller;
  final SettingsController settingsController;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  static const List<String> _monthNames = <String>[
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December',
  ];

  final ScrollController _scrollController = ScrollController();
  final GlobalKey _timelineSectionKey = GlobalKey();
  final Set<String> _selectedItemIds = <String>{};
  int _gridCrossAxisCount = 3;
  int _scaleBaseCount = 3;

  bool get _selectionMode => _selectedItemIds.isNotEmpty;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_refresh);
    _scrollController.addListener(_onScroll);
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    widget.controller.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() {
    final Set<String> visibleIds = widget.controller.mergedItems
        .map((BackupItem item) => item.id)
        .toSet();
    _selectedItemIds.removeWhere((String id) => !visibleIds.contains(id));
    if (mounted) {
      setState(() {});
    }
  }

  void _onScroll() {
    if (!_scrollController.hasClients) {
      return;
    }
    final double threshold = 360;
    final bool nearBottom =
        _scrollController.position.pixels >=
        (_scrollController.position.maxScrollExtent - threshold);
    if (nearBottom) {
      widget.controller.loadMoreAssets();
    }
  }

  void _jumpToIndex(int index) {
    if (!_scrollController.hasClients) {
      return;
    }
    final int total = widget.controller.mergedItems.length;
    if (total <= 1) {
      return;
    }

    final int clamped = index.clamp(0, total - 1);
    final bool towardOlder = widget.controller.sortNewestFirst
        ? clamped > ((total - 1) * 0.9)
        : clamped < ((total - 1) * 0.1);
    if (towardOlder && widget.controller.hasMoreAssets) {
      widget.controller.loadMoreAssets();
    }

    final int rowCount = (total + _gridCrossAxisCount - 1) ~/ _gridCrossAxisCount;
    final int rowIndex = (clamped / _gridCrossAxisCount).floor();
    final double rowFraction = rowCount <= 1 ? 0 : rowIndex / (rowCount - 1);

    double target =
        _scrollController.position.maxScrollExtent * (clamped / (total - 1));
    final double? sectionTop = _timelineSectionTop();
    if (sectionTop != null) {
      final double available =
          (_scrollController.position.maxScrollExtent - sectionTop)
              .clamp(0.0, double.infinity)
              .toDouble();
      target = sectionTop + (available * rowFraction);
    }

    _scrollController.jumpTo(
      target.clamp(
        _scrollController.position.minScrollExtent,
        _scrollController.position.maxScrollExtent,
      ),
    );
  }

  void _onScaleStart(ScaleStartDetails details) {
    if (details.pointerCount < 2) {
      return;
    }
    _scaleBaseCount = _gridCrossAxisCount;
  }

  void _onScaleUpdate(ScaleUpdateDetails details) {
    if (details.pointerCount < 2) {
      return;
    }
    int next = _scaleBaseCount;
    if (details.scale > 1.10) {
      next = (_scaleBaseCount + 1).clamp(2, 6);
    } else if (details.scale < 0.90) {
      next = (_scaleBaseCount - 1).clamp(2, 6);
    }
    if (next != _gridCrossAxisCount) {
      setState(() {
        _gridCrossAxisCount = next;
      });
    }
  }

  double? _timelineSectionTop() {
    final BuildContext? sectionContext = _timelineSectionKey.currentContext;
    final BuildContext? scrollContext =
        _scrollController.position.context.notificationContext;
    if (sectionContext == null || scrollContext == null) {
      return null;
    }

    final RenderObject? sectionObject = sectionContext.findRenderObject();
    final RenderObject? scrollObject = scrollContext.findRenderObject();
    if (sectionObject is! RenderBox || scrollObject is! RenderBox) {
      return null;
    }

    final Offset sectionGlobal = sectionObject.localToGlobal(Offset.zero);
    final Offset scrollGlobal = scrollObject.localToGlobal(Offset.zero);
    final double relativeY = sectionGlobal.dy - scrollGlobal.dy;
    return (_scrollController.offset + relativeY)
        .clamp(
          _scrollController.position.minScrollExtent,
          _scrollController.position.maxScrollExtent,
        )
        .toDouble();
  }

  Future<void> _showWorkflowSheet() async {
    final DashboardController controller = widget.controller;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (BuildContext context) {
        return WorkflowStatusSheet(
          state: controller.workflowState,
          summary: controller.workflowSummary,
          lastSmartSyncAt: controller.lastSmartSyncAt,
          matched: controller.lastMatchedBackedUp,
          uploaded: controller.lastUploadedSucceeded,
          failed: controller.lastUploadedFailed,
          onOpenSettings: () {
            Navigator.of(context).pop();
            _openSettings();
          },
        );
      },
    );
  }

  void _openSettings() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (BuildContext context) =>
            SettingsPage(controller: widget.settingsController),
      ),
    );
  }

  void _openTimelineItem(BackupItem item) {
    if (item.origin == BackupItemOrigin.local && item.local != null) {
      _openViewer(item.local!.asset, heroTag: 'media:${item.id}');
      return;
    }
    if (item.cloud != null) {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (BuildContext context) =>
              _CloudViewer(item: item, controller: widget.controller),
        ),
      );
    }
  }

  bool _hasLocalSide(BackupItem item) => item.local != null;

  bool _hasCloudSide(BackupItem item) =>
      item.cloud != null || item.backupState == BackupItemBackupState.backedUp;

  void _toggleSelected(BackupItem item) {
    setState(() {
      if (_selectedItemIds.contains(item.id)) {
        _selectedItemIds.remove(item.id);
      } else {
        _selectedItemIds.add(item.id);
      }
    });
  }

  void _enterSelectionWith(BackupItem item) {
    setState(() {
      _selectedItemIds.add(item.id);
    });
  }

  void _clearSelection() {
    if (_selectedItemIds.isEmpty) {
      return;
    }
    setState(() {
      _selectedItemIds.clear();
    });
  }

  Future<void> _showBatchDeleteOptions(List<BackupItem> items) async {
    if (items.isEmpty) {
      return;
    }
    final bool hasAnyLocal = items.any(_hasLocalSide);
    final bool hasAnyCloud = items.any(_hasCloudSide);

    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (BuildContext context) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Text(
                  'Delete ${items.length} selected items',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                Text(
                  'Choose where to delete selected items.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 10),
                ListTile(
                  enabled: hasAnyLocal,
                  leading: const Icon(Icons.phone_android_outlined),
                  title: const Text('Delete from device only'),
                  subtitle: const Text('Keeps Telegram cloud copies.'),
                  onTap: hasAnyLocal
                      ? () => _confirmAndDeleteMany(
                          items: items,
                          scope: DeleteScope.localOnly,
                        )
                      : null,
                ),
                ListTile(
                  enabled: hasAnyCloud,
                  leading: const Icon(Icons.cloud_outlined),
                  title: const Text('Delete from cloud only'),
                  subtitle: const Text('Keeps local device copies.'),
                  onTap: hasAnyCloud
                      ? () => _confirmAndDeleteMany(
                          items: items,
                          scope: DeleteScope.cloudOnly,
                        )
                      : null,
                ),
                ListTile(
                  enabled: hasAnyLocal && hasAnyCloud,
                  leading: const Icon(Icons.delete_forever_outlined),
                  title: const Text('Delete from both'),
                  subtitle: const Text('Removes local and cloud copies.'),
                  onTap: hasAnyLocal && hasAnyCloud
                      ? () => _confirmAndDeleteMany(
                          items: items,
                          scope: DeleteScope.both,
                        )
                      : null,
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _confirmAndDeleteMany({
    required List<BackupItem> items,
    required DeleteScope scope,
  }) async {
    Navigator.of(context).pop();
    final String label = switch (scope) {
      DeleteScope.localOnly => 'device only',
      DeleteScope.cloudOnly => 'cloud only',
      DeleteScope.both => 'both device and cloud',
    };
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          title: const Text('Confirm batch delete'),
          content: Text('Delete ${items.length} items from $label?'),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Delete'),
            ),
          ],
        );
      },
    );
    if (confirmed != true) {
      return;
    }
    await widget.controller.deleteItems(items, scope);
    _clearSelection();
  }

  void _openViewer(AssetEntity asset, {String? heroTag}) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (BuildContext context) =>
            _MediaViewer(
              asset: asset,
              controller: widget.controller,
              heroTag: heroTag,
            ),
      ),
    );
  }

  Future<void> _showAlbumsBottomSheet() async {
    final DashboardController controller = widget.controller;
    final List<AssetPathEntity> albums = controller.albums;
    if (albums.isEmpty) {
      return;
    }

    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (BuildContext context) {
        return SafeArea(
          child: ListView.builder(
            itemCount: albums.length,
            itemBuilder: (BuildContext context, int index) {
              final AssetPathEntity album = albums[index];
              final bool selected = controller.selectedAlbum?.id == album.id;
              return FutureBuilder<int>(
                future: album.assetCountAsync,
                builder: (BuildContext context, AsyncSnapshot<int> snapshot) {
                  final int count = snapshot.data ?? 0;
                  return ListTile(
                    leading: Icon(
                      selected ? Icons.check_circle : Icons.photo_library_outlined,
                    ),
                    title: Text(album.name),
                    subtitle: Text('$count items'),
                    onTap: () {
                      controller.setSelectedAlbum(album);
                      Navigator.of(context).pop();
                    },
                  );
                },
              );
            },
          ),
        );
      },
    );
  }

  List<Widget> _buildTimelineSlivers(
    BuildContext context,
    DashboardController controller,
    List<BackupItem> timelineItems,
  ) {
    if (controller.galleryLoadState == GalleryLoadState.loading) {
      return <Widget>[
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          sliver: const SliverToBoxAdapter(child: _TimelineLoadingState()),
        ),
      ];
    }
    if (controller.galleryLoadState == GalleryLoadState.permissionLimitedEmpty) {
      return <Widget>[
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          sliver: SliverToBoxAdapter(
            child: _LimitedAccessEmptyState(
              onManageSelectedPhotos: () {
                unawaited(controller.openLimitedSelectionPicker());
              },
              onAllowAllPhotos: () {
                unawaited(controller.openMediaPermissionSettings());
              },
              onRetry: () {
                unawaited(controller.retryGalleryLoad());
              },
            ),
          ),
        ),
      ];
    }
    if (controller.galleryLoadState == GalleryLoadState.permissionDenied) {
      return <Widget>[
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          sliver: SliverToBoxAdapter(
            child: _PermissionDeniedState(
              onGrantPermission: () {
                unawaited(controller.requestMediaPermissionFromUser());
              },
              onOpenSettings: () {
                unawaited(controller.openMediaPermissionSettings());
              },
            ),
          ),
        ),
      ];
    }
    if (controller.galleryLoadState == GalleryLoadState.error) {
      return <Widget>[
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          sliver: SliverToBoxAdapter(
            child: _TimelineErrorState(
              onRetry: () {
                unawaited(controller.retryGalleryLoad());
              },
            ),
          ),
        ),
      ];
    }
    if (timelineItems.isEmpty) {
      return <Widget>[
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          sliver: const SliverToBoxAdapter(child: _TimelineEmptyState()),
        ),
      ];
    }

    final List<_MonthBucket> buckets = _buildMonthBuckets(timelineItems);
    final List<Widget> slivers = <Widget>[];
    for (final _MonthBucket bucket in buckets) {
      slivers.add(
        SliverPersistentHeader(
          pinned: true,
          delegate: _MonthHeaderDelegate(label: bucket.label),
        ),
      );
      for (final _DayBucket day in bucket.days) {
        slivers.add(
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
              child: Text(
                day.label,
                style: Theme.of(context).textTheme.labelLarge?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        );
        slivers.add(
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 2),
            sliver: SliverGrid(
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: _gridCrossAxisCount,
                crossAxisSpacing: 2,
                mainAxisSpacing: 2,
              ),
              delegate: SliverChildBuilderDelegate(
                (BuildContext context, int index) {
                  final int globalIndex = day.startIndex + index;
                  if (controller.hasMoreAssets &&
                      !controller.loadingMoreAssets &&
                      globalIndex >= timelineItems.length - 18) {
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      controller.loadMoreAssets();
                    });
                  }
                  final BackupItem item = day.items[index];
                  final JobStatus? status = item.local == null
                      ? null
                      : controller.idToStatus[item.local!.localId];
                  return InkWell(
                    key: ValueKey<String>(item.id),
                    onTap: () {
                      if (_selectionMode) {
                        _toggleSelected(item);
                        return;
                      }
                      _openTimelineItem(item);
                    },
                    onLongPress: () {
                      if (_selectionMode) {
                        _toggleSelected(item);
                      } else {
                        _enterSelectionWith(item);
                      }
                    },
                    child: _MediaGridTile(
                      item: item,
                      status: status,
                      controller: controller,
                      selected: _selectedItemIds.contains(item.id),
                    ),
                  );
                },
                childCount: day.items.length,
                addAutomaticKeepAlives: false,
                addRepaintBoundaries: true,
                addSemanticIndexes: false,
              ),
            ),
          ),
        );
      }
    }
    slivers.add(
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: controller.loadingMoreAssets
              ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
              : controller.hasMoreAssets
              ? const Center(child: Text('Loading older media...'))
              : const SizedBox.shrink(),
        ),
      ),
    );
    return slivers;
  }

  List<_MonthBucket> _buildMonthBuckets(List<BackupItem> items) {
    final List<_MonthBucket> buckets = <_MonthBucket>[];
    String? activeKey;
    String? activeLabel;
    List<BackupItem> activeItems = <BackupItem>[];
    int startIndex = 0;
    int index = 0;
    for (final BackupItem item in items) {
      final DateTime dt = item.createdAt;
      final String key = '${dt.year}-${dt.month.toString().padLeft(2, '0')}';
      final String label = '${_monthNames[dt.month - 1]} ${dt.year}';
      if (activeKey == null) {
        activeKey = key;
        activeLabel = label;
        startIndex = index;
      }
      if (key != activeKey) {
        final List<_DayBucket> dayBuckets = _buildDayBuckets(activeItems, startIndex);
        buckets.add(
          _MonthBucket(
            label: activeLabel!,
            days: dayBuckets,
          ),
        );
        activeKey = key;
        activeLabel = label;
        activeItems = <BackupItem>[];
        startIndex = index;
      }
      activeItems.add(item);
      index += 1;
    }
    if (activeLabel != null && activeItems.isNotEmpty) {
      final List<_DayBucket> dayBuckets = _buildDayBuckets(activeItems, startIndex);
      buckets.add(
        _MonthBucket(label: activeLabel, days: dayBuckets),
      );
    }
    return buckets;
  }

  List<_DayBucket> _buildDayBuckets(List<BackupItem> items, int startIndex) {
    final List<_DayBucket> days = <_DayBucket>[];
    String? activeKey;
    List<BackupItem> activeItems = <BackupItem>[];
    int index = startIndex;
    int dayStart = startIndex;
    for (final BackupItem item in items) {
      final DateTime dt = item.createdAt;
      final String key =
          '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';
      if (activeKey == null) {
        activeKey = key;
        dayStart = index;
      }
      if (key != activeKey) {
        days.add(
          _DayBucket(
            label: _dayLabel(activeItems.first.createdAt),
            items: activeItems,
            startIndex: dayStart,
          ),
        );
        activeKey = key;
        activeItems = <BackupItem>[];
        dayStart = index;
      }
      activeItems.add(item);
      index += 1;
    }
    if (activeItems.isNotEmpty) {
      days.add(
        _DayBucket(
          label: _dayLabel(activeItems.first.createdAt),
          items: activeItems,
          startIndex: dayStart,
        ),
      );
    }
    return days;
  }

  String _dayLabel(DateTime dt) {
    final String month = _monthNames[dt.month - 1];
    return '$month ${dt.day}';
  }

  @override
  Widget build(BuildContext context) {
    final DashboardController controller = widget.controller;
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final List<BackupItem> timelineItems = controller.mergedItems;
    final List<DateTime> timelineDates = timelineItems
        .map((BackupItem item) => item.createdAt)
        .toList(growable: false);

    return Scaffold(
      appBar: AppBar(
        leading: _selectionMode
            ? IconButton(
                icon: const Icon(Icons.close),
                tooltip: 'Cancel selection',
                onPressed: _clearSelection,
              )
            : null,
        title: Text(
          _selectionMode
              ? '${_selectedItemIds.length} selected'
              : 'Another Backup',
        ),
        actions: <Widget>[
          if (_selectionMode)
            IconButton(
              icon: const Icon(Icons.delete_outline),
              tooltip: 'Delete selected',
              onPressed: () {
                final List<BackupItem> selected = timelineItems
                    .where((BackupItem item) => _selectedItemIds.contains(item.id))
                    .toList(growable: false);
                unawaited(_showBatchDeleteOptions(selected));
              },
            ),
          IconButton(
            icon: Icon(
              controller.sortNewestFirst
                  ? Icons.arrow_downward_rounded
                  : Icons.arrow_upward_rounded,
            ),
            tooltip: controller.sortNewestFirst ? 'Newest first' : 'Oldest first',
            onPressed: () {
              controller.setSortNewestFirst(!controller.sortNewestFirst);
            },
          ),
          WorkflowStatusIcon(
            state: controller.workflowState,
            onTap: _showWorkflowSheet,
          ),
          if (!_selectionMode)
            IconButton(
              icon: const Icon(Icons.settings_outlined),
              onPressed: _openSettings,
            ),
        ],
      ),
      body: SafeArea(
        child: Stack(
          children: <Widget>[
            Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: <Color>[scheme.surface, scheme.surfaceContainerLow],
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                ),
              ),
              child: RefreshIndicator(
                onRefresh: () => controller.maybeRunAutoSmartSync(
                  force: true,
                  userInitiated: true,
                ),
                child: GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onScaleStart: _onScaleStart,
                  onScaleUpdate: _onScaleUpdate,
                  child: CustomScrollView(
                    controller: _scrollController,
                    physics: const AlwaysScrollableScrollPhysics(),
                    slivers: <Widget>[
                      const SliverToBoxAdapter(child: SizedBox(height: 10)),
                      if (controller.lastUiEvent != null)
                        SliverPadding(
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          sliver: SliverToBoxAdapter(
                            child: StatusBanner(event: controller.lastUiEvent),
                          ),
                        ),
                      if (controller.lastUiEvent != null)
                        const SliverToBoxAdapter(child: SizedBox(height: 10)),
                      SliverPadding(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        sliver: SliverToBoxAdapter(
                          child: _SyncHeroCard(
                            summary: controller.workflowSummary,
                            progress: controller.syncProgress,
                            onSyncNow: () {
                              controller.maybeRunAutoSmartSync(
                                force: true,
                                userInitiated: true,
                              );
                            },
                            onAlbumsTap: _showAlbumsBottomSheet,
                          ),
                        ),
                      ),
                      const SliverToBoxAdapter(child: SizedBox(height: 10)),
                      SliverPadding(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        sliver: SliverToBoxAdapter(
                          child: _GalleryMetaBar(
                            visible: timelineItems.length,
                            local: controller.assets.length,
                            hasMore: controller.hasMoreAssets,
                            loading: controller.loadingMoreAssets,
                            columns: _gridCrossAxisCount,
                          ),
                        ),
                      ),
                      const SliverToBoxAdapter(child: SizedBox(height: 10)),
                      if (controller.showBatteryOptimizationPrompt)
                        SliverPadding(
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          sliver: SliverToBoxAdapter(
                            child: ConstraintPromptCard(
                              hint: controller.activeConstraintHint,
                              onAllowBackground: () {
                                controller.openSystemBatteryOptimizationSettings();
                              },
                              onDisableRequireCharging: () {
                                controller.disableRequireChargingPolicy();
                              },
                              onDismiss: () {
                                controller.dismissConstraintPrompt();
                              },
                            ),
                          ),
                        ),
                      if (controller.showBatteryOptimizationPrompt)
                        const SliverToBoxAdapter(child: SizedBox(height: 10)),
                      SliverToBoxAdapter(
                        child: Container(key: _timelineSectionKey, height: 1),
                      ),
                      ..._buildTimelineSlivers(
                        context,
                        controller,
                        timelineItems,
                      ),
                      const SliverToBoxAdapter(child: SizedBox(height: 96)),
                    ],
                  ),
                ),
              ),
            ),
            if (!_selectionMode)
              DateScrubber(
                timelineDates: timelineDates,
                onJumpToIndex: _jumpToIndex,
              ),
            if (_selectionMode)
              Positioned(
                left: 12,
                right: 12,
                bottom: 16,
                child: SafeArea(
                  child: FilledButton.icon(
                    icon: const Icon(Icons.delete_outline),
                    label: Text('Delete ${_selectedItemIds.length} selected'),
                    onPressed: () {
                      final List<BackupItem> selected = timelineItems
                          .where(
                            (BackupItem item) => _selectedItemIds.contains(item.id),
                          )
                          .toList(growable: false);
                      unawaited(_showBatchDeleteOptions(selected));
                    },
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _SyncHeroCard extends StatelessWidget {
  const _SyncHeroCard({
    required this.summary,
    required this.progress,
    required this.onSyncNow,
    required this.onAlbumsTap,
  });

  final String summary;
  final SyncProgress progress;
  final VoidCallback onSyncNow;
  final VoidCallback onAlbumsTap;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    return Card(
      elevation: 0,
      color: scheme.primaryContainer,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              'Backup Workflow',
              style: theme.textTheme.titleMedium?.copyWith(
                color: scheme.onPrimaryContainer,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              summary,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: scheme.onPrimaryContainer,
              ),
            ),
            const SizedBox(height: 12),
            LinearProgressIndicator(
              value: progress.indeterminate ? null : progress.fraction,
              minHeight: 8,
              borderRadius: BorderRadius.circular(999),
              backgroundColor: scheme.primary.withValues(alpha: 0.35),
              valueColor: AlwaysStoppedAnimation<Color>(scheme.secondary),
            ),
            const SizedBox(height: 6),
            Text(
              progress.label,
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onPrimaryContainer.withValues(alpha: 0.85),
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: <Widget>[
                FilledButton.icon(
                  onPressed: onSyncNow,
                  icon: const Icon(Icons.sync),
                  label: const Text('Sync now'),
                ),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    side: BorderSide(color: scheme.outlineVariant),
                    foregroundColor: scheme.onPrimaryContainer,
                  ),
                  onPressed: onAlbumsTap,
                  icon: const Icon(Icons.collections_bookmark_outlined),
                  label: const Text('Albums'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _GalleryMetaBar extends StatelessWidget {
  const _GalleryMetaBar({
    required this.visible,
    required this.local,
    required this.hasMore,
    required this.loading,
    required this.columns,
  });

  final int visible;
  final int local;
  final bool hasMore;
  final bool loading;
  final int columns;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final String tail = loading
        ? 'loading...'
        : hasMore
        ? 'more available'
        : 'fully loaded';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh.withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: <Widget>[
          Icon(
            Icons.photo_library_outlined,
            size: 18,
            color: scheme.onSurfaceVariant,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '$visible shown • $local local • $columns cols • $tail',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        ],
      ),
    );
  }
}

class _TimelineEmptyState extends StatelessWidget {
  const _TimelineEmptyState();

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 32, horizontal: 18),
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        children: <Widget>[
          Icon(
            Icons.photo_outlined,
            size: 34,
            color: scheme.onSurfaceVariant,
          ),
          const SizedBox(height: 8),
          Text(
            'No media visible yet',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 4),
          Text(
            'Check album selection and photo permissions.',
            style: Theme.of(context).textTheme.bodySmall,
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}

class _TimelineLoadingState extends StatelessWidget {
  const _TimelineLoadingState();

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 18),
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: const Center(
        child: SizedBox(
          width: 20,
          height: 20,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      ),
    );
  }
}

class _PermissionDeniedState extends StatelessWidget {
  const _PermissionDeniedState({
    required this.onGrantPermission,
    required this.onOpenSettings,
  });

  final VoidCallback onGrantPermission;
  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 16),
      decoration: BoxDecoration(
        color: scheme.tertiaryContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        children: <Widget>[
          Icon(
            Icons.no_photography_outlined,
            color: scheme.onTertiaryContainer,
          ),
          const SizedBox(height: 8),
          const Text(
            'Media permission is required to load your gallery.',
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.center,
            children: <Widget>[
              FilledButton(
                onPressed: onGrantPermission,
                child: const Text('Grant permission'),
              ),
              OutlinedButton(
                onPressed: onOpenSettings,
                child: const Text('Open settings'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _LimitedAccessEmptyState extends StatelessWidget {
  const _LimitedAccessEmptyState({
    required this.onManageSelectedPhotos,
    required this.onAllowAllPhotos,
    required this.onRetry,
  });

  final VoidCallback onManageSelectedPhotos;
  final VoidCallback onAllowAllPhotos;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 16),
      decoration: BoxDecoration(
        color: scheme.secondaryContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        children: <Widget>[
          Icon(Icons.filter_1_outlined, color: scheme.onSecondaryContainer),
          const SizedBox(height: 8),
          const Text(
            'Selected Photos permission is active, but no photos are selected.',
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.center,
            children: <Widget>[
              FilledButton(
                onPressed: onManageSelectedPhotos,
                child: const Text('Manage selected photos'),
              ),
              OutlinedButton(
                onPressed: onAllowAllPhotos,
                child: const Text('Allow all photos'),
              ),
              TextButton(onPressed: onRetry, child: const Text('Retry')),
            ],
          ),
        ],
      ),
    );
  }
}

class _TimelineErrorState extends StatelessWidget {
  const _TimelineErrorState({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 16),
      decoration: BoxDecoration(
        color: scheme.errorContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        children: <Widget>[
          Icon(Icons.error_outline, color: scheme.onErrorContainer),
          const SizedBox(height: 8),
          const Text('Gallery failed to load.'),
          const SizedBox(height: 8),
          FilledButton(onPressed: onRetry, child: const Text('Retry')),
        ],
      ),
    );
  }
}

class _MediaGridTile extends StatelessWidget {
  const _MediaGridTile({
    required this.item,
    required this.controller,
    required this.selected,
    this.status,
  });

  final BackupItem item;
  final DashboardController controller;
  final bool selected;
  final JobStatus? status;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final AssetEntity? asset = item.local?.asset;
    final CloudMediaRef? cloud = item.cloud;
    final String heroTag = 'media:${item.id}';

    Widget preview;
    if (asset != null) {
      preview = _LocalAssetPreview(
        key: ValueKey<String>(asset.id),
        asset: asset,
      );
    } else if (cloud != null) {
      preview = FutureBuilder<Uint8List?>(
        future: controller.loadCloudPreview(cloud.document),
        builder: (BuildContext context, AsyncSnapshot<Uint8List?> snapshot) {
          if (snapshot.hasData && snapshot.data != null) {
            return Image.memory(
              snapshot.data!,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => _buildMissingPreviewTile(
                context,
                color: scheme.surfaceContainer,
                icon: Icons.cloud_off,
              ),
            );
          }
          return Container(
            decoration: BoxDecoration(color: scheme.surfaceContainer),
            child: Icon(Icons.cloud, color: scheme.onSurfaceVariant),
          );
        },
      );
    } else {
      preview = _buildMissingPreviewTile(context);
    }

    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        Hero(tag: heroTag, child: preview),
        if (selected)
          Container(color: scheme.primary.withValues(alpha: 0.28)),
        if (selected)
          Positioned(
            top: 6,
            left: 6,
            child: Container(
              decoration: BoxDecoration(
                color: scheme.primary,
                shape: BoxShape.circle,
              ),
              padding: const EdgeInsets.all(2),
              child: Icon(Icons.check, size: 14, color: scheme.onPrimary),
            ),
          ),
        Positioned(
          top: selected ? 28 : 5,
          left: 5,
          child: _SourceBadge(
            isCloudOnly: item.origin == BackupItemOrigin.cloud,
            isBackedUp: status == JobStatus.succeeded,
          ),
        ),
        if (item.isVideo)
          Center(
            child: Icon(
              Icons.play_circle_outline,
              color: scheme.onPrimary,
              size: 28,
            ),
          ),
        Positioned(
          top: 5,
          right: 5,
          child: _StatusIndicator(
            status: status,
            isCloudOnly: item.origin == BackupItemOrigin.cloud,
          ),
        ),
      ],
    );
  }
}

class _StatusIndicator extends StatelessWidget {
  const _StatusIndicator({this.status, this.isCloudOnly = false});

  final JobStatus? status;
  final bool isCloudOnly;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    IconData icon = Icons.photo;
    Color color = scheme.onSurface;

    if (isCloudOnly) {
      icon = Icons.cloud_done;
      color = scheme.secondary;
    } else if (status == JobStatus.succeeded) {
      icon = Icons.cloud_done;
      color = scheme.tertiary;
    } else if (status == JobStatus.uploading) {
      icon = Icons.cloud_upload;
      color = scheme.primary;
    } else if (status == JobStatus.queued) {
      icon = Icons.access_time;
      color = scheme.secondary;
    } else if (status == JobStatus.failed) {
      icon = Icons.error;
      color = scheme.error;
    } else if (status == JobStatus.paused) {
      icon = Icons.pause_circle_filled;
      color = scheme.onSurfaceVariant;
    }

    return Container(
      decoration: BoxDecoration(
        color: scheme.surface.withValues(alpha: 0.7),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Icon(icon, color: color, size: 18),
    );
  }
}

class _SourceBadge extends StatelessWidget {
  const _SourceBadge({
    required this.isCloudOnly,
    required this.isBackedUp,
  });

  final bool isCloudOnly;
  final bool isBackedUp;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;

    late final String label;
    late final IconData icon;
    late final Color bg;
    late final Color fg;

    if (isCloudOnly) {
      label = 'Cloud';
      icon = Icons.cloud_outlined;
      bg = scheme.secondaryContainer.withValues(alpha: 0.88);
      fg = scheme.onSecondaryContainer;
    } else if (isBackedUp) {
      label = 'Both';
      icon = Icons.cloud_done_outlined;
      bg = scheme.tertiaryContainer.withValues(alpha: 0.88);
      fg = scheme.onTertiaryContainer;
    } else {
      label = 'Local';
      icon = Icons.photo_outlined;
      bg = scheme.surfaceContainerHighest.withValues(alpha: 0.9);
      fg = scheme.onSurfaceVariant;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(icon, size: 12, color: fg),
          const SizedBox(width: 4),
          Text(
            label,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: fg,
              fontWeight: FontWeight.w700,
              height: 1,
            ),
          ),
        ],
      ),
    );
  }
}

class _MonthBucket {
  const _MonthBucket({
    required this.label,
    required this.days,
  });

  final String label;
  final List<_DayBucket> days;
}

class _DayBucket {
  const _DayBucket({
    required this.label,
    required this.items,
    required this.startIndex,
  });

  final String label;
  final List<BackupItem> items;
  final int startIndex;
}

class _MonthHeaderDelegate extends SliverPersistentHeaderDelegate {
  const _MonthHeaderDelegate({required this.label});

  final String label;

  @override
  double get minExtent => 36;

  @override
  double get maxExtent => 36;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Container(
      color: scheme.surfaceContainer.withValues(alpha: 0.94),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      alignment: Alignment.centerLeft,
      child: Text(
        label,
        style: Theme.of(context).textTheme.titleSmall?.copyWith(
          fontWeight: FontWeight.w700,
          color: scheme.onSurface,
        ),
      ),
    );
  }

  @override
  bool shouldRebuild(covariant _MonthHeaderDelegate oldDelegate) {
    return label != oldDelegate.label;
  }
}

class _LocalThumbCache {
  static const int _maxEntries = 420;
  static const ThumbnailSize _thumbSize = ThumbnailSize.square(160);

  static final LinkedHashMap<String, Uint8List> _bytesById =
      LinkedHashMap<String, Uint8List>();
  static final Map<String, Future<Uint8List?>> _inFlight =
      <String, Future<Uint8List?>>{};

  static Future<Uint8List?> load(AssetEntity asset) {
    final String key = asset.id;
    final Uint8List? cached = _bytesById[key];
    if (cached != null) {
      _bytesById.remove(key);
      _bytesById[key] = cached;
      return Future<Uint8List?>.value(cached);
    }

    return _inFlight.putIfAbsent(key, () async {
      try {
        final Uint8List? bytes = await asset
            .thumbnailDataWithSize(_thumbSize, quality: 70)
            .timeout(const Duration(milliseconds: 900));
        if (bytes != null && bytes.isNotEmpty) {
          _bytesById[key] = bytes;
          while (_bytesById.length > _maxEntries) {
            _bytesById.remove(_bytesById.keys.first);
          }
          return bytes;
        }
      } catch (_) {}
      return null;
    }).whenComplete(() {
      _inFlight.remove(key);
    });
  }
}

class _LocalAssetPreview extends StatefulWidget {
  const _LocalAssetPreview({required this.asset, super.key});

  final AssetEntity asset;

  @override
  State<_LocalAssetPreview> createState() => _LocalAssetPreviewState();
}

class _LocalAssetPreviewState extends State<_LocalAssetPreview> {
  late Future<Uint8List?> _future;

  @override
  void initState() {
    super.initState();
    _future = _LocalThumbCache.load(widget.asset);
  }

  @override
  void didUpdateWidget(covariant _LocalAssetPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.asset.id != widget.asset.id) {
      _future = _LocalThumbCache.load(widget.asset);
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Uint8List?>(
      future: _future,
      builder: (BuildContext context, AsyncSnapshot<Uint8List?> snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          final ColorScheme scheme = Theme.of(context).colorScheme;
          return Container(
            color: scheme.surfaceContainer,
            child: const Center(
              child: SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          );
        }

        final Uint8List? bytes = snapshot.data;
        if (bytes != null && bytes.isNotEmpty) {
          return Image.memory(
            bytes,
            fit: BoxFit.cover,
            filterQuality: FilterQuality.low,
            errorBuilder: (_, _, _) => _buildMissingPreviewTile(context),
          );
        }

        return _buildMissingPreviewTile(context);
      },
    );
  }
}

Widget _buildMissingPreviewTile(
  BuildContext context, {
  Color? color,
  IconData icon = Icons.broken_image_outlined,
}) {
  final ColorScheme scheme = Theme.of(context).colorScheme;
  return Container(
    color: color ?? scheme.surfaceContainerHigh,
    child: Icon(icon, color: scheme.onSurfaceVariant),
  );
}

class _CloudViewer extends StatefulWidget {
  const _CloudViewer({required this.item, required this.controller});

  final BackupItem item;
  final DashboardController controller;

  @override
  State<_CloudViewer> createState() => _CloudViewerState();
}

class _CloudViewerState extends State<_CloudViewer> {
  Uint8List? _bytes;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final CloudMediaRef? cloud = widget.item.cloud;
    if (cloud == null) {
      if (!mounted) {
        return;
      }
      setState(() {
        _loading = false;
      });
      return;
    }
    try {
      final Uint8List? bytes = await widget.controller.loadCloudPreview(
        cloud.document,
      );
      if (!mounted) {
        return;
      }
      setState(() {
        _bytes = bytes;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) {
        return;
      }
      setState(() {
        _loading = false;
      });
    }
  }

  Future<void> _download() async {
    final CloudMediaRef? cloud = widget.item.cloud;
    if (cloud == null) {
      return;
    }
    await widget.controller.downloadCloudItem(cloud.document);
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Downloaded from Telegram cloud')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final Color viewerBg = scheme.surface;
    final Color viewerFg = scheme.onSurface;
    final Color appBarBg = Color.alphaBlend(
      scheme.surface.withValues(alpha: 0.94),
      viewerBg,
    );
    final CloudMediaRef? cloud = widget.item.cloud;
    final String heroTag = 'media:${widget.item.id}';
    return Scaffold(
      backgroundColor: viewerBg,
      appBar: AppBar(
        backgroundColor: appBarBg,
        foregroundColor: viewerFg,
        title: Text(
          cloud == null || cloud.fileName.isEmpty ? 'Cloud item' : cloud.fileName,
          style: TextStyle(color: viewerFg),
        ),
        actions: <Widget>[
          IconButton(
            icon: const Icon(Icons.download_outlined),
            onPressed: cloud == null ? null : _download,
            tooltip: 'Download original',
          ),
        ],
      ),
      body: Center(
        child: _loading
            ? CircularProgressIndicator(color: scheme.primary)
            : cloud == null
            ? Text(
                'Cloud item is unavailable',
                style: TextStyle(color: viewerFg),
              )
            : _bytes == null
            ? Text(
                'Could not load cloud preview',
                style: TextStyle(color: viewerFg),
              )
            : InteractiveViewer(
                minScale: 0.5,
                maxScale: 4,
                child: Hero(
                  tag: heroTag,
                  child: Image.memory(_bytes!, fit: BoxFit.contain),
                ),
              ),
      ),
    );
  }
}

class _MediaViewer extends StatefulWidget {
  const _MediaViewer({
    required this.asset,
    required this.controller,
    this.heroTag,
  });

  final AssetEntity asset;
  final DashboardController controller;
  final String? heroTag;

  @override
  State<_MediaViewer> createState() => _MediaViewerState();
}

class _MediaViewerState extends State<_MediaViewer> {
  Uint8List? _imageData;
  bool _isLoading = true;
  bool _isBackingUp = false;

  @override
  void initState() {
    super.initState();
    _loadMedia();
  }

  Future<void> _loadMedia() async {
    try {
      Uint8List? data;
      try {
        data = await widget.asset
            .thumbnailDataWithSize(
              const ThumbnailSize(1200, 1200),
              quality: 90,
            )
            .timeout(const Duration(seconds: 3));
      } catch (_) {}
      data ??= await widget.asset.originBytes.timeout(
        const Duration(seconds: 3),
        onTimeout: () => null,
      );

      if (!mounted) {
        return;
      }
      setState(() {
        _imageData = data;
        _isLoading = false;
      });
    } catch (_) {
      if (!mounted) {
        return;
      }
      setState(() {
        _isLoading = false;
      });
    }
  }

  Future<void> _backupNow() async {
    setState(() {
      _isBackingUp = true;
    });

    try {
      final File? file = await widget.asset.file;
      if (file == null) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Could not access file')),
          );
        }
        return;
      }

      final BackupCandidate candidate = BackupCandidate(
        localId: widget.asset.id,
        uri: file.path,
        mediaType: widget.asset.type == AssetType.video
            ? MediaType.video
            : MediaType.photo,
        sizeBytes: await file.length(),
        createdAt: widget.asset.createDateTime,
        sha256: '',
      );

      await widget.controller.uploadSingleItem(candidate);
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Backup started')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Backup failed: $e')));
      }
    } finally {
      if (mounted) {
        setState(() {
          _isBackingUp = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final Color viewerBg = scheme.surface;
    final Color viewerFg = scheme.onSurface;
    final Color appBarBg = Color.alphaBlend(
      scheme.surface.withValues(alpha: 0.94),
      viewerBg,
    );
    return Scaffold(
      backgroundColor: viewerBg,
      appBar: AppBar(
        backgroundColor: appBarBg,
        foregroundColor: viewerFg,
        title: Text(
          widget.asset.createDateTime.toString().split('.').first,
          style: TextStyle(color: viewerFg),
        ),
        actions: <Widget>[
          IconButton(
            icon: _isBackingUp
                ? SizedBox(
                    width: 24,
                    height: 24,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: scheme.primary,
                    ),
                  )
                : const Icon(Icons.cloud_upload),
            onPressed: _isBackingUp ? null : _backupNow,
            tooltip: 'Backup to Telegram',
          ),
        ],
      ),
      body: Center(
        child: _isLoading
            ? CircularProgressIndicator(color: scheme.primary)
            : _imageData != null
            ? InteractiveViewer(
                minScale: 0.5,
                maxScale: 4,
                child: widget.heroTag == null
                    ? Image.memory(_imageData!, fit: BoxFit.contain)
                    : Hero(
                        tag: widget.heroTag!,
                        child: Image.memory(_imageData!, fit: BoxFit.contain),
                      ),
              )
            : Text(
                'Could not load media',
                style: TextStyle(color: viewerFg),
              ),
      ),
    );
  }
}
