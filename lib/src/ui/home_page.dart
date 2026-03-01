import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:photo_manager/photo_manager.dart';

import '../domain/models.dart';
import 'app_controller.dart';
import 'settings_page.dart';
import 'widgets/backup_health_card.dart';
import 'widgets/dashboard_header_card.dart';
import 'widgets/quick_actions_card.dart';
import 'widgets/queue_breakdown_card.dart';
import 'widgets/status_banner.dart';

class HomePage extends StatefulWidget {
  const HomePage({required this.controller, super.key});

  final AppController controller;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final ScrollController _scrollController = ScrollController();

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
    if (mounted) {
      setState(() {});
    }
  }

  void _onScroll() {
    if (!_scrollController.hasClients) {
      return;
    }
    final double threshold = 300;
    final bool nearBottom =
        _scrollController.position.pixels >=
        (_scrollController.position.maxScrollExtent - threshold);
    if (nearBottom) {
      widget.controller.loadMoreAssets();
    }
  }

  void _openViewer(AssetEntity asset) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (BuildContext context) =>
            _MediaViewer(asset: asset, controller: widget.controller),
      ),
    );
  }

  Future<void> _showAlbumsBottomSheet() async {
    final AppController controller = widget.controller;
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

  @override
  Widget build(BuildContext context) {
    final AppController controller = widget.controller;
    final List<AssetEntity> assets = controller.assets;
    final Map<String, JobStatus> statusMap = controller.idToStatus;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Another Backup'),
        actions: <Widget>[
          IconButton(
            icon: Icon(
              controller.sortNewestFirst
                  ? Icons.arrow_downward
                  : Icons.arrow_upward,
            ),
            onPressed: () {
              controller.setSortNewestFirst(!controller.sortNewestFirst);
            },
            tooltip: controller.sortNewestFirst ? 'Newest first' : 'Oldest first',
          ),
          IconButton(
            icon: const Icon(Icons.settings_outlined),
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (BuildContext context) =>
                      SettingsPage(controller: controller),
                ),
              );
            },
          ),
        ],
      ),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: controller.refreshDashboard,
          child: ListView(
            controller: _scrollController,
            padding: const EdgeInsets.all(12),
            children: <Widget>[
              StatusBanner(event: controller.lastUiEvent),
              if (controller.lastUiEvent != null) const SizedBox(height: 12),
              DashboardHeaderCard(
                hasAuth: controller.hasAuth,
                needsRestorePrompt: controller.needsRestorePrompt,
                primaryActionLabel: controller.primaryActionLabel,
                successRatio: controller.successRatio,
              ),
              const SizedBox(height: 12),
              BackupHealthCard(
                hasFailures: controller.hasFailures,
                hasQueued: controller.hasQueued,
                needsRestore: controller.needsRestorePrompt,
              ),
              const SizedBox(height: 12),
              QuickActionsCard(
                loading: controller.loading,
                primaryLabel: controller.primaryActionLabel,
                onPrimary: controller.runPrimaryAction,
                onRefresh: controller.refreshDashboard,
                onReconcile: controller.reconcileBackupsNow,
                onOpenSettings: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (BuildContext context) =>
                          SettingsPage(controller: controller),
                    ),
                  );
                },
                onOpenAlbums: _showAlbumsBottomSheet,
              ),
              const SizedBox(height: 12),
              QueueBreakdownCard(state: controller.jobState),
              const SizedBox(height: 12),
              _MediaPreviewSection(
                assets: assets,
                statusMap: statusMap,
                hasMoreAssets: controller.hasMoreAssets,
                loadingMoreAssets: controller.loadingMoreAssets,
                onOpenViewer: _openViewer,
                onSelectAlbum: _showAlbumsBottomSheet,
                onLoadMore: controller.loadMoreAssets,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MediaPreviewSection extends StatelessWidget {
  const _MediaPreviewSection({
    required this.assets,
    required this.statusMap,
    required this.hasMoreAssets,
    required this.loadingMoreAssets,
    required this.onOpenViewer,
    required this.onSelectAlbum,
    required this.onLoadMore,
  });

  final List<AssetEntity> assets;
  final Map<String, JobStatus> statusMap;
  final bool hasMoreAssets;
  final bool loadingMoreAssets;
  final ValueChanged<AssetEntity> onOpenViewer;
  final VoidCallback onSelectAlbum;
  final VoidCallback onLoadMore;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Text('Media Preview', style: Theme.of(context).textTheme.titleMedium),
                const Spacer(),
                TextButton.icon(
                  onPressed: onSelectAlbum,
                  icon: const Icon(Icons.photo_library_outlined),
                  label: const Text('Albums'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (assets.isEmpty)
              Column(
                children: <Widget>[
                  const SizedBox(height: 18),
                  const Icon(Icons.photo_outlined, size: 42),
                  const SizedBox(height: 8),
                  const Text('No media loaded yet.'),
                  const SizedBox(height: 4),
                  Text(
                    'Pull to refresh or choose another album.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 18),
                ],
              )
            else
              GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                padding: EdgeInsets.zero,
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 3,
                  crossAxisSpacing: 6,
                  mainAxisSpacing: 6,
                ),
                itemCount: assets.length,
                itemBuilder: (BuildContext context, int index) {
                  final AssetEntity asset = assets[index];
                  final JobStatus? status = statusMap[asset.id];
                  return GestureDetector(
                    onTap: () => onOpenViewer(asset),
                    child: _MediaGridItem(asset: asset, status: status),
                  );
                },
              ),
            const SizedBox(height: 8),
            if (loadingMoreAssets)
              const Center(
                child: Padding(
                  padding: EdgeInsets.symmetric(vertical: 10),
                  child: SizedBox(
                    height: 20,
                    width: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                ),
              )
            else if (hasMoreAssets)
              Center(
                child: TextButton(
                  onPressed: onLoadMore,
                  child: const Text('Load more'),
                ),
              )
            else if (assets.isNotEmpty)
              Text(
                'End of media list',
                style: Theme.of(context).textTheme.bodySmall,
              ),
          ],
        ),
      ),
    );
  }
}

class _MediaGridItem extends StatelessWidget {
  const _MediaGridItem({required this.asset, this.status});

  final AssetEntity asset;
  final JobStatus? status;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        FutureBuilder<Uint8List?>(
          future: asset.thumbnailDataWithSize(const ThumbnailSize.square(200)),
          builder: (BuildContext context, AsyncSnapshot<Uint8List?> snapshot) {
            if (snapshot.hasData && snapshot.data != null) {
              return ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Image.memory(snapshot.data!, fit: BoxFit.cover),
              );
            }
            return Container(
              decoration: BoxDecoration(
                color: Colors.grey.shade200,
                borderRadius: BorderRadius.circular(10),
              ),
            );
          },
        ),
        if (asset.type == AssetType.video)
          const Center(
            child: Icon(Icons.play_circle_outline, color: Colors.white, size: 28),
          ),
        Positioned(
          top: 4,
          right: 4,
          child: _StatusIndicator(status: status),
        ),
      ],
    );
  }
}

class _StatusIndicator extends StatelessWidget {
  const _StatusIndicator({this.status});

  final JobStatus? status;

  @override
  Widget build(BuildContext context) {
    IconData icon = Icons.cloud_off;
    Color color = Colors.white.withValues(alpha: 0.7);

    if (status == JobStatus.succeeded) {
      icon = Icons.check_circle;
      color = Colors.green;
    } else if (status == JobStatus.uploading) {
      icon = Icons.cloud_upload;
      color = Colors.blue;
    } else if (status == JobStatus.queued) {
      icon = Icons.access_time;
      color = Colors.orange;
    } else if (status == JobStatus.failed) {
      icon = Icons.error;
      color = Colors.red;
    } else if (status == JobStatus.paused) {
      icon = Icons.pause_circle_filled;
      color = Colors.grey;
    }

    return Container(
      decoration: BoxDecoration(
        color: Colors.black26,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Icon(icon, color: color, size: 18),
    );
  }
}

class _MediaViewer extends StatefulWidget {
  const _MediaViewer({required this.asset, required this.controller});

  final AssetEntity asset;
  final AppController controller;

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
      final Uint8List? data = await widget.asset.thumbnailDataWithSize(
        const ThumbnailSize(1200, 1200),
        quality: 90,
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
      final file = await widget.asset.file;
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
        mediaType:
            widget.asset.type == AssetType.video ? MediaType.video : MediaType.photo,
        sizeBytes: await file.length(),
        createdAt: widget.asset.createDateTime,
        sha256: '',
      );

      await widget.controller.uploadSingleItem(candidate);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Backup started')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Backup failed: $e')),
        );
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
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(
          widget.asset.createDateTime.toString().split('.').first,
          style: const TextStyle(color: Colors.white),
        ),
        actions: <Widget>[
          IconButton(
            icon: _isBackingUp
                ? const SizedBox(
                    width: 24,
                    height: 24,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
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
            ? const CircularProgressIndicator(color: Colors.white)
            : _imageData != null
                ? InteractiveViewer(
                    minScale: 0.5,
                    maxScale: 4,
                    child: Image.memory(_imageData!, fit: BoxFit.contain),
                  )
                : const Text(
                    'Could not load media',
                    style: TextStyle(color: Colors.white),
                  ),
      ),
    );
  }
}
