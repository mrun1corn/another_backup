import 'package:flutter/material.dart';

import '../../domain/models.dart';

class QueueBreakdownCard extends StatelessWidget {
  const QueueBreakdownCard({required this.state, super.key});

  final UploadJobState state;

  @override
  Widget build(BuildContext context) {
    final int total =
        state.queued + state.uploading + state.succeeded + state.failed + state.paused;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text('Queue Breakdown', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: <Widget>[
                _CountChip('Queued', state.queued, Colors.orange),
                _CountChip('Uploading', state.uploading, Colors.blue),
                _CountChip('Succeeded', state.succeeded, Colors.green),
                _CountChip('Failed', state.failed, Colors.red),
                _CountChip('Paused', state.paused, Colors.grey),
              ],
            ),
            const SizedBox(height: 12),
            ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: SizedBox(
                height: 8,
                child: Row(
                  children: <Widget>[
                    _BarPart(count: state.succeeded, total: total, color: Colors.green),
                    _BarPart(count: state.uploading, total: total, color: Colors.blue),
                    _BarPart(count: state.queued, total: total, color: Colors.orange),
                    _BarPart(count: state.failed, total: total, color: Colors.red),
                    _BarPart(count: state.paused, total: total, color: Colors.grey),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CountChip extends StatelessWidget {
  const _CountChip(this.label, this.count, this.color);

  final String label;
  final int count;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        '$label $count',
        style: TextStyle(color: color, fontWeight: FontWeight.w600),
      ),
    );
  }
}

class _BarPart extends StatelessWidget {
  const _BarPart({
    required this.count,
    required this.total,
    required this.color,
  });

  final int count;
  final int total;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      flex: total == 0 ? 0 : count,
      child: total == 0 ? const SizedBox.shrink() : ColoredBox(color: color),
    );
  }
}
