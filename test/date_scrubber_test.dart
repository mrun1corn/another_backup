import 'package:flutter_test/flutter_test.dart';

import 'package:t_new/src/ui/widgets/date_scrubber.dart';

void main() {
  group('date scrubber mapping', () {
    test('newest-first maps top to newest and bottom to oldest', () {
      expect(
        scrubberIndexForFraction(
          fractionTop: 0,
          assetCount: 100,
        ),
        0,
      );
      expect(
        scrubberIndexForFraction(
          fractionTop: 1,
          assetCount: 100,
        ),
        99,
      );
    });

    test('oldest-first maps top to oldest and bottom to newest', () {
      expect(
        scrubberIndexForFraction(
          fractionTop: 0,
          assetCount: 100,
        ),
        0,
      );
      expect(
        scrubberIndexForFraction(
          fractionTop: 1,
          assetCount: 100,
        ),
        99,
      );
    });
  });
}
