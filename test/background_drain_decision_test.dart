import 'package:flutter_test/flutter_test.dart';

import 'package:t_new/src/background/background_tasks.dart';

void main() {
  group('decideBackgroundDrain', () {
    test('stops for constraints first', () {
      final BackgroundDrainDecision decision = decideBackgroundDrain(
        pausedForConstraints: true,
        processed: 10,
        elapsed: const Duration(seconds: 1),
        budget: const Duration(seconds: 60),
      );

      expect(decision, BackgroundDrainDecision.constraints);
    });

    test('stops for budget when elapsed reaches limit', () {
      final BackgroundDrainDecision decision = decideBackgroundDrain(
        pausedForConstraints: false,
        processed: 10,
        elapsed: const Duration(seconds: 60),
        budget: const Duration(seconds: 60),
      );

      expect(decision, BackgroundDrainDecision.budget);
    });

    test('stops for empty queue when nothing processed', () {
      final BackgroundDrainDecision decision = decideBackgroundDrain(
        pausedForConstraints: false,
        processed: 0,
        elapsed: const Duration(seconds: 5),
        budget: const Duration(seconds: 60),
      );

      expect(decision, BackgroundDrainDecision.emptyQueue);
    });

    test('continues when progress exists and budget remains', () {
      final BackgroundDrainDecision decision = decideBackgroundDrain(
        pausedForConstraints: false,
        processed: 3,
        elapsed: const Duration(seconds: 5),
        budget: const Duration(seconds: 60),
      );

      expect(decision, BackgroundDrainDecision.continueLoop);
    });
  });
}
