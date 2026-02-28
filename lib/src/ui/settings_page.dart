import 'package:flutter/material.dart';

import '../domain/models.dart';
import 'app_controller.dart';
import 'widgets/status_banner.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({required this.controller, super.key});

  final AppController controller;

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
            'This removes local queue/checkpoint state only. Telegram cloud files remain.',
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              style: FilledButton.styleFrom(backgroundColor: Colors.red),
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

  @override
  Widget build(BuildContext context) {
    final AppController controller = widget.controller;
    final AuthState auth = controller.authState;
    final BackupSettings settings = controller.settings;
    final UploadJobState jobs = controller.jobState;

    return Scaffold(
      appBar: AppBar(title: const Text('Settings & Operations')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: <Widget>[
            StatusBanner(event: controller.lastUiEvent),
            if (controller.lastUiEvent != null) const SizedBox(height: 12),
            if (controller.shouldPromptRestore) ...<Widget>[
              _RestorePromptCard(
                loading: controller.loading,
                onRestoreNow: controller.reconcileBackupsNow,
                onLater: controller.dismissRestorePrompt,
              ),
              const SizedBox(height: 12),
            ],
            _ActionsCard(
              loading: controller.loading,
              onPrimaryAction: controller.runPrimaryAction,
              primaryActionLabel: controller.primaryActionLabel,
              onBackupNow: controller.backupNow,
              onRestoreStatus: controller.reconcileBackupsNow,
              onRetryFailed: controller.retryFailedNow,
              onResetCheckpoint: controller.resetCheckpoint,
              onDeleteMetadata: _confirmClearMetadata,
            ),
            const SizedBox(height: 12),
            _AuthCard(
              authState: auth,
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
              onChanged: (bool value) {
                controller.updateSettings(
                  settings.copyWith(
                    consentAccepted: value,
                    autoBackupEnabled: value ? settings.autoBackupEnabled : false,
                  ),
                );
              },
            ),
            const SizedBox(height: 12),
            _SettingsCard(
              settings: settings,
              loading: controller.loading,
              onChanged: controller.updateSettings,
            ),
            const SizedBox(height: 12),
            ExpansionTile(
              initiallyExpanded: false,
              title: const Text('Queue & Logs'),
              subtitle: Text(
                'Queued ${jobs.queued} • Uploading ${jobs.uploading} • Failed ${jobs.failed}',
              ),
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: _QueueSummary(jobs: jobs),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: _JobsList(jobs: jobs.jobs),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: _DebugLogs(logs: controller.logs),
                ),
                const SizedBox(height: 12),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ConsentCard extends StatelessWidget {
  const _ConsentCard({required this.accepted, required this.onChanged});

  final bool accepted;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text('Consent', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            const Text(
              'Backups are uploaded to your Telegram cloud account (Saved Messages). '
              'This is not local-only backup.',
            ),
            const SizedBox(height: 8),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('I understand and accept this behavior'),
              value: accepted,
              onChanged: onChanged,
            ),
          ],
        ),
      ),
    );
  }
}

class _AuthCard extends StatelessWidget {
  const _AuthCard({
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
    final bool showCode = authState.stage == AuthStage.awaitingCode;
    final bool showPassword = authState.stage == AuthStage.awaitingPassword;
    final bool authorized = authState.stage == AuthStage.authorized;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text('Authentication', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            Text('State: ${authState.stage.value}'),
            if (authState.phoneNumber != null) Text('Phone: ${authState.phoneNumber}'),
            const SizedBox(height: 8),
            TextField(
              controller: phoneController,
              enabled: canInputPhone && !loading,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(
                labelText: 'Phone number',
                hintText: '+15551234567',
              ),
            ),
            if (canInputPhone) ...<Widget>[
              const SizedBox(height: 8),
              FilledButton(
                onPressed: loading ? null : () => onStartLogin(phoneController.text),
                child: const Text('Start login'),
              ),
            ],
            if (showCode) ...<Widget>[
              const SizedBox(height: 8),
              TextField(
                controller: codeController,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Verification code'),
              ),
              const SizedBox(height: 8),
              FilledButton(
                onPressed: loading ? null : () => onSubmitCode(codeController.text),
                child: const Text('Submit code'),
              ),
            ],
            if (showPassword) ...<Widget>[
              const SizedBox(height: 8),
              TextField(
                controller: passwordController,
                obscureText: true,
                decoration: const InputDecoration(labelText: 'Account password'),
              ),
              const SizedBox(height: 8),
              FilledButton(
                onPressed:
                    loading ? null : () => onSubmitPassword(passwordController.text),
                child: const Text('Submit password'),
              ),
            ],
            if (authorized) ...<Widget>[
              const SizedBox(height: 8),
              OutlinedButton(
                onPressed: loading ? null : onLogout,
                child: const Text('Logout'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _SettingsCard extends StatelessWidget {
  const _SettingsCard({
    required this.settings,
    required this.loading,
    required this.onChanged,
  });

  final BackupSettings settings;
  final bool loading;
  final ValueChanged<BackupSettings> onChanged;

  @override
  Widget build(BuildContext context) {
    final bool enabled = settings.consentAccepted;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text('Backup policy', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Auto backup enabled'),
              subtitle: const Text('Periodic background sync task'),
              value: enabled && settings.autoBackupEnabled,
              onChanged: loading || !enabled
                  ? null
                  : (bool value) =>
                        onChanged(settings.copyWith(autoBackupEnabled: value)),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Wi-Fi only'),
              value: settings.wifiOnly,
              onChanged: loading || !enabled
                  ? null
                  : (bool value) => onChanged(settings.copyWith(wifiOnly: value)),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Require charging'),
              value: settings.requireCharging,
              onChanged: loading || !enabled
                  ? null
                  : (bool value) =>
                        onChanged(settings.copyWith(requireCharging: value)),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Include photos'),
              value: settings.includePhotos,
              onChanged: loading || !enabled
                  ? null
                  : (bool value) =>
                        onChanged(settings.copyWith(includePhotos: value)),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Include videos'),
              value: settings.includeVideos,
              onChanged: loading || !enabled
                  ? null
                  : (bool value) =>
                        onChanged(settings.copyWith(includeVideos: value)),
            ),
          ],
        ),
      ),
    );
  }
}

class _ActionsCard extends StatelessWidget {
  const _ActionsCard({
    required this.loading,
    required this.onPrimaryAction,
    required this.primaryActionLabel,
    required this.onBackupNow,
    required this.onRestoreStatus,
    required this.onRetryFailed,
    required this.onResetCheckpoint,
    required this.onDeleteMetadata,
  });

  final bool loading;
  final VoidCallback onPrimaryAction;
  final String primaryActionLabel;
  final VoidCallback onBackupNow;
  final VoidCallback onRestoreStatus;
  final VoidCallback onRetryFailed;
  final VoidCallback onResetCheckpoint;
  final VoidCallback onDeleteMetadata;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text('Quick backup operations',
                style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: loading ? null : onPrimaryAction,
                icon: const Icon(Icons.play_arrow),
                label: Text(primaryActionLabel),
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: <Widget>[
                OutlinedButton(
                  onPressed: loading ? null : onBackupNow,
                  child: const Text('Backup Now'),
                ),
                OutlinedButton(
                  onPressed: loading ? null : onRestoreStatus,
                  child: const Text('Restore Status'),
                ),
                OutlinedButton(
                  onPressed: loading ? null : onRetryFailed,
                  child: const Text('Retry Failed'),
                ),
                OutlinedButton(
                  onPressed: loading ? null : onResetCheckpoint,
                  child: const Text('Reset Scan'),
                ),
                TextButton(
                  onPressed: loading ? null : onDeleteMetadata,
                  style: TextButton.styleFrom(foregroundColor: Colors.red),
                  child: const Text('Clear Local Metadata'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _QueueSummary extends StatelessWidget {
  const _QueueSummary({required this.jobs});

  final UploadJobState jobs;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text('Queue summary', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            Text('Queued: ${jobs.queued}'),
            Text('Uploading: ${jobs.uploading}'),
            Text('Succeeded: ${jobs.succeeded}'),
            Text('Failed: ${jobs.failed}'),
            Text('Paused: ${jobs.paused}'),
          ],
        ),
      ),
    );
  }
}

class _RestorePromptCard extends StatelessWidget {
  const _RestorePromptCard({
    required this.loading,
    required this.onRestoreNow,
    required this.onLater,
  });

  final bool loading;
  final VoidCallback onRestoreNow;
  final VoidCallback onLater;

  @override
  Widget build(BuildContext context) {
    return Card(
      color: Colors.amber.shade50,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              'Restore Backup Status',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            const Text(
              'Existing backups were found in Telegram, but local status is empty. '
              'Restore backup markers now?',
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: <Widget>[
                FilledButton(
                  onPressed: loading ? null : onRestoreNow,
                  child: const Text('Restore status now'),
                ),
                OutlinedButton(
                  onPressed: loading ? null : onLater,
                  child: const Text('Later'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _JobsList extends StatelessWidget {
  const _JobsList({required this.jobs});

  final List<UploadJob> jobs;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text('Recent jobs', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            if (jobs.isEmpty)
              const Text('No jobs yet.')
            else
              ...jobs.take(20).map((UploadJob job) {
                return ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text('${job.mediaType.value} • ${job.status.value}'),
                  subtitle: Text(job.uri),
                  trailing: job.errorCode != null ? Text(job.errorCode!) : null,
                );
              }),
          ],
        ),
      ),
    );
  }
}

class _DebugLogs extends StatelessWidget {
  const _DebugLogs({required this.logs});

  final List<String> logs;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text('Debug Logs', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            Container(
              height: 200,
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.05),
                borderRadius: BorderRadius.circular(8),
              ),
              child: logs.isEmpty
                  ? const Center(child: Text('No logs yet'))
                  : ListView.builder(
                      padding: const EdgeInsets.all(8),
                      itemCount: logs.length,
                      itemBuilder: (BuildContext context, int index) {
                        return Text(
                          logs[index],
                          style: const TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 11,
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
