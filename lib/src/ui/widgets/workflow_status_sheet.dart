import 'package:flutter/material.dart';

import '../workflow_models.dart';

class WorkflowStatusSheet extends StatelessWidget {
  const WorkflowStatusSheet({
    required this.state,
    required this.summary,
    required this.progress,
    required this.lastSmartSyncAt,
    required this.matched,
    required this.uploaded,
    required this.failed,
    required this.showRestoreCta,
    required this.onRestoreNow,
    required this.onRestoreLater,
    required this.onSyncNow,
    required this.onOpenAlbums,
    required this.onDisableRequireCharging,
    required this.onAllowBackground,
    required this.onOpenSettings,
    this.constraintHint,
    super.key,
  });

  final SmartWorkflowState state;
  final String summary;
  final SyncProgress progress;
  final DateTime? lastSmartSyncAt;
  final int matched;
  final int uploaded;
  final int failed;
  final ConstraintHint? constraintHint;
  final bool showRestoreCta;
  final VoidCallback onRestoreNow;
  final VoidCallback onRestoreLater;
  final VoidCallback onSyncNow;
  final VoidCallback onOpenAlbums;
  final VoidCallback onDisableRequireCharging;
  final VoidCallback onAllowBackground;
  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final bool showProgress =
        state == SmartWorkflowState.syncing ||
        progress.phase == SyncPhase.scanning ||
        progress.phase == SyncPhase.uploading ||
        progress.phase == SyncPhase.deferred;

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                _StateChip(state: state),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    summary,
                    style: theme.textTheme.bodyMedium,
                  ),
                ),
              ],
            ),
            if (showProgress) ...<Widget>[
              const SizedBox(height: 14),
              Text(
                progress.label,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 6),
              LinearProgressIndicator(
                value: progress.indeterminate ? null : progress.fraction,
                minHeight: 8,
                borderRadius: BorderRadius.circular(999),
              ),
            ],
            const SizedBox(height: 14),
            Container(
              width: double.infinity,
              decoration: BoxDecoration(
                color: scheme.surfaceContainer,
                borderRadius: BorderRadius.circular(12),
              ),
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  if (lastSmartSyncAt != null)
                    Text(
                      'Last sync: ${lastSmartSyncAt!.toLocal().toString().split('.').first}',
                      style: theme.textTheme.bodySmall,
                    ),
                  Text('Matched local: $matched', style: theme.textTheme.bodySmall),
                  Text('Uploaded: $uploaded', style: theme.textTheme.bodySmall),
                  Text('Failed: $failed', style: theme.textTheme.bodySmall),
                ],
              ),
            ),
            if (constraintHint != null &&
                state == SmartWorkflowState.deferredConstraints) ...<Widget>[
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                decoration: BoxDecoration(
                  color: scheme.secondaryContainer,
                  borderRadius: BorderRadius.circular(12),
                ),
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      'Uploads are deferred by constraints.',
                      style: theme.textTheme.titleSmall?.copyWith(
                        color: scheme.onSecondaryContainer,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      _constraintText(constraintHint!),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onSecondaryContainer,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: <Widget>[
                        FilledButton.tonal(
                          onPressed: onAllowBackground,
                          child: const Text('Allow background'),
                        ),
                        OutlinedButton(
                          onPressed: onDisableRequireCharging,
                          child: const Text('Disable charging requirement'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
            if (showRestoreCta) ...<Widget>[
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                decoration: BoxDecoration(
                  color: scheme.tertiaryContainer,
                  borderRadius: BorderRadius.circular(12),
                ),
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      'Restore backup status',
                      style: theme.textTheme.titleSmall?.copyWith(
                        color: scheme.onTertiaryContainer,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Cloud items are available while local markers are missing.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onTertiaryContainer,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: <Widget>[
                        FilledButton(
                          onPressed: onRestoreNow,
                          child: const Text('Restore now'),
                        ),
                        OutlinedButton(
                          onPressed: onRestoreLater,
                          child: const Text('Later'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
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
                  onPressed: onOpenAlbums,
                  icon: const Icon(Icons.collections_bookmark_outlined),
                  label: const Text('Albums'),
                ),
                OutlinedButton.icon(
                  onPressed: onOpenSettings,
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

  String _constraintText(ConstraintHint hint) {
    final List<String> blockers = <String>[];
    if (hint.requiresWifi && !hint.onWifi) {
      blockers.add('Wi-Fi');
    }
    if (hint.requiresCharging && !hint.isCharging) {
      blockers.add('charging');
    }
    if (blockers.isEmpty) {
      return 'Waiting for policy conditions.';
    }
    return 'Waiting for ${blockers.join(' + ')}.';
  }
}

class _StateChip extends StatelessWidget {
  const _StateChip({required this.state});

  final SmartWorkflowState state;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final ({IconData icon, String label, Color fg, Color bg}) visual = switch (state) {
      SmartWorkflowState.syncing => (
          icon: Icons.sync,
          label: 'Syncing',
          fg: scheme.onPrimaryContainer,
          bg: scheme.primaryContainer,
        ),
      SmartWorkflowState.healthy => (
          icon: Icons.cloud_done,
          label: 'Healthy',
          fg: scheme.onTertiaryContainer,
          bg: scheme.tertiaryContainer,
        ),
      SmartWorkflowState.deferredConstraints => (
          icon: Icons.cloud_off,
          label: 'Deferred',
          fg: scheme.onSecondaryContainer,
          bg: scheme.secondaryContainer,
        ),
      SmartWorkflowState.error => (
          icon: Icons.error_outline,
          label: 'Error',
          fg: scheme.onErrorContainer,
          bg: scheme.errorContainer,
        ),
      SmartWorkflowState.authRequired => (
          icon: Icons.lock_outline,
          label: 'Auth needed',
          fg: scheme.onSurfaceVariant,
          bg: scheme.surfaceContainerHigh,
        ),
      SmartWorkflowState.idle => (
          icon: Icons.cloud_queue,
          label: 'Idle',
          fg: scheme.onSurfaceVariant,
          bg: scheme.surfaceContainerHigh,
        ),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: visual.bg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(visual.icon, size: 14, color: visual.fg),
          const SizedBox(width: 6),
          Text(
            visual.label,
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
              color: visual.fg,
            ),
          ),
        ],
      ),
    );
  }
}
