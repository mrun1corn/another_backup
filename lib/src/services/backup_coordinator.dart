import 'dart:io';
import 'dart:isolate';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../domain/models.dart';
import '../features/media_permission/media_permission_service.dart';
import '../media/backup_scanner.dart';
import '../queue/upload_queue.dart';
import '../storage/settings_store.dart';
import '../telegram/telegram_gateway.dart';
import 'constraint_checker.dart';

class ScanEnqueueResult {
  const ScanEnqueueResult({
    required this.scanned,
    required this.enqueued,
    required this.maxScannedCreatedAt,
    required this.fullScanCompleted,
  });

  final int scanned;
  final int enqueued;
  final DateTime? maxScannedCreatedAt;
  final bool fullScanCompleted;
}

class ProcessQueueResult {
  const ProcessQueueResult({
    required this.processed,
    required this.succeeded,
    required this.failed,
    required this.pausedForConstraints,
  });

  final int processed;
  final int succeeded;
  final int failed;
  final bool pausedForConstraints;
}

class ReconcileResult {
  const ReconcileResult({
    required this.remoteDocuments,
    required this.localScanned,
    required this.exactMatched,
    required this.legacyMatched,
    required this.unmatchedRemote,
    required this.collisions,
    required this.reconciled,
  });

  final int remoteDocuments;
  final int localScanned;
  final int exactMatched;
  final int legacyMatched;
  final int unmatchedRemote;
  final int collisions;
  final int reconciled;
}

enum SmartSyncProgressPhase { scanning, uploading, deferred, done }

class SmartSyncProgressEvent {
  const SmartSyncProgressEvent({
    required this.phase,
    this.scanned = 0,
    this.scanTarget = 0,
    this.uploadProcessed = 0,
    this.uploadTarget = 0,
    this.constraintsDeferred = false,
  });

  final SmartSyncProgressPhase phase;
  final int scanned;
  final int scanTarget;
  final int uploadProcessed;
  final int uploadTarget;
  final bool constraintsDeferred;
}

class BackupCoordinator {
  BackupCoordinator({
    required TelegramClientGateway telegramGateway,
    required BackupScanner backupScanner,
    required UploadQueue uploadQueue,
    required BackupSettingsStore settingsStore,
    required DeviceConstraintChecker constraintChecker,
    required MediaPermissionService mediaPermissionService,
    void Function(String)? onLog,
  }) : _telegramGateway = telegramGateway,
       _backupScanner = backupScanner,
       _uploadQueue = uploadQueue,
       _settingsStore = settingsStore,
       _constraintChecker = constraintChecker,
       _mediaPermissionService = mediaPermissionService,
       _onLog = onLog;

  final TelegramClientGateway _telegramGateway;
  final BackupScanner _backupScanner;
  final UploadQueue _uploadQueue;
  final BackupSettingsStore _settingsStore;
  final DeviceConstraintChecker _constraintChecker;
  final MediaPermissionService _mediaPermissionService;
  void Function(String)? _onLog;

  void setLogger(void Function(String)? logger) => _onLog = logger;

  void _log(String message) => _onLog?.call(message);

  static const int regularMaxBytes = 2 * 1024 * 1024 * 1024;
  static const int premiumMaxBytes = 4 * 1024 * 1024 * 1024;

  Future<ScanEnqueueResult> scanAndEnqueue() async {
    final BackupSettings settings = await _settingsStore.loadSettings();
    final DateTime checkpoint = await _settingsStore.loadCheckpoint();

    _log('Starting scan since ${checkpoint.toIso8601String()}');

    // Check permission first
    final permission = await _mediaPermissionService.getCurrent();
    if (!permission.hasAccess) {
      _log('Permission denied: $permission');
      throw BackupPermissionException(
        'Photo library permission is required for backup.',
      );
    }

    int scanned = 0;
    int skippedLikelyExisting = 0;
    final List<BackupCandidate> candidates = <BackupCandidate>[];
    DateTime? maxScannedCreatedAt;

    _log('Scanning media library...');

    await for (final BackupCandidate candidate in _backupScanner.scanSince(
      checkpoint,
      settings,
      includeHashes: false,
    )) {
      scanned += 1;
      final DateTime createdAt = candidate.createdAt;
      final DateTime? prevMax = maxScannedCreatedAt;
      if (prevMax == null || createdAt.isAfter(prevMax)) {
        maxScannedCreatedAt = createdAt;
      }
      final bool exists = await _uploadQueue.likelyExists(
        localId: candidate.localId,
        sizeBytes: candidate.sizeBytes,
        createdAt: candidate.createdAt,
      );
      if (exists) {
        skippedLikelyExisting += 1;
        continue;
      }
      try {
        final String checksum = await _sha256File(File(candidate.uri));
        candidates.add(
          BackupCandidate(
            localId: candidate.localId,
            uri: candidate.uri,
            mediaType: candidate.mediaType,
            sizeBytes: candidate.sizeBytes,
            createdAt: candidate.createdAt,
            sha256: checksum,
          ),
        );
      } catch (error) {
        _log('Skipping hash for ${candidate.uri}: $error');
      }
      if (scanned % 50 == 0) {
        _log('Scanned $scanned items...');
      }
      if (scanned % 20 == 0) {
        // Yield periodically so UI work can continue.
        await Future<void>.delayed(Duration.zero);
      }
    }

    _log(
      'Scanned $scanned items total, skipped $skippedLikelyExisting likely-existing',
    );

    if (candidates.isEmpty) {
      _log('No new items to backup');
      final DateTime? nextCheckpoint = computeNextCheckpoint(
        maxScannedCreatedAt,
      );
      if (nextCheckpoint != null) {
        await _settingsStore.saveCheckpoint(nextCheckpoint);
      }
      return ScanEnqueueResult(
        scanned: scanned,
        enqueued: 0,
        maxScannedCreatedAt: maxScannedCreatedAt,
        fullScanCompleted: true,
      );
    }

    _log('Enqueueing ${candidates.length} candidates...');
    final int enqueued = await _uploadQueue.enqueue(candidates);
    _log('Enqueued $enqueued new jobs');
    final DateTime? nextCheckpoint = computeNextCheckpoint(maxScannedCreatedAt);
    if (nextCheckpoint != null) {
      await _settingsStore.saveCheckpoint(nextCheckpoint);
    }

    return ScanEnqueueResult(
      scanned: scanned,
      enqueued: enqueued,
      maxScannedCreatedAt: maxScannedCreatedAt,
      fullScanCompleted: true,
    );
  }

  Future<ProcessQueueResult> processQueue({
    bool ignoreConstraints = false,
    int maxJobs = 24,
  }) async {
    final AuthState authState = await _telegramGateway.getAuthState();
    if (!authState.isAuthorized) {
      _log('Process aborted: not authorized');
      await _uploadQueue.pauseAll('auth_required');
      return const ProcessQueueResult(
        processed: 0,
        succeeded: 0,
        failed: 0,
        pausedForConstraints: false,
      );
    }

    final BackupSettings settings = await _settingsStore.loadSettings();
    if (!ignoreConstraints) {
      final bool passes = await _constraintChecker.passes(settings);
      if (!passes) {
        _log('Process paused: constraints (WiFi/Charging) not met');
        await _uploadQueue.pauseAll('constraints_not_met');
        return const ProcessQueueResult(
          processed: 0,
          succeeded: 0,
          failed: 0,
          pausedForConstraints: true,
        );
      }
      await _uploadQueue.resetPausedToQueue();
    }

    int processed = 0;
    int succeeded = 0;
    int failed = 0;

    final bool isPremium = await _telegramGateway.isPremium() ?? false;
    final int maxBytes = isPremium ? premiumMaxBytes : regularMaxBytes;

    for (int i = 0; i < maxJobs; i++) {
      final UploadJob? job = await _uploadQueue.claimNextJob();
      if (job == null) {
        break;
      }

      processed += 1;
      await _uploadQueue.markUploading(job.id);

      final File file = File(job.uri);
      if (!file.existsSync()) {
        failed += 1;
        await _uploadQueue.markFailed(
          job: job,
          errorCode: 'file_missing',
          retryable: false,
        );
        continue;
      }

      if (job.sizeBytes > maxBytes) {
        failed += 1;
        await _uploadQueue.markFailed(
          job: job,
          errorCode: isPremium ? 'file_over_4gb' : 'file_over_2gb_non_premium',
          retryable: false,
        );
        continue;
      }

      try {
        _log('Uploading job ${job.id} (${job.uri})');
        final MediaFingerprint? fingerprint = job.sha256.trim().isEmpty
            ? null
            : MediaFingerprint(
                localId: job.localId,
                sha256: job.sha256,
                sizeBytes: job.sizeBytes,
                createdAtMs: job.createdAt.millisecondsSinceEpoch,
                mediaType: job.mediaType,
              );
        final TelegramUploadResult uploadResult = await _telegramGateway
            .uploadToSavedMessages(
              localPath: job.uri,
              mediaType: job.mediaType,
              fingerprint: fingerprint,
            );

        succeeded += 1;
        _log('Job ${job.id} succeeded');
        await _uploadQueue.markSucceeded(
          jobId: job.id,
          remoteChatId: uploadResult.remoteChatId,
          remoteMessageId: uploadResult.remoteMessageId,
        );
      } on TelegramGatewayException catch (error) {
        failed += 1;
        _log('Job ${job.id} failed: ${error.code} - ${error.message}');
        await _uploadQueue.markFailed(
          job: job,
          errorCode: error.code,
          retryable: error.retryable,
        );
      } catch (e) {
        failed += 1;
        _log('Job ${job.id} failed with unknown error: $e');
        await _uploadQueue.markFailed(job: job, errorCode: 'unknown');
      }
    }

    return ProcessQueueResult(
      processed: processed,
      succeeded: succeeded,
      failed: failed,
      pausedForConstraints: false,
    );
  }

  Future<void> clearLocalMetadata() async {
    await _uploadQueue.clearMetadata();
    await _settingsStore.clear();
  }

  Future<ReconcileResult> reconcileFromTelegram({
    int maxRemoteMessages = 2000,
    int maxLocalAssets = 2000,
  }) {
    return reconcileFromTelegramV2(
      maxRemoteMessages: maxRemoteMessages,
      maxLocalAssets: maxLocalAssets,
      mode: ReconcileMode.exactThenLegacyFallback,
    );
  }

  Future<ReconcileResult> reconcileFromTelegramV2({
    int maxRemoteMessages = 2000,
    int maxLocalAssets = 2000,
    ReconcileMode mode = ReconcileMode.exactThenLegacyFallback,
  }) async {
    final AuthState authState = await _telegramGateway.getAuthState();
    if (!authState.isAuthorized) {
      throw TelegramGatewayException(
        'unauthorized',
        'Login required before reconciliation.',
      );
    }

    final List<TelegramSavedMessageDocument> remoteDocs = await _telegramGateway
        .listSavedMessageDocuments(
          limit: maxRemoteMessages,
          includeLegacy: mode == ReconcileMode.exactThenLegacyFallback,
        );
    if (remoteDocs.isEmpty) {
      return const ReconcileResult(
        remoteDocuments: 0,
        localScanned: 0,
        exactMatched: 0,
        legacyMatched: 0,
        unmatchedRemote: 0,
        collisions: 0,
        reconciled: 0,
      );
    }

    final Map<String, List<TelegramSavedMessageDocument>> remoteExactByKey =
        <String, List<TelegramSavedMessageDocument>>{};
    final List<TelegramSavedMessageDocument> legacyRemoteDocs =
        <TelegramSavedMessageDocument>[];

    for (final TelegramSavedMessageDocument doc in remoteDocs) {
      if (doc.fingerprint != null) {
        final String key = _exactKey(
          sha256: doc.fingerprint!.sha256,
          sizeBytes: doc.fingerprint!.sizeBytes,
          mediaType: doc.fingerprint!.mediaType,
        );
        remoteExactByKey
            .putIfAbsent(key, () => <TelegramSavedMessageDocument>[])
            .add(doc);
      } else if (mode == ReconcileMode.exactThenLegacyFallback) {
        legacyRemoteDocs.add(doc);
      }
    }

    final BackupSettings currentPolicy = await _settingsStore.loadSettings();
    final BackupSettings allMediaSettings = BackupSettings(
      wifiOnly: true,
      requireCharging: true,
      autoBackupEnabled: false,
      includeVideos: true,
      includePhotos: true,
      selectedBackupAlbumIds: currentPolicy.selectedBackupAlbumIds,
      consentAccepted: true,
      themePreference: ThemePreference.system,
    );

    int localScanned = 0;
    int exactMatched = 0;
    int legacyMatched = 0;
    int collisions = 0;

    final Map<String, BackupCandidate> localExactByKey =
        <String, BackupCandidate>{};
    final Map<String, List<BackupCandidate>> localLegacyByKey =
        <String, List<BackupCandidate>>{};

    await for (final BackupCandidate candidate in _backupScanner.scanSince(
      DateTime.fromMillisecondsSinceEpoch(0),
      allMediaSettings,
    )) {
      if (localScanned >= maxLocalAssets) {
        break;
      }

      localScanned += 1;
      final String exactKey = _exactKey(
        sha256: candidate.sha256,
        sizeBytes: candidate.sizeBytes,
        mediaType: candidate.mediaType,
      );
      if (localExactByKey.containsKey(exactKey)) {
        collisions += 1;
        continue;
      }
      localExactByKey[exactKey] = candidate;

      if (mode == ReconcileMode.exactThenLegacyFallback) {
        final String legacyKey = _legacyKey(
          fileName: p.basename(candidate.uri),
          sizeBytes: candidate.sizeBytes,
          mediaType: candidate.mediaType,
        );
        localLegacyByKey
            .putIfAbsent(legacyKey, () => <BackupCandidate>[])
            .add(candidate);
      }
    }

    final List<ReconciledBackup> reconciled = <ReconciledBackup>[];
    final Set<String> usedLocalIds = <String>{};

    for (final List<TelegramSavedMessageDocument> docs
        in remoteExactByKey.values) {
      for (final TelegramSavedMessageDocument remote in docs) {
        final MediaFingerprint fp = remote.fingerprint!;
        final String key = _exactKey(
          sha256: fp.sha256,
          sizeBytes: fp.sizeBytes,
          mediaType: fp.mediaType,
        );
        final BackupCandidate? local = localExactByKey[key];
        if (local == null || usedLocalIds.contains(local.localId)) {
          continue;
        }
        usedLocalIds.add(local.localId);
        exactMatched += 1;
        reconciled.add(
          ReconciledBackup(
            localId: local.localId,
            uri: local.uri,
            mediaType: local.mediaType,
            sizeBytes: local.sizeBytes,
            createdAt: local.createdAt,
            sha256: local.sha256,
            remoteChatId: remote.remoteChatId,
            remoteMessageId: remote.remoteMessageId,
          ),
        );
      }
    }

    if (mode == ReconcileMode.exactThenLegacyFallback) {
      for (final TelegramSavedMessageDocument remote in legacyRemoteDocs) {
        final String key = _legacyKey(
          fileName: remote.fileName,
          sizeBytes: remote.sizeBytes,
          mediaType: remote.mediaType,
        );
        final List<BackupCandidate>? candidates = localLegacyByKey[key];
        if (candidates == null || candidates.isEmpty) {
          continue;
        }

        BackupCandidate? selected;
        for (final BackupCandidate candidate in candidates) {
          if (!usedLocalIds.contains(candidate.localId)) {
            selected = candidate;
            break;
          }
        }
        if (selected == null) {
          continue;
        }
        usedLocalIds.add(selected.localId);
        legacyMatched += 1;
        reconciled.add(
          ReconciledBackup(
            localId: selected.localId,
            uri: selected.uri,
            mediaType: selected.mediaType,
            sizeBytes: selected.sizeBytes,
            createdAt: selected.createdAt,
            sha256: selected.sha256,
            remoteChatId: remote.remoteChatId,
            remoteMessageId: remote.remoteMessageId,
          ),
        );
      }
    }

    final int reconciledCount = await _uploadQueue.reconcileSucceededExact(
      reconciled,
    );
    final int unmatchedRemote =
        remoteDocs.length - exactMatched - legacyMatched;
    return ReconcileResult(
      remoteDocuments: remoteDocs.length,
      localScanned: localScanned,
      exactMatched: exactMatched,
      legacyMatched: legacyMatched,
      unmatchedRemote: unmatchedRemote < 0 ? 0 : unmatchedRemote,
      collisions: collisions,
      reconciled: reconciledCount,
    );
  }

  Future<SmartSyncResult> smartSync({
    int maxRemoteMessages = 2000,
    int maxLocalAssets = 5000,
    ReconcileMode mode = ReconcileMode.exactThenLegacyFallback,
    int uploadBatchSize = 24,
    int maxUploadLoops = 20,
    int scanTargetHint = 0,
    void Function(SmartSyncProgressEvent event)? onProgress,
  }) async {
    final AuthState authState = await _telegramGateway.getAuthState();
    if (!authState.isAuthorized) {
      throw TelegramGatewayException(
        'unauthorized',
        'Login required before Smart Sync.',
      );
    }

    final permission = await _mediaPermissionService.getCurrent();
    if (!permission.hasAccess) {
      throw BackupPermissionException(
        'Photo library permission is required for backup.',
      );
    }

    final BackupSettings settings = await _settingsStore.loadSettings();
    final DateTime checkpoint = await _settingsStore.loadCheckpoint();
    final DateTime scanStart = checkpoint
        .subtract(const Duration(days: 30))
        .isBefore(DateTime.fromMillisecondsSinceEpoch(0))
        ? DateTime.fromMillisecondsSinceEpoch(0)
        : checkpoint.subtract(const Duration(days: 30));
    final List<TelegramSavedMessageDocument> remoteDocs = await _telegramGateway
        .listSavedMessageDocuments(
          limit: maxRemoteMessages,
          includeLegacy: mode == ReconcileMode.exactThenLegacyFallback,
        );

    final Map<String, List<TelegramSavedMessageDocument>> remoteExactByKey =
        <String, List<TelegramSavedMessageDocument>>{};
    final Map<String, List<TelegramSavedMessageDocument>> remoteLegacyByKey =
        <String, List<TelegramSavedMessageDocument>>{};
    for (final TelegramSavedMessageDocument doc in remoteDocs) {
      if (doc.fingerprint != null) {
        final String key = _exactKey(
          sha256: doc.fingerprint!.sha256,
          sizeBytes: doc.fingerprint!.sizeBytes,
          mediaType: doc.fingerprint!.mediaType,
        );
        remoteExactByKey
            .putIfAbsent(key, () => <TelegramSavedMessageDocument>[])
            .add(doc);
      } else if (mode == ReconcileMode.exactThenLegacyFallback) {
        final String key = _legacyKey(
          fileName: doc.fileName,
          sizeBytes: doc.sizeBytes,
          mediaType: doc.mediaType,
        );
        remoteLegacyByKey
            .putIfAbsent(key, () => <TelegramSavedMessageDocument>[])
            .add(doc);
      }
    }

    int localScanned = 0;
    int collisions = 0;
    DateTime? maxScannedCreatedAt;
    final Map<String, BackupCandidate> localByExact =
        <String, BackupCandidate>{};
    final Set<String> seenLocalIds = <String>{};
    onProgress?.call(
      SmartSyncProgressEvent(
        phase: SmartSyncProgressPhase.scanning,
        scanned: 0,
        scanTarget: scanTargetHint,
      ),
    );

    Future<void> scanPass(DateTime since) async {
      await for (final BackupCandidate candidate in _backupScanner.scanSince(
        since,
        settings,
        includeHashes: false,
      )) {
        if (localScanned >= maxLocalAssets) {
          break;
        }
        if (!seenLocalIds.add(candidate.localId)) {
          continue;
        }
        localScanned += 1;
        final DateTime createdAt = candidate.createdAt;
        final DateTime? prevMax = maxScannedCreatedAt;
        if (prevMax == null || createdAt.isAfter(prevMax)) {
          maxScannedCreatedAt = createdAt;
        }
        if (localScanned % 25 == 0) {
          onProgress?.call(
            SmartSyncProgressEvent(
              phase: SmartSyncProgressPhase.scanning,
              scanned: localScanned,
              scanTarget: scanTargetHint,
            ),
          );
        }
        if (localScanned % 20 == 0) {
          // Yield periodically so UI thread remains responsive.
          await Future<void>.delayed(Duration.zero);
        }
        try {
          final BackupCandidate withHash = BackupCandidate(
            localId: candidate.localId,
            uri: candidate.uri,
            mediaType: candidate.mediaType,
            sizeBytes: candidate.sizeBytes,
            createdAt: candidate.createdAt,
            sha256: await _sha256File(File(candidate.uri)),
          );
          final String key = _exactKey(
            sha256: withHash.sha256,
            sizeBytes: withHash.sizeBytes,
            mediaType: withHash.mediaType,
          );
          if (localByExact.containsKey(key)) {
            collisions += 1;
            continue;
          }
          localByExact[key] = withHash;
        } catch (_) {
          // Skip local files that disappeared or cannot be read.
        }
      }
    }

    await scanPass(scanStart);
    if (localScanned < (maxLocalAssets ~/ 3) &&
        scanStart.millisecondsSinceEpoch > 0 &&
        localScanned < maxLocalAssets) {
      await scanPass(DateTime.fromMillisecondsSinceEpoch(0));
    }

    final List<ReconciledBackup> matchedReconciled = <ReconciledBackup>[];
    final List<BackupCandidate> missingLocals = <BackupCandidate>[];
    final Set<String> usedRemote = <String>{};

    for (final BackupCandidate local in localByExact.values) {
      TelegramSavedMessageDocument? matchedDoc;
      final String exactKey = _exactKey(
        sha256: local.sha256,
        sizeBytes: local.sizeBytes,
        mediaType: local.mediaType,
      );
      final List<TelegramSavedMessageDocument>? exactCandidates =
          remoteExactByKey[exactKey];
      if (exactCandidates != null && exactCandidates.isNotEmpty) {
        for (final TelegramSavedMessageDocument doc in exactCandidates) {
          final String remoteKey = '${doc.remoteChatId}:${doc.remoteMessageId}';
          if (!usedRemote.contains(remoteKey)) {
            matchedDoc = doc;
            break;
          }
        }
      }

      if (matchedDoc == null && mode == ReconcileMode.exactThenLegacyFallback) {
        final String legacyKey = _legacyKey(
          fileName: p.basename(local.uri),
          sizeBytes: local.sizeBytes,
          mediaType: local.mediaType,
        );
        final List<TelegramSavedMessageDocument>? legacyCandidates =
            remoteLegacyByKey[legacyKey];
        if (legacyCandidates != null && legacyCandidates.isNotEmpty) {
          for (final TelegramSavedMessageDocument doc in legacyCandidates) {
            final String remoteKey =
                '${doc.remoteChatId}:${doc.remoteMessageId}';
            if (!usedRemote.contains(remoteKey)) {
              matchedDoc = doc;
              break;
            }
          }
        }
      }

      if (matchedDoc != null) {
        usedRemote.add(
          '${matchedDoc.remoteChatId}:${matchedDoc.remoteMessageId}',
        );
        matchedReconciled.add(
          ReconciledBackup(
            localId: local.localId,
            uri: local.uri,
            mediaType: local.mediaType,
            sizeBytes: local.sizeBytes,
            createdAt: local.createdAt,
            sha256: local.sha256,
            remoteChatId: matchedDoc.remoteChatId,
            remoteMessageId: matchedDoc.remoteMessageId,
          ),
        );
      } else {
        missingLocals.add(local);
      }
    }

    final int matchedBackedUp = await _uploadQueue.reconcileSucceededExact(
      matchedReconciled,
    );
    final int missingLocalQueued = await _uploadQueue.enqueue(missingLocals);
    onProgress?.call(
      SmartSyncProgressEvent(
        phase: SmartSyncProgressPhase.uploading,
        scanned: localScanned,
        scanTarget: scanTargetHint,
        uploadProcessed: 0,
        uploadTarget: missingLocalQueued,
      ),
    );

    int uploadProcessed = 0;
    int uploadSucceeded = 0;
    int uploadFailed = 0;
    bool constraintsDeferred = false;

    for (int i = 0; i < maxUploadLoops; i++) {
      final ProcessQueueResult batch = await processQueue(
        ignoreConstraints: false,
        maxJobs: uploadBatchSize,
      );
      if (batch.pausedForConstraints) {
        constraintsDeferred = true;
        onProgress?.call(
          SmartSyncProgressEvent(
            phase: SmartSyncProgressPhase.deferred,
            scanned: localScanned,
            scanTarget: scanTargetHint,
            uploadProcessed: uploadProcessed,
            uploadTarget: missingLocalQueued,
            constraintsDeferred: true,
          ),
        );
        break;
      }
      uploadProcessed += batch.processed;
      uploadSucceeded += batch.succeeded;
      uploadFailed += batch.failed;
      onProgress?.call(
        SmartSyncProgressEvent(
          phase: SmartSyncProgressPhase.uploading,
          scanned: localScanned,
          scanTarget: scanTargetHint,
          uploadProcessed: uploadProcessed,
          uploadTarget: missingLocalQueued,
        ),
      );
      if (batch.processed == 0) {
        break;
      }
    }

    final List<TelegramSavedMessageDocument> cloudOnlyDocuments = remoteDocs
        .where((TelegramSavedMessageDocument doc) {
          final String key = '${doc.remoteChatId}:${doc.remoteMessageId}';
          return !usedRemote.contains(key);
        })
        .toList(growable: false);
    final DateTime? nextCheckpoint = computeNextCheckpoint(maxScannedCreatedAt);
    if (nextCheckpoint != null) {
      await _settingsStore.saveCheckpoint(nextCheckpoint);
    }
    onProgress?.call(
      SmartSyncProgressEvent(
        phase: SmartSyncProgressPhase.done,
        scanned: localScanned,
        scanTarget: scanTargetHint,
        uploadProcessed: uploadProcessed,
        uploadTarget: missingLocalQueued,
      ),
    );

    return SmartSyncResult(
      localScanned: localScanned,
      matchedBackedUp: matchedBackedUp,
      missingLocalQueued: missingLocalQueued,
      uploadProcessed: uploadProcessed,
      uploadSucceeded: uploadSucceeded,
      uploadFailed: uploadFailed,
      cloudOnlyCount: cloudOnlyDocuments.length,
      collisions: collisions,
      constraintsDeferred: constraintsDeferred,
      finishedAt: DateTime.now(),
      cloudOnlyDocuments: cloudOnlyDocuments,
    );
  }

  String _legacyKey({
    required String fileName,
    required int sizeBytes,
    required MediaType mediaType,
  }) {
    return '${fileName.toLowerCase()}|$sizeBytes|${mediaType.value}';
  }

  String _exactKey({
    required String sha256,
    required int sizeBytes,
    required MediaType mediaType,
  }) {
    return '${sha256.toLowerCase()}|$sizeBytes|${mediaType.value}';
  }

  Future<String> _sha256File(File file) async {
    final String filePath = file.path;
    return Isolate.run<String>(() async {
      final Digest digest = await sha256.bind(File(filePath).openRead()).first;
      return digest.toString();
    });
  }

}

@visibleForTesting
DateTime? computeNextCheckpoint(DateTime? maxScannedCreatedAt) {
  if (maxScannedCreatedAt == null) {
    return null;
  }
  return maxScannedCreatedAt.add(const Duration(milliseconds: 1));
}
