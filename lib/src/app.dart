import 'package:flutter/material.dart';

import 'bootstrap.dart';
import 'ui/backup_theme.dart';
import 'ui/app_controller.dart';
import 'ui/home_page.dart';

class BackupApp extends StatelessWidget {
  const BackupApp({required this.services, super.key});

  final AppServices services;

  @override
  Widget build(BuildContext context) {
    final AppController controller = AppController(services);

    return MaterialApp(
      title: 'Telegram Backup',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF0088CC)),
        useMaterial3: true,
        cardTheme: const CardThemeData(
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.all(Radius.circular(16)),
          ),
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
        ),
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
      ),
      home: _BootstrapPage(controller: controller),
    );
  }
}

class _BootstrapPage extends StatefulWidget {
  const _BootstrapPage({required this.controller});

  final AppController controller;

  @override
  State<_BootstrapPage> createState() => _BootstrapPageState();
}

class _BootstrapPageState extends State<_BootstrapPage> {
  late final Future<void> _initFuture;

  @override
  void initState() {
    super.initState();
    _initFuture = widget.controller.initialize();
  }

  @override
  void dispose() {
    widget.controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<void>(
      future: _initFuture,
      builder: (BuildContext context, AsyncSnapshot<void> snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }

        return HomePage(controller: widget.controller);
      },
    );
  }
}
