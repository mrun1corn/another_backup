import 'package:flutter/material.dart';

class DateScrubber extends StatefulWidget {
  const DateScrubber({
    required this.timelineDates,
    required this.onJumpToIndex,
    super.key,
  });

  final List<DateTime> timelineDates;
  final ValueChanged<int> onJumpToIndex;

  @override
  State<DateScrubber> createState() => _DateScrubberState();
}

class _DateScrubberState extends State<DateScrubber> {
  double _fractionTop = 0;
  bool _dragging = false;

  @override
  Widget build(BuildContext context) {
    if (widget.timelineDates.isEmpty) {
      return const SizedBox.shrink();
    }

    final int index = scrubberIndexForFraction(
      fractionTop: _fractionTop,
      assetCount: widget.timelineDates.length,
    );
    final DateTime dt = widget.timelineDates[index];
    final String label = '${dt.year}-${dt.month.toString().padLeft(2, '0')}';

    return Positioned(
      top: 140,
      bottom: 100,
      right: 4,
      child: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints constraints) {
          final double height = constraints.maxHeight;
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (TapDownDetails details) {
              _updateFromLocalY(details.localPosition.dy, height);
            },
            onVerticalDragStart: (DragStartDetails details) {
              setState(() {
                _dragging = true;
              });
              _updateFromLocalY(details.localPosition.dy, height);
            },
            onVerticalDragUpdate: (DragUpdateDetails details) {
              _updateFromLocalY(details.localPosition.dy, height);
            },
            onVerticalDragEnd: (_) {
              setState(() {
                _dragging = false;
              });
            },
            child: Column(
              children: <Widget>[
                if (_dragging)
                  Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black87,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      label,
                      style: const TextStyle(color: Colors.white, fontSize: 12),
                    ),
                  ),
                Expanded(
                  child: Stack(
                    children: <Widget>[
                      Align(
                        alignment: Alignment.center,
                        child: Container(
                          width: 4,
                          decoration: BoxDecoration(
                            color: Colors.black26,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                      Align(
                        alignment: Alignment(0, (_fractionTop * 2) - 1),
                        child: Container(
                          width: 14,
                          height: 14,
                          decoration: BoxDecoration(
                            color: Colors.blue,
                            borderRadius: BorderRadius.circular(7),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  void _updateFromLocalY(double y, double height) {
    final double fractionTop = (y / height).clamp(0, 1);
    final int index = scrubberIndexForFraction(
      fractionTop: fractionTop,
      assetCount: widget.timelineDates.length,
    );
    setState(() {
      _fractionTop = fractionTop;
    });
    widget.onJumpToIndex(index);
  }
}

@visibleForTesting
int scrubberIndexForFraction({
  required double fractionTop,
  required int assetCount,
}) {
  if (assetCount <= 1) {
    return 0;
  }
  final double f = fractionTop.clamp(0, 1);
  return ((f * (assetCount - 1)).round()).clamp(0, assetCount - 1);
}
