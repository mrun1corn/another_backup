import 'package:flutter_test/flutter_test.dart';

import 'package:t_new/src/domain/models.dart';
import 'package:t_new/src/telegram/telegram_gateway.dart';

void main() {
  group('backup caption metadata', () {
    test('encodes and decodes MediaFingerprint', () {
      const MediaFingerprint fingerprint = MediaFingerprint(
        localId: 'asset-123',
        sha256: 'abc123def456',
        sizeBytes: 987654,
        createdAtMs: 1735689600000,
        mediaType: MediaType.photo,
      );

      final String caption = encodeBackupCaption(fingerprint);
      final MediaFingerprint? decoded = parseBackupCaption(caption);

      expect(decoded, isNotNull);
      expect(decoded!.localId, fingerprint.localId);
      expect(decoded.sha256, fingerprint.sha256);
      expect(decoded.sizeBytes, fingerprint.sizeBytes);
      expect(decoded.createdAtMs, fingerprint.createdAtMs);
      expect(decoded.mediaType, fingerprint.mediaType);
    });

    test('returns null for malformed caption', () {
      expect(parseBackupCaption(null), isNull);
      expect(parseBackupCaption(''), isNull);
      expect(parseBackupCaption('Backup photo 2026-02-28T00:00:00Z'), isNull);
      expect(parseBackupCaption('backup_v=2;meta=%%%'), isNull);
    });

    test('returns null for incomplete metadata payload', () {
      const String invalidCaption =
          'backup_v=2;meta=eyJzaGEyNTYiOiJhYmMiLCJzaXplQnl0ZXMiOjEyM30';
      expect(parseBackupCaption(invalidCaption), isNull);
    });
  });
}
