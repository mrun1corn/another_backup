import 'package:flutter/material.dart';

import '../workflow_models.dart';

class ConstraintPromptCard extends StatelessWidget {
  const ConstraintPromptCard({
    required this.hint,
    required this.onAllowBackground,
    required this.onDisableRequireCharging,
    required this.onDismiss,
    super.key,
  });

  final ConstraintHint? hint;
  final VoidCallback onAllowBackground;
  final VoidCallback onDisableRequireCharging;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final List<String> blockers = <String>[];
    if (hint != null) {
      if (hint!.requiresWifi && !hint!.onWifi) {
        blockers.add('Wi-Fi');
      }
      if (hint!.requiresCharging && !hint!.isCharging) {
        blockers.add('charging');
      }
    }
    final String title = blockers.isEmpty
        ? 'Background sync is waiting for policy constraints.'
        : 'Background sync is waiting for ${blockers.join(' + ')}.';

    return Card(
      color: Colors.amber.shade50,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(title, style: Theme.of(context).textTheme.bodyMedium),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: <Widget>[
                FilledButton(
                  onPressed: onAllowBackground,
                  child: const Text('Allow background'),
                ),
                OutlinedButton(
                  onPressed: onDisableRequireCharging,
                  child: const Text('Disable require charging'),
                ),
                TextButton(
                  onPressed: onDismiss,
                  child: const Text('Use current policy'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
