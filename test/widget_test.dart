import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('renders bootstrap placeholder', (WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: Text('Telegram Backup'))),
    );

    expect(find.text('Telegram Backup'), findsOneWidget);
  });
}
