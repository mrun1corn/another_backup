import 'package:flutter/material.dart';

import '../workflow_models.dart';

class WorkflowStatusIcon extends StatelessWidget {
  const WorkflowStatusIcon({
    required this.state,
    required this.onTap,
    super.key,
  });

  final SmartWorkflowState state;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ({IconData icon, Color color}) visual = _visualFor(state, context);
    return IconButton(
      onPressed: onTap,
      tooltip: 'Sync status',
      icon: Container(
        width: 28,
        height: 28,
        decoration: BoxDecoration(
          color: visual.color.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Icon(visual.icon, color: visual.color, size: 18),
      ),
    );
  }

  ({IconData icon, Color color}) _visualFor(
    SmartWorkflowState state,
    BuildContext context,
  ) {
    switch (state) {
      case SmartWorkflowState.syncing:
        return (icon: Icons.sync, color: Colors.blue);
      case SmartWorkflowState.healthy:
        return (icon: Icons.cloud_done, color: Colors.green);
      case SmartWorkflowState.deferredConstraints:
        return (icon: Icons.cloud_off, color: Colors.orange);
      case SmartWorkflowState.error:
        return (icon: Icons.error_outline, color: Colors.red);
      case SmartWorkflowState.authRequired:
        return (
          icon: Icons.lock_outline,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        );
      case SmartWorkflowState.idle:
        return (
          icon: Icons.cloud_queue,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        );
    }
  }
}
