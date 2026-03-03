import 'package:flutter_test/flutter_test.dart';

import 'package:t_new/src/ui/workflow_models.dart';

void main() {
  group('sync progress', () {
    test('scan phase contributes weighted progress', () {
      const SyncProgress progress = SyncProgress(
        phase: SyncPhase.scanning,
        scanned: 50,
        scanTarget: 100,
      );

      expect(progress.fraction, closeTo(0.2, 0.0001));
      expect(progress.label, 'Scanning 50/100');
    });

    test('upload phase contributes weighted progress', () {
      const SyncProgress progress = SyncProgress(
        phase: SyncPhase.uploading,
        scanned: 100,
        scanTarget: 100,
        uploaded: 25,
        uploadTarget: 100,
      );

      expect(progress.fraction, closeTo(0.55, 0.0001));
      expect(progress.label, 'Uploading 25/100');
    });

    test('done phase is complete', () {
      const SyncProgress progress = SyncProgress(phase: SyncPhase.done);
      expect(progress.fraction, 1);
      expect(progress.label, 'Completed');
    });
  });
}
