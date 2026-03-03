import 'package:flutter/material.dart';

import '../workflow_models.dart';

class WorkflowStatusSheet extends StatelessWidget {
  const WorkflowStatusSheet({
    required this.state,
    required this.summary,
    required this.lastSmartSyncAt,
    required this.matched,
    required this.uploaded,
    required this.failed,
    required this.onOpenSettings,
    super.key,
  });

  final SmartWorkflowState state;
  final String summary;
  final DateTime? lastSmartSyncAt;
  final int matched;
  final int uploaded;
  final int failed;
  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              'Smart Workflow',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 8),
            Text(summary),
            const SizedBox(height: 12),
            Text('State: ${state.name}'),
            if (lastSmartSyncAt != null)
              Text(
                'Last sync: ${lastSmartSyncAt!.toLocal().toString().split('.').first}',
              ),
            const SizedBox(height: 8),
            Text('Matched local: $matched'),
            Text('Uploaded: $uploaded'),
            Text('Failed: $failed'),
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerRight,
              child: OutlinedButton.icon(
                onPressed: onOpenSettings,
                icon: const Icon(Icons.settings_outlined),
                label: const Text('Open Settings'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
