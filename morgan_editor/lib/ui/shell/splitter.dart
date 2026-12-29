import 'package:flutter/material.dart';

/// A line between two panels that can be dragged.
class Splitter extends StatelessWidget {
  /// Between panels beside each other; otherwise one is below the other.
  final bool upright;
  final ValueChanged<double> onMove;
  const Splitter({super.key, this.upright = true, required this.onMove});

  @override
  Widget build(BuildContext context) => MouseRegion(
        cursor: upright ? SystemMouseCursors.resizeColumn : SystemMouseCursors.resizeRow,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onHorizontalDragUpdate: upright ? (e) => onMove(e.delta.dx) : null,
          onVerticalDragUpdate: upright ? null : (e) => onMove(e.delta.dy),
          child: upright
              ? const SizedBox(width: 5, child: Center(child: VerticalDivider(width: 1)))
              : const SizedBox(height: 5, child: Center(child: Divider(height: 1))),
        ),
      );
}
