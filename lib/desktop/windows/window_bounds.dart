import 'dart:math' show min;
import 'dart:ui';

/// All coordinates are logical desktop units, including negative monitor origins.
Rect fitWindowsBounds(Rect workArea, Size size, List<double>? saved) {
  if (workArea.isEmpty || !workArea.isFinite) return Offset.zero & size;
  final width = min(size.width, workArea.width);
  final height = min(size.height, workArea.height);
  if (saved case [final x, final y]) {
    final position = Offset(x, y);
    if (workArea.contains(position)) {
      return Rect.fromLTWH(
        min(x, workArea.right - width),
        min(y, workArea.bottom - height),
        width,
        height,
      );
    }
  }
  return Rect.fromCenter(center: workArea.center, width: width, height: height);
}
