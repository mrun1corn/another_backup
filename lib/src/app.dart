import 'dart:async';

import 'package:flutter/material.dart';

import 'bootstrap.dart';
import 'ui/app_theme.dart';
import 'ui/controllers/dashboard_controller.dart';
import 'ui/controllers/settings_controller.dart';
import 'ui/home_page.dart';

class BackupApp extends StatefulWidget {
  const BackupApp({required this.services, super.key});

  final AppServices services;

  @override
  State<BackupApp> createState() => _BackupAppState();
}

class _BackupAppState extends State<BackupApp> {
  late final DashboardController _dashboardController;
  late final SettingsController _settingsController;

  @override
  void initState() {
    super.initState();
    _dashboardController = DashboardController(widget.services);
    _settingsController = SettingsController(
      widget.services,
      onAuthChanged: (_) {
        unawaited(_dashboardController.refreshAuthState());
      },
      onSettingsChanged: (_) {
        unawaited(_dashboardController.refreshSettings());
      },
      onSyncRequested: ({bool force = false, bool userInitiated = false}) {
        return _dashboardController.maybeRunAutoSmartSync(
          force: force,
          userInitiated: userInitiated,
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _settingsController,
      builder: (BuildContext context, _) {
        return MaterialApp(
          title: 'Another Backup',
          theme: AppTheme.light(),
          darkTheme: AppTheme.dark(),
          themeMode: _settingsController.themeMode,
          home: _BootstrapPage(
            dashboardController: _dashboardController,
            settingsController: _settingsController,
          ),
        );
      },
    );
  }
}

class _BootstrapPage extends StatefulWidget {
  const _BootstrapPage({
    required this.dashboardController,
    required this.settingsController,
  });

  final DashboardController dashboardController;
  final SettingsController settingsController;

  @override
  State<_BootstrapPage> createState() => _BootstrapPageState();
}

class _BootstrapPageState extends State<_BootstrapPage>
    with WidgetsBindingObserver {
  Object? _initError;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_initializeControllers());
  }

  Future<void> _initializeControllers() async {
    try {
      await widget.dashboardController.initialize();
      await widget.settingsController.initialize();
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _initError = error;
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.settingsController.dispose();
    widget.dashboardController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(widget.dashboardController.onAppResumed());
      unawaited(widget.settingsController.onAppResumed());
    }
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: <Widget>[
        HomePage(
          controller: widget.dashboardController,
          settingsController: widget.settingsController,
        ),
        if (_initError != null)
          Positioned(
            left: 12,
            right: 12,
            bottom: 12,
            child: Material(
              borderRadius: BorderRadius.circular(12),
              color: Theme.of(context).colorScheme.errorContainer,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Text(
                  'Startup error: $_initError',
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onErrorContainer,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
