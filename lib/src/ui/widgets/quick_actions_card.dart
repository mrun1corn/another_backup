import 'package:flutter/material.dart';

class QuickActionsCard extends StatelessWidget {
  const QuickActionsCard({
    required this.loading,
    required this.primaryLabel,
    required this.onPrimary,
    required this.onRefresh,
    required this.onReconcile,
    required this.onOpenSettings,
    required this.onOpenAlbums,
    super.key,
  });

  final bool loading;
  final String primaryLabel;
  final VoidCallback onPrimary;
  final VoidCallback onRefresh;
  final VoidCallback onReconcile;
  final VoidCallback onOpenSettings;
  final VoidCallback onOpenAlbums;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              'Quick Actions',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: loading ? null : onPrimary,
                icon: const Icon(Icons.play_arrow),
                label: Text(primaryLabel),
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: <Widget>[
                OutlinedButton.icon(
                  onPressed: loading ? null : onRefresh,
                  icon: const Icon(Icons.refresh),
                  label: const Text('Refresh'),
                ),
                OutlinedButton.icon(
                  onPressed: loading ? null : onReconcile,
                  icon: const Icon(Icons.sync),
                  label: const Text('Smart Sync'),
                ),
                OutlinedButton.icon(
                  onPressed: loading ? null : onOpenAlbums,
                  icon: const Icon(Icons.photo_library_outlined),
                  label: const Text('Albums'),
                ),
                OutlinedButton.icon(
                  onPressed: loading ? null : onOpenSettings,
                  icon: const Icon(Icons.settings_outlined),
                  label: const Text('Settings'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
