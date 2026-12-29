import 'package:PiliPlus/common/assets.dart';
import 'package:flutter/painting.dart';

/// Small, aligned fan numbers on the original artwork. Keep a little space
/// between the tabular digits without widening the surrounding layout.
abstract final class BadgeNumberStyle {
  static const reply = TextStyle(
    fontFamily: Assets.digitalNum,
    fontSize: 8,
    fontWeight: FontWeight.w700,
    letterSpacing: 0.8,
  );

  static const author = TextStyle(
    fontFamily: Assets.digitalNum,
    fontSize: 11,
    fontWeight: FontWeight.w700,
    letterSpacing: 1.1,
    height: 1,
  );

  static const member = TextStyle(
    fontFamily: Assets.digitalNum,
    fontSize: 12,
    fontWeight: FontWeight.w700,
    letterSpacing: 1.2,
  );
}
