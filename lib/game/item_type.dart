import 'package:flutter/material.dart';

/// All sortable item kinds in the game, ordered by unlock progression.
enum ItemType {
  apple,
  orange,
  lemon,
  pear,
  grape,
  cherry,
  watermelon,
  blueCrystal,
  goldCrystal,
}

extension ItemTypeAssets on ItemType {
  String get assetPath {
    switch (this) {
      case ItemType.apple:
        return 'assets/red_apple_asset.webp';
      case ItemType.orange:
        return 'assets/orange_asset.webp';
      case ItemType.lemon:
        return 'assets/lemon_asset.webp';
      case ItemType.pear:
        return 'assets/green_pear_asset.webp';
      case ItemType.grape:
        return 'assets/bunch_of_purple_grapes_asset.webp';
      case ItemType.cherry:
        return 'assets/cherries_asset.webp';
      case ItemType.watermelon:
        return 'assets/watermelon_slice_asset.webp';
      case ItemType.blueCrystal:
        return 'assets/blue_crystal_asset.webp';
      case ItemType.goldCrystal:
        return 'assets/golden_crystal_asset.webp';
    }
  }

  String get displayName {
    switch (this) {
      case ItemType.apple:
        return 'Apple';
      case ItemType.orange:
        return 'Orange';
      case ItemType.lemon:
        return 'Lemon';
      case ItemType.pear:
        return 'Pear';
      case ItemType.grape:
        return 'Grapes';
      case ItemType.cherry:
        return 'Cherries';
      case ItemType.watermelon:
        return 'Watermelon';
      case ItemType.blueCrystal:
        return 'Blue Crystal';
      case ItemType.goldCrystal:
        return 'Gold Crystal';
    }
  }

  bool get isCrystal => this == ItemType.blueCrystal || this == ItemType.goldCrystal;

  Color get accentColor {
    switch (this) {
      case ItemType.apple:
        return const Color(0xFFE53935);
      case ItemType.orange:
        return const Color(0xFFFB8C00);
      case ItemType.lemon:
        return const Color(0xFFFDD835);
      case ItemType.pear:
        return const Color(0xFF7CB342);
      case ItemType.grape:
        return const Color(0xFF8E24AA);
      case ItemType.cherry:
        return const Color(0xFFD81B60);
      case ItemType.watermelon:
        return const Color(0xFF43A047);
      case ItemType.blueCrystal:
        return const Color(0xFF29B6F6);
      case ItemType.goldCrystal:
        return const Color(0xFFFFC107);
    }
  }
}
