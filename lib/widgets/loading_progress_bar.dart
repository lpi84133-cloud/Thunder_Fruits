import 'package:flutter/material.dart';

/// Horizontal, left-to-right filling progress bar used on the loading
/// screen. Fully driven by [progress] (0.0 - 1.0) so the bar fill and the
/// percentage label (rendered separately) are always perfectly in sync.
class LoadingProgressBar extends StatelessWidget {
  const LoadingProgressBar({
    super.key,
    required this.progress,
    required this.width,
    required this.height,
  });

  final double progress;
  final double width;
  final double height;

  @override
  Widget build(BuildContext context) {
    final clamped = progress.clamp(0.0, 1.0);
    return Container(
      width: width,
      height: height,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(height),
        border: Border.all(color: const Color(0xFFFFD54A), width: 1.6),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFFFFD54A).withValues(alpha: 0.35),
            blurRadius: 10,
            spreadRadius: 1,
          ),
        ],
      ),
      child: Align(
        alignment: Alignment.centerLeft,
        child: FractionallySizedBox(
          alignment: Alignment.centerLeft,
          widthFactor: clamped,
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(height),
              gradient: const LinearGradient(
                colors: [Color(0xFFFFF176), Color(0xFFFFA000), Color(0xFFFFD54A)],
              ),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFFFFECB3).withValues(alpha: 0.8),
                  blurRadius: 6,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
