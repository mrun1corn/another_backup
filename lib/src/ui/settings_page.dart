import 'dart:async';

import 'package:flutter/material.dart';

import '../domain/models.dart';
import 'controllers/settings_controller.dart';
import 'widgets/status_banner.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({required this.controller, super.key});

  final SettingsController controller;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  final TextEditingController _phoneController = TextEditingController();
  final TextEditingController _codeController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_refresh);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_refresh);
    _phoneController.dispose();
    _codeController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  void _refresh() {
    if (mounted) {
      setState(() {});
    }
  }

  Future<void> _confirmClearMetadata() async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          title: const Text('Clear local metadata?'),
          content: const Text(
            'This removes local queue/checkpoint/cursor state. '
            'Telegram cloud files stay untouched.',
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: Theme.of(context).colorScheme.error,
                foregroundColor: Theme.of(context).colorScheme.onError,
              ),
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Clear'),
            ),
          ],
        );
      },
    );

    if (confirmed == true) {
      await widget.controller.clearLocalMetadata();
    }
  }

  Future<void> _openBackupAlbumPicker() async {
    final SettingsController controller = widget.controller;
    final List<BackupAlbumOption> options = await controller
        .loadBackupAlbumOptions();
    if (!mounted) {
      return;
    }

    final Set<String> selected = controller.settings.selectedBackupAlbumIds.toSet();

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (BuildContext context) {
        return StatefulBuilder(
          builder: (BuildContext context, StateSetter setSheetState) {
            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Text(
                      'Backup Albums',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Select albums to include in backup. Default is none selected.',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: <Widget>[
                        OutlinedButton(
                          onPressed: () => setSheetState(selected.clear),
                          child: const Text('Deselect all'),
                        ),
                        OutlinedButton(
                          onPressed: options.isEmpty
                              ? null
                              : () => setSheetState(() {
                                  selected
                                    ..clear()
                                    ..addAll(
                                      options.map((BackupAlbumOption o) => o.id),
                                    );
                                }),
                          child: const Text('Select all'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Flexible(
                      child: options.isEmpty
                          ? const Center(
                              child: Padding(
                                padding: EdgeInsets.all(12),
                                child: Text('No albums available.'),
                              ),
                            )
                          : ListView.builder(
                              shrinkWrap: true,
                              itemCount: options.length,
                              itemBuilder: (BuildContext context, int index) {
                                final BackupAlbumOption option = options[index];
                                final bool isSelected = selected.contains(option.id);
                                return CheckboxListTile(
                                  value: isSelected,
                                  dense: true,
                                  controlAffinity:
                                      ListTileControlAffinity.leading,
                                  title: Text(option.name),
                                  subtitle: Text('${option.assetCount} items'),
                                  onChanged: (bool? value) {
                                    setSheetState(() {
                                      if (value == true) {
                                        selected.add(option.id);
                                      } else {
                                        selected.remove(option.id);
                                      }
                                    });
                                  },
                                );
                              },
                            ),
                    ),
                    const SizedBox(height: 8),
                    FilledButton(
                      onPressed: () async {
                        await controller.updateSelectedBackupAlbums(
                          selected.toList(growable: false),
                        );
                        if (context.mounted) {
                          Navigator.of(context).pop();
                        }
                      },
                      child: Text('Save (${selected.length} selected)'),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final SettingsController controller = widget.controller;
    final BackupSettings settings = controller.settings;
    final AuthState authState = controller.authState;

    return Scaffold(
      appBar: AppBar(title: const Text('Backup Settings')),
      body: SafeArea(
        child: Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: <Color>[
                Theme.of(context).colorScheme.surface,
                Theme.of(context).colorScheme.surfaceContainerLow,
              ],
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
            ),
          ),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
            children: <Widget>[
              if (controller.lastUiEvent != null) ...<Widget>[
                StatusBanner(event: controller.lastUiEvent),
                const SizedBox(height: 12),
              ],
              _QuickStatusStrip(settings: settings, authState: authState),
              const SizedBox(height: 12),
              _AppearanceCard(
                current: settings.themePreference,
                loading: controller.loading,
                onChanged: controller.updateThemePreference,
              ),
              const SizedBox(height: 12),
              _SettingsHeader(
                authState: authState,
                loading: controller.loading,
                onRunSyncNow: () {
                  controller.maybeRunAutoSmartSync(
                    force: true,
                    userInitiated: true,
                  );
                },
              ),
              const SizedBox(height: 12),
              _AccountCard(
                authState: authState,
                loading: controller.loading,
                phoneController: _phoneController,
                codeController: _codeController,
                passwordController: _passwordController,
                onStartLogin: controller.startLogin,
                onSubmitCode: controller.submitCode,
                onSubmitPassword: controller.submitPassword,
                onLogout: controller.logout,
              ),
              const SizedBox(height: 12),
              _ConsentCard(
                accepted: settings.consentAccepted,
                loading: controller.loading,
                onChanged: (bool value) {
                  controller.updateSettings(
                    settings.copyWith(
                      consentAccepted: value,
                      autoBackupEnabled: value
                          ? settings.autoBackupEnabled
                          : false,
                    ),
                  );
                },
              ),
              const SizedBox(height: 12),
              _PolicyCard(
                settings: settings,
                loading: controller.loading,
                onChanged: controller.updateSettings,
                onManageAlbums: _openBackupAlbumPicker,
              ),
              const SizedBox(height: 12),
              _MaintenanceCard(
                loading: controller.loading,
                onRunSyncNow: () {
                  controller.maybeRunAutoSmartSync(
                    force: true,
                    userInitiated: true,
                  );
                },
                onClearMetadata: _confirmClearMetadata,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SettingsHeader extends StatelessWidget {
  const _SettingsHeader({
    required this.authState,
    required this.loading,
    required this.onRunSyncNow,
  });

  final AuthState authState;
  final bool loading;
  final VoidCallback onRunSyncNow;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final String authLabel = switch (authState.stage) {
      AuthStage.loggedOut => 'Logged out',
      AuthStage.awaitingCode => 'Waiting for code',
      AuthStage.awaitingPassword => 'Waiting for password',
      AuthStage.authorized => 'Authorized',
    };

    return _SettingsSectionCard(
      color: scheme.primaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              'Cloud Backup Control',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                color: scheme.onPrimaryContainer,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Account: $authLabel',
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: scheme.onPrimaryContainer,
              ),
            ),
            if (authState.phoneNumber != null) ...<Widget>[
              const SizedBox(height: 2),
              Text(
                'Phone: ${authState.phoneNumber}',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: scheme.onPrimaryContainer.withValues(alpha: 0.88),
                ),
              ),
            ],
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: loading ? null : onRunSyncNow,
              icon: const Icon(Icons.sync),
              label: const Text('Run smart sync'),
            ),
          ],
        ),
      ),
    );
  }
}

class _AccountCard extends StatelessWidget {
  const _AccountCard({
    required this.authState,
    required this.loading,
    required this.phoneController,
    required this.codeController,
    required this.passwordController,
    required this.onStartLogin,
    required this.onSubmitCode,
    required this.onSubmitPassword,
    required this.onLogout,
  });

  final AuthState authState;
  final bool loading;
  final TextEditingController phoneController;
  final TextEditingController codeController;
  final TextEditingController passwordController;
  final ValueChanged<String> onStartLogin;
  final ValueChanged<String> onSubmitCode;
  final ValueChanged<String> onSubmitPassword;
  final VoidCallback onLogout;

  @override
  Widget build(BuildContext context) {
    final bool canInputPhone = authState.stage == AuthStage.loggedOut;
    final bool awaitingCode = authState.stage == AuthStage.awaitingCode;
    final bool awaitingPassword = authState.stage == AuthStage.awaitingPassword;
    final bool authorized = authState.stage == AuthStage.authorized;

    return _SettingsSectionCard(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              'Telegram Account',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: phoneController,
              enabled: canInputPhone && !loading,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(
                labelText: 'Phone number',
                hintText: '+15551234567',
                border: OutlineInputBorder(),
              ),
            ),
            if (canInputPhone) ...<Widget>[
              const SizedBox(height: 10),
              FilledButton(
                onPressed: loading
                    ? null
                    : () => onStartLogin(phoneController.text),
                child: const Text('Send verification code'),
              ),
            ],
            if (awaitingCode) ...<Widget>[
              const SizedBox(height: 12),
              TextField(
                controller: codeController,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Verification code',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              FilledButton(
                onPressed: loading ? null : () => onSubmitCode(codeController.text),
                child: const Text('Submit code'),
              ),
            ],
            if (awaitingPassword) ...<Widget>[
              const SizedBox(height: 12),
              TextField(
                controller: passwordController,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'Account password',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              FilledButton(
                onPressed: loading
                    ? null
                    : () => onSubmitPassword(passwordController.text),
                child: const Text('Submit password'),
              ),
            ],
            if (authorized) ...<Widget>[
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: loading ? null : onLogout,
                icon: const Icon(Icons.logout),
                label: const Text('Logout'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ConsentCard extends StatelessWidget {
  const _ConsentCard({
    required this.accepted,
    required this.loading,
    required this.onChanged,
  });

  final bool accepted;
  final bool loading;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return _SettingsSectionCard(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              'Consent',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'Backups are uploaded to Telegram Saved Messages. '
              'This app does not use a custom backend storage.',
            ),
            const SizedBox(height: 8),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('I understand and accept this behavior'),
              value: accepted,
              onChanged: loading ? null : onChanged,
            ),
          ],
        ),
      ),
    );
  }
}

class _PolicyCard extends StatelessWidget {
  const _PolicyCard({
    required this.settings,
    required this.loading,
    required this.onChanged,
    required this.onManageAlbums,
  });

  final BackupSettings settings;
  final bool loading;
  final ValueChanged<BackupSettings> onChanged;
  final Future<void> Function() onManageAlbums;

  @override
  Widget build(BuildContext context) {
    final bool enabled = settings.consentAccepted;

    return _SettingsSectionCard(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              'Backup Policy',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              enabled
                  ? 'Policy is active.'
                  : 'Accept consent first to activate backup policy.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            _PolicyToggleTile(
              title: 'Auto backup enabled',
              subtitle: 'Run periodic background backup',
              value: enabled && settings.autoBackupEnabled,
              onChanged: loading || !enabled
                  ? null
                  : (bool value) {
                      onChanged(settings.copyWith(autoBackupEnabled: value));
                    },
            ),
            _PolicyToggleTile(
              title: 'Wi-Fi only',
              value: settings.wifiOnly,
              onChanged: loading || !enabled
                  ? null
                  : (bool value) => onChanged(settings.copyWith(wifiOnly: value)),
            ),
            _PolicyToggleTile(
              title: 'Require charging',
              value: settings.requireCharging,
              onChanged: loading || !enabled
                  ? null
                  : (bool value) =>
                        onChanged(settings.copyWith(requireCharging: value)),
            ),
            _PolicyToggleTile(
              title: 'Include photos',
              value: settings.includePhotos,
              onChanged: loading || !enabled
                  ? null
                  : (bool value) =>
                        onChanged(settings.copyWith(includePhotos: value)),
            ),
            _PolicyToggleTile(
              title: 'Include videos',
              value: settings.includeVideos,
              onChanged: loading || !enabled
                  ? null
                  : (bool value) =>
                        onChanged(settings.copyWith(includeVideos: value)),
            ),
            const SizedBox(height: 8),
            ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 6),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
              tileColor: Theme.of(context).colorScheme.surfaceContainer,
              leading: const Icon(Icons.photo_album_outlined),
              title: const Text('Backup albums'),
              subtitle: Text(
                settings.selectedBackupAlbumIds.isEmpty
                    ? 'None selected (backup scanner disabled)'
                    : '${settings.selectedBackupAlbumIds.length} selected',
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: loading || !enabled
                  ? null
                  : () {
                      unawaited(onManageAlbums());
                    },
            ),
          ],
        ),
      ),
    );
  }
}

class _MaintenanceCard extends StatelessWidget {
  const _MaintenanceCard({
    required this.loading,
    required this.onRunSyncNow,
    required this.onClearMetadata,
  });

  final bool loading;
  final VoidCallback onRunSyncNow;
  final VoidCallback onClearMetadata;

  @override
  Widget build(BuildContext context) {
    return _SettingsSectionCard(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              'Maintenance',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: <Widget>[
                FilledButton.icon(
                  onPressed: loading ? null : onRunSyncNow,
                  icon: const Icon(Icons.sync),
                  label: const Text('Run sync now'),
                ),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Theme.of(context).colorScheme.error,
                  ),
                  onPressed: loading ? null : onClearMetadata,
                  icon: const Icon(Icons.delete_outline),
                  label: const Text('Clear local metadata'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'Use metadata clear only for local reset/troubleshooting.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}

class _SettingsSectionCard extends StatelessWidget {
  const _SettingsSectionCard({required this.child, this.color});

  final Widget child;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Card(
      elevation: 0,
      color: color,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      child: child,
    );
  }
}

class _QuickStatusStrip extends StatelessWidget {
  const _QuickStatusStrip({required this.settings, required this.authState});

  final BackupSettings settings;
  final AuthState authState;

  @override
  Widget build(BuildContext context) {
    final String authLabel = switch (authState.stage) {
      AuthStage.loggedOut => 'Logged out',
      AuthStage.awaitingCode => 'Awaiting code',
      AuthStage.awaitingPassword => 'Awaiting password',
      AuthStage.authorized => 'Authorized',
    };
    final String policyLabel = settings.autoBackupEnabled
        ? (settings.wifiOnly ? 'Wi-Fi only' : 'Any network')
        : 'Auto backup off';

    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: <Widget>[
        _StatusChip(icon: Icons.verified_user_outlined, label: authLabel),
        _StatusChip(
          icon: settings.autoBackupEnabled
              ? Icons.cloud_done_outlined
              : Icons.cloud_off_outlined,
          label: policyLabel,
        ),
        _StatusChip(
          icon: settings.requireCharging
              ? Icons.battery_charging_full
              : Icons.battery_std,
          label: settings.requireCharging ? 'Charging required' : 'No charging rule',
        ),
      ],
    );
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(icon, size: 15, color: scheme.onSurfaceVariant),
          const SizedBox(width: 6),
          Text(label, style: Theme.of(context).textTheme.labelMedium),
        ],
      ),
    );
  }
}

class _PolicyToggleTile extends StatelessWidget {
  const _PolicyToggleTile({
    required this.title,
    required this.value,
    required this.onChanged,
    this.subtitle,
  });

  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(10),
      ),
      child: SwitchListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 10),
        title: Text(title),
        subtitle: subtitle == null ? null : Text(subtitle!),
        value: value,
        onChanged: onChanged,
      ),
    );
  }
}

class _AppearanceCard extends StatelessWidget {
  const _AppearanceCard({
    required this.current,
    required this.loading,
    required this.onChanged,
  });

  final ThemePreference current;
  final bool loading;
  final Future<void> Function(ThemePreference) onChanged;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final String subtitle = switch (current) {
      ThemePreference.system => 'Follows device theme',
      ThemePreference.light => 'Always use light mode',
      ThemePreference.dark => 'Always use dark mode',
    };
    return _SettingsSectionCard(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              'Appearance',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            Text(subtitle, style: theme.textTheme.bodySmall),
            const SizedBox(height: 10),
            SegmentedButton<ThemePreference>(
              segments: const <ButtonSegment<ThemePreference>>[
                ButtonSegment<ThemePreference>(
                  value: ThemePreference.system,
                  label: Text('System'),
                  icon: Icon(Icons.brightness_auto_outlined),
                ),
                ButtonSegment<ThemePreference>(
                  value: ThemePreference.light,
                  label: Text('Light'),
                  icon: Icon(Icons.light_mode_outlined),
                ),
                ButtonSegment<ThemePreference>(
                  value: ThemePreference.dark,
                  label: Text('Dark'),
                  icon: Icon(Icons.dark_mode_outlined),
                ),
              ],
              selected: <ThemePreference>{current},
              onSelectionChanged: loading
                  ? null
                  : (Set<ThemePreference> selected) {
                      if (selected.isNotEmpty) {
                        unawaited(onChanged(selected.first));
                      }
                    },
            ),
          ],
        ),
      ),
    );
  }
}
