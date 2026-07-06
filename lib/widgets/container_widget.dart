import 'package:flutter/material.dart';

import '../game/container_model.dart';
import '../game/item_type.dart';
import 'game_image.dart';

/// Renders a single basket / vase / thunder vessel with its stacked items.
///
/// Every measurement is derived from the box the parent actually grants
/// (via [LayoutBuilder]) instead of hard-coded pixel values. This is what
/// keeps it overflow-free on every screen size and grid configuration: the
/// old fixed-size version assumed a cell size that didn't always match what
/// the surrounding [GridView] provided.
class ContainerWidget extends StatelessWidget {
  const ContainerWidget({
    super.key,
    required this.container,
    required this.isSelected,
    required this.isHintSource,
    required this.isHintTarget,
    required this.onTap,
  });

  final GameContainer container;
  final bool isSelected;
  final bool isHintSource;
  final bool isHintTarget;
  final VoidCallback onTap;

  String get _backgroundAsset {
    switch (container.kind) {
      case ContainerKind.basket:
        return 'assets/golden_woven_basket_asset.webp';
      case ContainerKind.vase:
        return 'assets/Greek_vase_asset.webp';
      case ContainerKind.thunderVessel:
        return 'assets/golden_Thunder_Vessel_asset.webp';
    }
  }

  @override
  Widget build(BuildContext context) {
    final highlighted = isSelected || isHintSource || isHintTarget;
    final glowColor = isHintSource || isHintTarget
        ? const Color(0xFF7CFF6B)
        : const Color(0xFFFFD54A);

    return RepaintBoundary(
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedScale(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOut,
          scale: isSelected ? 1.06 : 1.0,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final w = constraints.maxWidth;
              final h = constraints.maxHeight;

              final plinthWidth = w * 0.92;
              final plinthHeight = h * 0.82;
              final artSize = w * 0.66;
              final itemSize = w * 0.34;
              final overlapStep = itemSize * 0.5;
              final itemsBottom = h * 0.2;

              return Stack(
                alignment: Alignment.bottomCenter,
                clipBehavior: Clip.none,
                children: [
                  Positioned(
                    bottom: 0,
                    child: Container(
                      width: w * 0.6,
                      height: h * 0.05,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: RadialGradient(
                          colors: [
                            Colors.black.withValues(alpha: 0.5),
                            Colors.black.withValues(alpha: 0.0),
                          ],
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    bottom: h * 0.03,
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 180),
                      width: plinthWidth,
                      height: plinthHeight,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(w * 0.2),
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Colors.black.withValues(alpha: 0.34),
                            Colors.black.withValues(alpha: 0.52),
                          ],
                        ),
                        border: Border.all(
                          color: highlighted
                              ? glowColor
                              : const Color(0xFFFFE9A8).withValues(alpha: 0.55),
                          width: highlighted ? 2.4 : 1.3,
                        ),
                        boxShadow: highlighted
                            ? [
                                BoxShadow(
                                  color: glowColor.withValues(alpha: 0.85),
                                  blurRadius: 16,
                                  spreadRadius: 1.5,
                                ),
                              ]
                            : [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.35),
                                  blurRadius: 6,
                                  offset: const Offset(0, 3),
                                ),
                              ],
                      ),
                    ),
                  ),
                  Positioned(
                    bottom: h * 0.09,
                    child: SizedBox(
                      width: artSize,
                      height: artSize,
                      child: GameImage(
                        _backgroundAsset,
                        decodeSize: AssetDecodeSize.containerArt,
                        fit: BoxFit.contain,
                      ),
                    ),
                  ),
                  Positioned(
                    bottom: itemsBottom,
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 220),
                      transitionBuilder: (child, anim) => FadeTransition(
                        opacity: anim,
                        child: ScaleTransition(scale: anim, child: child),
                      ),
                      child: SizedBox(
                        key: ValueKey(_stackSignature),
                        width: itemSize,
                        height: container.items.isEmpty
                            ? 0
                            : itemSize + overlapStep * (container.items.length - 1),
                        child: Stack(
                          clipBehavior: Clip.none,
                          children: [
                            for (var i = 0; i < container.items.length; i++)
                              Positioned(
                                bottom: overlapStep * i,
                                child: _ItemChip(item: container.items[i], size: itemSize),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  String get _stackSignature => container.items.map((e) => e.index).join('-');
}

class _ItemChip extends StatelessWidget {
  const _ItemChip({required this.item, required this.size});
  final ItemType item;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: Colors.white.withValues(alpha: 0.94),
        boxShadow: [
          BoxShadow(color: item.accentColor.withValues(alpha: 0.55), blurRadius: 5),
          const BoxShadow(color: Colors.black38, blurRadius: 3, offset: Offset(0, 2)),
        ],
      ),
      padding: EdgeInsets.all(size * 0.12),
      child: GameImage(
        item.assetPath,
        decodeSize: AssetDecodeSize.itemIcon,
        fit: BoxFit.contain,
      ),
    );
  }
}
