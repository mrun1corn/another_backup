import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:t_new/src/ui/backup_theme.dart';
import 'package:t_new/src/ui/ui_status.dart';
import 'package:t_new/src/ui/widgets/quick_actions_card.dart';
import 'package:t_new/src/ui/widgets/status_banner.dart';

void main() {
  ThemeData themeData() {
    return ThemeData(
      useMaterial3: true,
      extensions: const <ThemeExtension<dynamic>>[
        BackupSemanticColors(
          infoBg: Color(0xFFE8F1FF),
          infoFg: Color(0xFF0F4C9F),
          successBg: Color(0xFFE8F8EC),
          successFg: Color(0xFF1D7A34),
          warnBg: Color(0xFFFFF4E5),
          warnFg: Color(0xFF9A5B00),
          errorBg: Color(0xFFFFEBEE),
          errorFg: Color(0xFFB3261E),
        ),
      ],
    );
  }

  testWidgets('StatusBanner renders message and hint', (
    WidgetTester tester,
  ) async {
    const BackupUiEvent event = BackupUiEvent(
      kind: UiStatusKind.warn,
      message: 'Paused for constraints',
      actionHint: 'Connect to Wi-Fi and power.',
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: themeData(),
        home: const Scaffold(body: StatusBanner(event: event)),
      ),
    );

    expect(find.text('Paused for constraints'), findsOneWidget);
    expect(find.text('Connect to Wi-Fi and power.'), findsOneWidget);
  });

  testWidgets('QuickActionsCard shows dynamic primary label', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: QuickActionsCard(
            loading: false,
            primaryLabel: 'Restore Status',
            onPrimary: () {},
            onRefresh: () {},
            onReconcile: () {},
            onOpenSettings: () {},
            onOpenAlbums: () {},
          ),
        ),
      ),
    );

    expect(find.text('Restore Status'), findsOneWidget);
    expect(find.text('Refresh'), findsOneWidget);
    expect(find.text('Smart Sync'), findsOneWidget);
  });
}
