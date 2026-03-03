import 'dart:async';
import 'dart:math' as math;

import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../domain/models.dart';
import 'local_database.dart';

class UploadQueue {
  UploadQueue(this._database, {Uuid? uuid}) : _uuid = uuid ?? const Uuid();
  static const int _statusQueryChunkSize = 300;

  final LocalDatabase _database;
  final Uuid _uuid;
  final StreamController<UploadJobState> _jobsController =
      StreamController<UploadJobState>.broadcast();

  Stream<UploadJobState> watchJobs() => _jobsController.stream;

  Future<void> initialize() async {
    await _emit();
  }

  Future<void> dispose() async {
    await _jobsController.close();
    await _database.close();
  }

  Future<int> enqueue(List<BackupCandidate> items) async {
    if (items.isEmpty) {
      await _emit();
      return 0;
    }

    final Database db = await _database.instance;
    int inserted = 0;

    await db.transaction((Transaction txn) async {
      for (final BackupCandidate item in items) {
        final List<Map<String, Object?>> existing = await txn.rawQuery(
          '''
          SELECT id FROM upload_jobs
          WHERE local_id = ?
             OR (sha256 = ? AND size_bytes = ? AND created_at_ms = ?)
          LIMIT 1;
          ''',
          <Object?>[
            item.localId,
            item.sha256,
            item.sizeBytes,
            item.createdAt.millisecondsSinceEpoch,
          ],
        );

        if (existing.isNotEmpty) {
          continue;
        }

        final UploadJob job = UploadJob(
          id: _uuid.v4(),
          localId: item.localId,
          uri: item.uri,
          mediaType: item.mediaType,
          sizeBytes: item.sizeBytes,
          createdAt: item.createdAt,
          sha256: item.sha256,
          status: JobStatus.queued,
          retries: 0,
          updatedAt: DateTime.now(),
        );

        await txn.insert('upload_jobs', job.toDbMap());
        inserted += 1;
      }
    });

    await _emit();
    return inserted;
  }

  Future<int> enqueueSingle(BackupCandidate item) async {
    return enqueue(<BackupCandidate>[item]);
  }

  Future<bool> likelyExists({
    required String localId,
    required int sizeBytes,
    required DateTime createdAt,
  }) async {
    final Database db = await _database.instance;
    final List<Map<String, Object?>> rows = await db.rawQuery(
      '''
      SELECT id FROM upload_jobs
      WHERE local_id = ?
         OR (size_bytes = ? AND created_at_ms = ?)
      LIMIT 1;
      ''',
      <Object?>[localId, sizeBytes, createdAt.millisecondsSinceEpoch],
    );
    return rows.isNotEmpty;
  }

  Future<Map<String, JobStatus>> getStatusesForLocalIds(
    List<String> localIds,
  ) async {
    if (localIds.isEmpty) {
      return <String, JobStatus>{};
    }

    final Database db = await _database.instance;
    final Map<String, ({JobStatus status, int updatedAtMs})> latest =
        <String, ({JobStatus status, int updatedAtMs})>{};

    for (int i = 0; i < localIds.length; i += _statusQueryChunkSize) {
      final List<String> chunk = localIds.sublist(
        i,
        i + _statusQueryChunkSize > localIds.length
            ? localIds.length
            : i + _statusQueryChunkSize,
      );
      final String placeholders = List<String>.filled(
        chunk.length,
        '?',
      ).join(',');
      final List<Map<String, Object?>> rows = await db.rawQuery('''
        SELECT local_id, status, updated_at_ms
        FROM upload_jobs
        WHERE local_id IN ($placeholders);
        ''', chunk.cast<Object?>());

      for (final Map<String, Object?> row in rows) {
        final String? localId = row['local_id'] as String?;
        final String? statusValue = row['status'] as String?;
        final int? updatedAtMs = row['updated_at_ms'] as int?;
        if (localId == null || statusValue == null || updatedAtMs == null) {
          continue;
        }

        final JobStatus status;
        try {
          status = JobStatusX.fromValue(statusValue);
        } catch (_) {
          continue;
        }

        final ({JobStatus status, int updatedAtMs})? existing = latest[localId];
        if (existing == null || updatedAtMs > existing.updatedAtMs) {
          latest[localId] = (status: status, updatedAtMs: updatedAtMs);
        }
      }
    }

    return <String, JobStatus>{
      for (final MapEntry<String, ({JobStatus status, int updatedAtMs})> e
          in latest.entries)
        e.key: e.value.status,
    };
  }

  Future<Map<String, UploadJob>> getJobsByLocalIds(
    List<String> localIds,
  ) async {
    if (localIds.isEmpty) {
      return <String, UploadJob>{};
    }

    final Database db = await _database.instance;
    final Map<String, UploadJob> latest = <String, UploadJob>{};

    for (int i = 0; i < localIds.length; i += _statusQueryChunkSize) {
      final List<String> chunk = localIds.sublist(
        i,
        i + _statusQueryChunkSize > localIds.length
            ? localIds.length
            : i + _statusQueryChunkSize,
      );
      final String placeholders = List<String>.filled(
        chunk.length,
        '?',
      ).join(',');
      final List<Map<String, Object?>> rows = await db.rawQuery('''
        SELECT *
        FROM upload_jobs
        WHERE local_id IN ($placeholders);
        ''', chunk.cast<Object?>());

      for (final Map<String, Object?> row in rows) {
        final UploadJob job = UploadJob.fromDbMap(row);
        final UploadJob? existing = latest[job.localId];
        if (existing == null || job.updatedAt.isAfter(existing.updatedAt)) {
          latest[job.localId] = job;
        }
      }
    }

    return latest;
  }

  Future<UploadJob?> claimNextJob() async {
    final Database db = await _database.instance;
    final int now = DateTime.now().millisecondsSinceEpoch;

    final List<Map<String, Object?>> rows = await db.rawQuery(
      '''
      SELECT * FROM upload_jobs
      WHERE (status = ? OR status = ?)
        AND (next_attempt_at_ms IS NULL OR next_attempt_at_ms <= ?)
      ORDER BY CASE status WHEN ? THEN 0 ELSE 1 END, updated_at_ms ASC
      LIMIT 1;
      ''',
      <Object?>[
        JobStatus.queued.value,
        JobStatus.failed.value,
        now,
        JobStatus.queued.value,
      ],
    );

    if (rows.isEmpty) {
      return null;
    }
    return UploadJob.fromDbMap(rows.first);
  }

  Future<void> markUploading(String jobId) async {
    await _updateJob(jobId, <String, Object?>{
      'status': JobStatus.uploading.value,
      'error_code': null,
      'next_attempt_at_ms': null,
    });
  }

  Future<void> markSucceeded({
    required String jobId,
    required int remoteChatId,
    required int remoteMessageId,
  }) async {
    await _updateJob(jobId, <String, Object?>{
      'status': JobStatus.succeeded.value,
      'remote_chat_id': remoteChatId,
      'remote_message_id': remoteMessageId,
      'error_code': null,
      'next_attempt_at_ms': null,
    });
  }

  Future<void> markFailed({
    required UploadJob job,
    required String errorCode,
    bool retryable = true,
  }) async {
    final int retries = job.retries + 1;
    final DateTime now = DateTime.now();

    final int? nextAttemptMs = retryable
        ? now.add(_computeBackoff(retries)).millisecondsSinceEpoch
        : null;

    await _updateJob(job.id, <String, Object?>{
      'status': retryable ? JobStatus.failed.value : JobStatus.paused.value,
      'retries': retries,
      'error_code': errorCode,
      'next_attempt_at_ms': nextAttemptMs,
    });
  }

  Future<void> pauseAll(String reasonCode) async {
    final Database db = await _database.instance;
    await db.update(
      'upload_jobs',
      <String, Object?>{
        'status': JobStatus.paused.value,
        'error_code': reasonCode,
        'updated_at_ms': DateTime.now().millisecondsSinceEpoch,
      },
      where: 'status = ? OR status = ? OR status = ?',
      whereArgs: <Object?>[
        JobStatus.queued.value,
        JobStatus.failed.value,
        JobStatus.uploading.value,
      ],
    );
    await _emit();
  }

  Future<void> resetPausedToQueue() async {
    final Database db = await _database.instance;
    await db.update(
      'upload_jobs',
      <String, Object?>{
        'status': JobStatus.queued.value,
        'error_code': null,
        'next_attempt_at_ms': null,
        'updated_at_ms': DateTime.now().millisecondsSinceEpoch,
      },
      where: 'status = ? AND (error_code = ? OR error_code = ?)',
      whereArgs: <Object?>[
        JobStatus.paused.value,
        'constraints_not_met',
        'auth_required',
      ],
    );
    await _emit();
  }

  Future<void> clearMetadata() async {
    final Database db = await _database.instance;
    await db.delete('upload_jobs');
    await _emit();
  }

  Future<int> reconcileSucceededExact(List<ReconciledBackup> items) async {
    if (items.isEmpty) {
      await _emit();
      return 0;
    }

    final Database db = await _database.instance;
    int changed = 0;

    await db.transaction((Transaction txn) async {
      for (final ReconciledBackup item in items) {
        final List<Map<String, Object?>> existing = await txn.query(
          'upload_jobs',
          columns: <String>['id'],
          where: 'local_id = ?',
          whereArgs: <Object?>[item.localId],
          limit: 1,
        );

        final Map<String, Object?> fields = <String, Object?>{
          'local_id': item.localId,
          'uri': item.uri,
          'media_type': item.mediaType.value,
          'size_bytes': item.sizeBytes,
          'created_at_ms': item.createdAt.millisecondsSinceEpoch,
          'sha256': item.sha256,
          'status': JobStatus.succeeded.value,
          'retries': 0,
          'remote_chat_id': item.remoteChatId,
          'remote_message_id': item.remoteMessageId,
          'error_code': null,
          'next_attempt_at_ms': null,
          'updated_at_ms': DateTime.now().millisecondsSinceEpoch,
        };

        if (existing.isNotEmpty) {
          await txn.update(
            'upload_jobs',
            fields,
            where: 'id = ?',
            whereArgs: <Object?>[existing.first['id']],
          );
        } else {
          await txn.insert('upload_jobs', <String, Object?>{
            'id': _uuid.v4(),
            ...fields,
          });
        }
        changed += 1;
      }
    });

    await _emit();
    return changed;
  }

  Future<int> reconcileSucceeded(List<ReconciledBackup> items) {
    return reconcileSucceededExact(items);
  }

  Future<int> requeueRetryableFailures() async {
    final Database db = await _database.instance;
    final int updated = await db.rawUpdate(
      '''
      UPDATE upload_jobs
      SET status = ?, error_code = NULL, next_attempt_at_ms = NULL, updated_at_ms = ?
      WHERE status = ?
         OR (
              status = ?
              AND (error_code IS NULL OR (
                error_code NOT IN (?, ?, ?, ?, ?)
              ))
            );
      ''',
      <Object?>[
        JobStatus.queued.value,
        DateTime.now().millisecondsSinceEpoch,
        JobStatus.failed.value,
        JobStatus.paused.value,
        'constraints_not_met',
        'auth_required',
        'file_missing',
        'file_over_4gb',
        'file_over_2gb_non_premium',
      ],
    );
    await _emit();
    return updated;
  }

  Future<int> deleteByLocalIds(List<String> localIds) async {
    if (localIds.isEmpty) {
      return 0;
    }

    final Database db = await _database.instance;
    int deleted = 0;
    for (int i = 0; i < localIds.length; i += _statusQueryChunkSize) {
      final List<String> chunk = localIds.sublist(
        i,
        i + _statusQueryChunkSize > localIds.length
            ? localIds.length
            : i + _statusQueryChunkSize,
      );
      final String placeholders = List<String>.filled(
        chunk.length,
        '?',
      ).join(',');
      deleted += await db.rawDelete(
        'DELETE FROM upload_jobs WHERE local_id IN ($placeholders);',
        chunk.cast<Object?>(),
      );
    }
    await _emit();
    return deleted;
  }

  Future<void> _updateJob(String jobId, Map<String, Object?> changes) async {
    final Database db = await _database.instance;
    await db.update(
      'upload_jobs',
      <String, Object?>{
        ...changes,
        'updated_at_ms': DateTime.now().millisecondsSinceEpoch,
      },
      where: 'id = ?',
      whereArgs: <Object?>[jobId],
    );
    await _emit();
  }

  Duration _computeBackoff(int retries) {
    final int cappedRetries = math.min(retries, 6);
    final int baseSeconds = 5 * (1 << cappedRetries);
    final int jitterSeconds = math.Random().nextInt(5);
    final int totalSeconds = math.min(baseSeconds + jitterSeconds, 5 * 60);
    return Duration(seconds: totalSeconds);
  }

  Future<void> _emit() async {
    if (_jobsController.isClosed) {
      return;
    }
    final Database db = await _database.instance;
    final List<Map<String, Object?>> rows = await db.query(
      'upload_jobs',
      orderBy: 'updated_at_ms DESC',
      limit: 250,
    );
    final List<UploadJob> jobs = rows.map(UploadJob.fromDbMap).toList();
    _jobsController.add(UploadJobState.fromJobs(jobs));
  }
}
