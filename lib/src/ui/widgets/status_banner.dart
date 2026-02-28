import 'package:flutter/material.dart';

import '../backup_theme.dart';
import '../ui_status.dart';

class StatusBanner extends StatelessWidget {
  const StatusBanner({required this.event, super.key});

  final BackupUiEvent? event;

  @override
  Widget build(BuildContext context) {
    if (event == null) {
      return const SizedBox.shrink();
    }

    final BackupSemanticColors colors =
        Theme.of(context).extension<BackupSemanticColors>()!;
    final Color bg;
    final Color fg;
    final IconData icon;
    switch (event!.kind) {
      case UiStatusKind.info:
        bg = colors.infoBg;
        fg = colors.infoFg;
        icon = Icons.info_outline;
      case UiStatusKind.success:
        bg = colors.successBg;
        fg = colors.successFg;
        icon = Icons.check_circle_outline;
      case UiStatusKind.warn:
        bg = colors.warnBg;
        fg = colors.warnFg;
        icon = Icons.warning_amber_outlined;
      case UiStatusKind.error:
        bg = colors.errorBg;
        fg = colors.errorFg;
        icon = Icons.error_outline;
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(icon, size: 18, color: fg),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  event!.message,
                  style: TextStyle(color: fg, fontWeight: FontWeight.w600),
                ),
                if (event!.actionHint != null) ...<Widget>[
                  const SizedBox(height: 4),
                  Text(
                    event!.actionHint!,
                    style: TextStyle(color: fg.withValues(alpha: 0.85)),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
