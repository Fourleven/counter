import 'package:flutter/material.dart';

import '../screens/onboarding/onboarding_motion.dart';

/// The Console logo for a header (pumpkin or Rudolph in season): still, and
/// decorative for screen readers.
class SeasonalMark extends StatelessWidget {
  const SeasonalMark({this.size = 21, super.key});
  final double size;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Builder(builder: (context) => ConsoleMark(size: size, color: Theme.of(context).brightness == Brightness.dark ? const Color(0xFFF5F0E6) : const Color(0xFF24242A))),
  );
}
