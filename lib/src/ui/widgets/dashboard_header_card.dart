import 'package:flutter/material.dart';

class DashboardHeaderCard extends StatelessWidget {
  const DashboardHeaderCard({
    required this.hasAuth,
    required this.needsRestorePrompt,
    required this.primaryActionLabel,
    required this.successRatio,
    super.key,
  });

  final bool hasAuth;
  final bool needsRestorePrompt;
  final String primaryActionLabel;
  final double successRatio;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              'Backup Dashboard',
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: <Widget>[
                _StatusChip(
                  label: hasAuth ? 'Authenticated' : 'Login required',
                  icon: hasAuth ? Icons.verified_user : Icons.lock_outline,
                  color: hasAuth ? Colors.green : Colors.orange,
                ),
                _StatusChip(
                  label: needsRestorePrompt ? 'Restore suggested' : 'Restore ok',
                  icon: needsRestorePrompt
                      ? Icons.restore_page_outlined
                      : Icons.cloud_done_outlined,
                  color: needsRestorePrompt ? Colors.orange : Colors.blue,
                ),
                _StatusChip(
                  label: 'Next: $primaryActionLabel',
                  icon: Icons.play_circle_outline,
                  color: theme.colorScheme.primary,
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text('Success ratio ${(successRatio * 100).toStringAsFixed(0)}%'),
          ],
        ),
      ),
    );
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({
    required this.label,
    required this.icon,
    required this.color,
  });

  final String label;
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(icon, size: 14, color: color),
          const SizedBox(width: 6),
          Text(
            label,
            style: TextStyle(color: color, fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }
}
