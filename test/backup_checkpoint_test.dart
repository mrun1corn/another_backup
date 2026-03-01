import 'package:flutter_test/flutter_test.dart';

import 'package:t_new/src/services/backup_coordinator.dart';

void main() {
  group('computeNextCheckpoint', () {
    test('returns null when no max timestamp exists', () {
      expect(computeNextCheckpoint(null), isNull);
    });

    test('advances by exactly 1ms from max scanned timestamp', () {
      final DateTime maxScanned = DateTime.fromMillisecondsSinceEpoch(
        1234567890,
      );
      final DateTime? checkpoint = computeNextCheckpoint(maxScanned);

      expect(checkpoint, isNotNull);
      expect(
        checkpoint!.millisecondsSinceEpoch,
        maxScanned.millisecondsSinceEpoch + 1,
      );
    });
  });
}
