import 'package:flutter/material.dart';

import 'game_image.dart';

class StatChip extends StatelessWidget {
  const StatChip({
    super.key,
    this.icon,
    required this.label,
    this.iconAsset,
    this.color = const Color(0xFFFFD54A),
  });

  final IconData? icon;
  final String? iconAsset;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.38),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.7), width: 1.2),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (iconAsset != null)
            GameImage(iconAsset!, decodeSize: 60, width: 18, height: 18)
          else
            Icon(icon, size: 16, color: color),
          const SizedBox(width: 5),
          Text(
            label,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 13,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class GameTopBar extends StatelessWidget {
  const GameTopBar({
    super.key,
    required this.level,
    required this.moves,
    required this.points,
    required this.hints,
    required this.crystals,
    required this.bestMoves,
    required this.onBack,
  });

  final int level;
  final int moves;
  final int points;
  final int hints;
  final int crystals;
  final int bestMoves;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 8, 10, 4),
        child: Column(
          children: [
            Row(
              children: [
                InkWell(
                  borderRadius: BorderRadius.circular(20),
                  onTap: onBack,
                  child: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.38),
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white24),
                    ),
                    child: const Icon(Icons.arrow_back, color: Colors.white, size: 18),
                  ),
                ),
                const SizedBox(width: 8),
                StatChip(icon: Icons.flag, label: 'Lvl $level'),
                const Spacer(),
                StatChip(
                  iconAsset: 'assets/golden_crystal_asset.webp',
                  label: '$points',
                  color: const Color(0xFFFFC107),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                StatChip(icon: Icons.swap_horiz, label: 'Moves $moves'),
                StatChip(icon: Icons.emoji_events, label: 'Best ${bestMoves == 0 ? '-' : bestMoves}'),
                StatChip(icon: Icons.lightbulb, label: 'Hints $hints', color: const Color(0xFF7CFF6B)),
                StatChip(
                  iconAsset: 'assets/blue_crystal_asset.webp',
                  label: '$crystals',
                  color: const Color(0xFF29B6F6),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
