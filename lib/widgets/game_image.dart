import 'package:flutter/material.dart';

/// Shared decode-size presets so the same [ResizeImage] cache key is used
/// both when precaching on the loading screen and when actually painting a
/// widget later - if the sizes didn't match exactly, the image would end up
/// being decoded twice (once per distinct cache key).
class AssetDecodeSize {
  static const int itemIcon = 180;
  static const int containerArt = 480;
  static const int zeus = 420;
  static const int logo = 520;
}

/// All source art in `assets/` is exported at 1024x1024 (or similar), far
/// bigger than it is ever shown on screen. Decoding it at full resolution
/// for every single fruit/crystal/basket on the board is what was causing
/// jank and high memory use with many containers on screen at once.
///
/// [GameImage] always asks the decoder to downsample to a sane target size
/// via `cacheWidth`/`cacheHeight`, which is both much faster/lighter and
/// produces a crisper result than decoding huge images and letting the
/// compositor scale them down. [precacheGameImage] uses the exact same
/// [ResizeImage] configuration so images decoded during the loading screen
/// are actually reused (same cache key) instead of being decoded twice.
class GameImage extends StatelessWidget {
  const GameImage(
    this.path, {
    super.key,
    required this.decodeSize,
    this.fit = BoxFit.contain,
    this.width,
    this.height,
  });

  final String path;

  /// Target decode size in physical pixels (roughly display size * device
  /// pixel ratio). Doesn't need to be exact - just close enough to avoid
  /// decoding art many times larger than it will ever be shown.
  final int decodeSize;
  final BoxFit fit;
  final double? width;
  final double? height;

  @override
  Widget build(BuildContext context) {
    return Image.asset(
      path,
      fit: fit,
      width: width,
      height: height,
      cacheWidth: decodeSize,
      filterQuality: FilterQuality.medium,
    );
  }
}

ImageProvider gameImageProvider(String path, {required int decodeSize}) {
  return ResizeImage(AssetImage(path), width: decodeSize);
}
