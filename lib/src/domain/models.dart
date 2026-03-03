import 'dart:convert';

enum MediaType { photo, video }

enum ThemePreference { system, light, dark }

extension ThemePreferenceX on ThemePreference {
  String get value {
    switch (this) {
      case ThemePreference.system:
        return 'system';
      case ThemePreference.light:
        return 'light';
      case ThemePreference.dark:
        return 'dark';
    }
  }

  static ThemePreference fromValue(String? value) {
    switch (value) {
      case 'light':
        return ThemePreference.light;
      case 'dark':
        return ThemePreference.dark;
      case 'system':
      default:
        return ThemePreference.system;
    }
  }
}

extension MediaTypeX on MediaType {
  String get value {
    switch (this) {
      case MediaType.photo:
        return 'photo';
      case MediaType.video:
        return 'video';
    }
  }

  static MediaType fromValue(String value) {
    switch (value) {
      case 'photo':
        return MediaType.photo;
      case 'video':
        return MediaType.video;
      default:
        throw ArgumentError('Unknown media type: $value');
    }
  }
}

class BackupCandidate {
  const BackupCandidate({
    required this.localId,
    required this.uri,
    required this.mediaType,
    required this.sizeBytes,
    required this.createdAt,
    required this.sha256,
  });

  final String localId;
  final String uri;
  final MediaType mediaType;
  final int sizeBytes;
  final DateTime createdAt;
  final String sha256;
}

enum JobStatus { queued, uploading, succeeded, failed, paused }

extension JobStatusX on JobStatus {
  String get value {
    switch (this) {
      case JobStatus.queued:
        return 'queued';
      case JobStatus.uploading:
        return 'uploading';
      case JobStatus.succeeded:
        return 'succeeded';
      case JobStatus.failed:
        return 'failed';
      case JobStatus.paused:
        return 'paused';
    }
  }

  static JobStatus fromValue(String value) {
    switch (value) {
      case 'queued':
        return JobStatus.queued;
      case 'uploading':
        return JobStatus.uploading;
      case 'succeeded':
        return JobStatus.succeeded;
      case 'failed':
        return JobStatus.failed;
      case 'paused':
        return JobStatus.paused;
      default:
        throw ArgumentError('Unknown job status: $value');
    }
  }
}

class UploadJob {
  const UploadJob({
    required this.id,
    required this.localId,
    required this.uri,
    required this.mediaType,
    required this.sizeBytes,
    required this.createdAt,
    required this.sha256,
    required this.status,
    required this.retries,
    required this.updatedAt,
    this.remoteChatId,
    this.remoteMessageId,
    this.errorCode,
    this.nextAttemptAt,
  });

  final String id;
  final String localId;
  final String uri;
  final MediaType mediaType;
  final int sizeBytes;
  final DateTime createdAt;
  final String sha256;
  final JobStatus status;
  final int retries;
  final int? remoteChatId;
  final int? remoteMessageId;
  final String? errorCode;
  final DateTime? nextAttemptAt;
  final DateTime updatedAt;

  Map<String, Object?> toDbMap() {
    return <String, Object?>{
      'id': id,
      'local_id': localId,
      'uri': uri,
      'media_type': mediaType.value,
      'size_bytes': sizeBytes,
      'created_at_ms': createdAt.millisecondsSinceEpoch,
      'sha256': sha256,
      'status': status.value,
      'retries': retries,
      'remote_chat_id': remoteChatId,
      'remote_message_id': remoteMessageId,
      'error_code': errorCode,
      'next_attempt_at_ms': nextAttemptAt?.millisecondsSinceEpoch,
      'updated_at_ms': updatedAt.millisecondsSinceEpoch,
    };
  }

  static UploadJob fromDbMap(Map<String, Object?> map) {
    return UploadJob(
      id: map['id']! as String,
      localId: map['local_id']! as String,
      uri: map['uri']! as String,
      mediaType: MediaTypeX.fromValue(map['media_type']! as String),
      sizeBytes: map['size_bytes']! as int,
      createdAt: DateTime.fromMillisecondsSinceEpoch(
        map['created_at_ms']! as int,
      ),
      sha256: map['sha256']! as String,
      status: JobStatusX.fromValue(map['status']! as String),
      retries: map['retries']! as int,
      remoteChatId: map['remote_chat_id'] as int?,
      remoteMessageId: map['remote_message_id'] as int?,
      errorCode: map['error_code'] as String?,
      nextAttemptAt: map['next_attempt_at_ms'] == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(
              map['next_attempt_at_ms']! as int,
            ),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(
        map['updated_at_ms']! as int,
      ),
    );
  }
}

class UploadJobState {
  const UploadJobState({
    required this.jobs,
    required this.queued,
    required this.uploading,
    required this.succeeded,
    required this.failed,
    required this.paused,
  });

  factory UploadJobState.fromJobs(List<UploadJob> jobs) {
    int queued = 0;
    int uploading = 0;
    int succeeded = 0;
    int failed = 0;
    int paused = 0;

    for (final UploadJob job in jobs) {
      switch (job.status) {
        case JobStatus.queued:
          queued++;
        case JobStatus.uploading:
          uploading++;
        case JobStatus.succeeded:
          succeeded++;
        case JobStatus.failed:
          failed++;
        case JobStatus.paused:
          paused++;
      }
    }

    return UploadJobState(
      jobs: jobs,
      queued: queued,
      uploading: uploading,
      succeeded: succeeded,
      failed: failed,
      paused: paused,
    );
  }

  final List<UploadJob> jobs;
  final int queued;
  final int uploading;
  final int succeeded;
  final int failed;
  final int paused;
}

class BackupSettings {
  const BackupSettings({
    required this.wifiOnly,
    required this.requireCharging,
    required this.autoBackupEnabled,
    required this.includeVideos,
    required this.includePhotos,
    required this.selectedBackupAlbumIds,
    required this.consentAccepted,
    required this.themePreference,
  });

  factory BackupSettings.defaults() {
    return const BackupSettings(
      wifiOnly: true,
      requireCharging: true,
      autoBackupEnabled: false,
      includeVideos: true,
      includePhotos: true,
      selectedBackupAlbumIds: <String>[],
      consentAccepted: false,
      themePreference: ThemePreference.system,
    );
  }

  factory BackupSettings.fromJsonString(String? jsonString) {
    if (jsonString == null || jsonString.isEmpty) {
      return BackupSettings.defaults();
    }

    final Object? raw = json.decode(jsonString);
    if (raw is! Map<String, dynamic>) {
      return BackupSettings.defaults();
    }

    return BackupSettings(
      wifiOnly: raw['wifiOnly'] as bool? ?? true,
      requireCharging: raw['requireCharging'] as bool? ?? true,
      autoBackupEnabled: raw['autoBackupEnabled'] as bool? ?? false,
      includeVideos: raw['includeVideos'] as bool? ?? true,
      includePhotos: raw['includePhotos'] as bool? ?? true,
      selectedBackupAlbumIds:
          (raw['selectedBackupAlbumIds'] as List<dynamic>? ?? const <dynamic>[])
              .map((dynamic value) => value.toString())
              .where((String value) => value.isNotEmpty)
              .toSet()
              .toList(growable: false),
      consentAccepted: raw['consentAccepted'] as bool? ?? false,
      themePreference: ThemePreferenceX.fromValue(
        raw['themePreference'] as String?,
      ),
    );
  }

  final bool wifiOnly;
  final bool requireCharging;
  final bool autoBackupEnabled;
  final bool includeVideos;
  final bool includePhotos;
  final List<String> selectedBackupAlbumIds;
  final bool consentAccepted;
  final ThemePreference themePreference;

  String toJsonString() {
    return json.encode(<String, Object>{
      'wifiOnly': wifiOnly,
      'requireCharging': requireCharging,
      'autoBackupEnabled': autoBackupEnabled,
      'includeVideos': includeVideos,
      'includePhotos': includePhotos,
      'selectedBackupAlbumIds': selectedBackupAlbumIds,
      'consentAccepted': consentAccepted,
      'themePreference': themePreference.value,
    });
  }

  BackupSettings copyWith({
    bool? wifiOnly,
    bool? requireCharging,
    bool? autoBackupEnabled,
    bool? includeVideos,
    bool? includePhotos,
    List<String>? selectedBackupAlbumIds,
    bool? consentAccepted,
    ThemePreference? themePreference,
  }) {
    return BackupSettings(
      wifiOnly: wifiOnly ?? this.wifiOnly,
      requireCharging: requireCharging ?? this.requireCharging,
      autoBackupEnabled: autoBackupEnabled ?? this.autoBackupEnabled,
      includeVideos: includeVideos ?? this.includeVideos,
      includePhotos: includePhotos ?? this.includePhotos,
      selectedBackupAlbumIds:
          selectedBackupAlbumIds ?? this.selectedBackupAlbumIds,
      consentAccepted: consentAccepted ?? this.consentAccepted,
      themePreference: themePreference ?? this.themePreference,
    );
  }
}

enum AuthStage { loggedOut, awaitingCode, awaitingPassword, authorized }

extension AuthStageX on AuthStage {
  String get value {
    switch (this) {
      case AuthStage.loggedOut:
        return 'logged_out';
      case AuthStage.awaitingCode:
        return 'awaiting_code';
      case AuthStage.awaitingPassword:
        return 'awaiting_password';
      case AuthStage.authorized:
        return 'authorized';
    }
  }

  static AuthStage fromValue(String value) {
    switch (value) {
      case 'logged_out':
        return AuthStage.loggedOut;
      case 'awaiting_code':
        return AuthStage.awaitingCode;
      case 'awaiting_password':
        return AuthStage.awaitingPassword;
      case 'authorized':
        return AuthStage.authorized;
      default:
        throw ArgumentError('Unknown auth stage: $value');
    }
  }
}

class AuthState {
  const AuthState({required this.stage, this.phoneNumber});

  final AuthStage stage;
  final String? phoneNumber;

  bool get isAuthorized => stage == AuthStage.authorized;
}

class TelegramUploadResult {
  const TelegramUploadResult({
    required this.remoteChatId,
    required this.remoteMessageId,
    required this.fileId,
  });

  final int remoteChatId;
  final int remoteMessageId;
  final String fileId;
}

class MediaFingerprint {
  const MediaFingerprint({
    required this.localId,
    required this.sha256,
    required this.sizeBytes,
    required this.createdAtMs,
    required this.mediaType,
  });

  final String localId;
  final String sha256;
  final int sizeBytes;
  final int createdAtMs;
  final MediaType mediaType;

  Map<String, Object> toJsonMap() {
    return <String, Object>{
      'localId': localId,
      'sha256': sha256,
      'sizeBytes': sizeBytes,
      'createdAtMs': createdAtMs,
      'mediaType': mediaType.value,
    };
  }

  static MediaFingerprint? fromJsonMap(Map<String, dynamic> map) {
    final String? localId = map['localId'] as String?;
    final String? sha256 = map['sha256'] as String?;
    final int? sizeBytes = map['sizeBytes'] as int?;
    final int? createdAtMs = map['createdAtMs'] as int?;
    final String? mediaTypeValue = map['mediaType'] as String?;
    if (localId == null ||
        localId.isEmpty ||
        sha256 == null ||
        sha256.isEmpty ||
        sizeBytes == null ||
        sizeBytes <= 0 ||
        createdAtMs == null ||
        mediaTypeValue == null ||
        mediaTypeValue.isEmpty) {
      return null;
    }

    try {
      return MediaFingerprint(
        localId: localId,
        sha256: sha256,
        sizeBytes: sizeBytes,
        createdAtMs: createdAtMs,
        mediaType: MediaTypeX.fromValue(mediaTypeValue),
      );
    } catch (_) {
      return null;
    }
  }
}

enum ReconcileMode { exactOnly, exactThenLegacyFallback }

class TelegramSavedMessageDocument {
  const TelegramSavedMessageDocument({
    required this.remoteChatId,
    required this.remoteMessageId,
    required this.fileName,
    required this.sizeBytes,
    required this.mediaType,
    required this.createdAt,
    this.fingerprint,
  });

  final int remoteChatId;
  final int remoteMessageId;
  final String fileName;
  final int sizeBytes;
  final MediaType mediaType;
  final DateTime createdAt;
  final MediaFingerprint? fingerprint;
}

class ReconciledBackup {
  const ReconciledBackup({
    required this.localId,
    required this.uri,
    required this.mediaType,
    required this.sizeBytes,
    required this.createdAt,
    required this.sha256,
    required this.remoteChatId,
    required this.remoteMessageId,
  });

  final String localId;
  final String uri;
  final MediaType mediaType;
  final int sizeBytes;
  final DateTime createdAt;
  final String sha256;
  final int remoteChatId;
  final int remoteMessageId;
}

class SmartSyncResult {
  const SmartSyncResult({
    required this.localScanned,
    required this.matchedBackedUp,
    required this.missingLocalQueued,
    required this.uploadProcessed,
    required this.uploadSucceeded,
    required this.uploadFailed,
    required this.cloudOnlyCount,
    required this.collisions,
    required this.constraintsDeferred,
    required this.finishedAt,
    required this.cloudOnlyDocuments,
  });

  final int localScanned;
  final int matchedBackedUp;
  final int missingLocalQueued;
  final int uploadProcessed;
  final int uploadSucceeded;
  final int uploadFailed;
  final int cloudOnlyCount;
  final int collisions;
  final bool constraintsDeferred;
  final DateTime finishedAt;
  final List<TelegramSavedMessageDocument> cloudOnlyDocuments;
}
