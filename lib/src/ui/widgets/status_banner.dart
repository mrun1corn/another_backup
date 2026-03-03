import 'package:flutter/material.dart';

import '../backup_theme.dart';
import '../ui_status.dart';

class StatusBanner extends StatelessWidget {
  const StatusBanner({required this.event, super.key});

  final BackupUiEvent? event;

  @override
  Widget build(BuildContext context) {
    final BackupUiEvent? currentEvent = event;
    if (currentEvent == null) {
      return const SizedBox.shrink();
    }

    final ThemeData theme = Theme.of(context);
    final BackupSemanticColors? semanticColors =
        theme.extension<BackupSemanticColors>();
    final Color bg;
    final Color fg;
    final IconData icon;
    switch (currentEvent.kind) {
      case UiStatusKind.info:
        bg = semanticColors?.infoBg ?? const Color(0xFFEAF2FF);
        fg = semanticColors?.infoFg ?? const Color(0xFF0B3D91);
        icon = Icons.info_outline;
      case UiStatusKind.success:
        bg = semanticColors?.successBg ?? const Color(0xFFE9F7EF);
        fg = semanticColors?.successFg ?? const Color(0xFF1E7A3B);
        icon = Icons.check_circle_outline;
      case UiStatusKind.warn:
        bg = semanticColors?.warnBg ?? const Color(0xFFFFF4E5);
        fg = semanticColors?.warnFg ?? const Color(0xFF8A4B08);
        icon = Icons.warning_amber_outlined;
      case UiStatusKind.error:
        bg = semanticColors?.errorBg ?? const Color(0xFFFDECEC);
        fg = semanticColors?.errorFg ?? const Color(0xFFA32020);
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
                  currentEvent.message,
                  style: TextStyle(color: fg, fontWeight: FontWeight.w600),
                ),
                if (currentEvent.actionHint != null) ...<Widget>[
                  const SizedBox(height: 4),
                  Text(
                    currentEvent.actionHint!,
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
