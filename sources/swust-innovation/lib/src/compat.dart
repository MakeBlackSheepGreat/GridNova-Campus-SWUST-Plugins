import 'package:flutter/material.dart';

class AppTheme {
  static const accent = Color(0xFF1557B0);
  static const outline = Color(0xFFD7DCE5);
  static const textSecondary = Color(0xFF4B5563);
  static const textTertiary = Color(0xFF6B7280);
  static const titleLarge = TextStyle(
    fontSize: 22,
    fontWeight: FontWeight.w700,
    color: Color(0xFF111827),
  );
  static const body = TextStyle(
    fontSize: 14,
    height: 1.5,
    color: Color(0xFF111827),
  );
  static const caption = TextStyle(
    fontSize: 12,
    height: 1.4,
    color: Color(0xFF4B5563),
  );
}

class Breakpoint {
  const Breakpoint(this.pagePadding);
  final double pagePadding;
  static Breakpoint of(BuildContext context) =>
      MediaQuery.sizeOf(context).width >= 600
          ? const Breakpoint(24)
          : const Breakpoint(16);
}

class ContentClamp extends StatelessWidget {
  const ContentClamp({super.key, required this.maxWidth, required this.child});
  final double maxWidth;
  final Widget child;
  @override
  Widget build(BuildContext context) => Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth), child: child));
}
