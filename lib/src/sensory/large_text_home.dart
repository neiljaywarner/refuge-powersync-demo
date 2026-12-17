// ignore: deprecated_member_use
import 'package:flutter/material.dart';

/// Overflow-safe home chrome when [FontScale.largest] is active.
class LargeTextHomeLayout extends StatelessWidget {
  /// Wraps [child] with large-type-friendly spacing.
  const LargeTextHomeLayout({super.key, required this.child});

  /// Test key for BDD and widget guards.
  static const Key layoutKey = Key('large_text_home_layout');

  /// Screen body composed by the demo shell.
  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    key: layoutKey,
    builder: (context, constraints) => SingleChildScrollView(
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: constraints.maxHeight),
        child: child,
      ),
    ),
  );
}
