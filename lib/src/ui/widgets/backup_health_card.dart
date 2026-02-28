import 'package:flutter/material.dart';

class BackupHealthCard extends StatelessWidget {
  const BackupHealthCard({
    required this.hasFailures,
    required this.hasQueued,
    required this.needsRestore,
    super.key,
  });

  final bool hasFailures;
  final bool hasQueued;
  final bool needsRestore;

  @override
  Widget build(BuildContext context) {
    final String headline;
    final String detail;
    final Color color;

    if (needsRestore) {
      headline = 'Restore Recommended';
      detail = 'Cloud backups exist but local status needs rebuild.';
      color = Colors.orange;
    } else if (hasFailures) {
      headline = 'Attention Needed';
      detail = 'Some uploads failed. Retry to fix backup health.';
      color = Colors.red;
    } else if (hasQueued) {
      headline = 'In Progress';
      detail = 'Uploads are queued or running.';
      color = Colors.blue;
    } else {
      headline = 'Healthy';
      detail = 'No pending actions detected.';
      color = Colors.green;
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Icon(Icons.health_and_safety_outlined, color: color),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    headline,
                    style: TextStyle(fontWeight: FontWeight.w700, color: color),
                  ),
                  const SizedBox(height: 4),
                  Text(detail),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
