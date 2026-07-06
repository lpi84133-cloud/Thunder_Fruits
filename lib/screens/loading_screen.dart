import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../game/item_type.dart';
import '../game/level.dart';
import '../services/storage_service.dart';
import '../widgets/animated_dots_text.dart';
import '../widgets/game_image.dart';
import '../widgets/loading_progress_bar.dart';
import 'home_screen.dart';

/// First screen shown on app start.
///
/// Unlike the rest of the app (which is locked to portrait) this screen
/// follows the device rotation, showing either the vertical or the
/// horizontal artwork. The progress bar and the percentage label are both
/// driven by a single [AnimationController] so they can never drift out of
/// sync, and the whole sequence is wrapped in hard timeouts so it can never
/// get stuck (e.g. frozen at 97%) - it always reaches 100% and navigates
/// onward, in well under 10 seconds.
class LoadingScreen extends StatefulWidget {
  const LoadingScreen({super.key});

  @override
  State<LoadingScreen> createState() => _LoadingScreenState();
}

class _LoadingScreenState extends State<LoadingScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  bool _navigated = false;

  static const _overallDeadline = Duration(seconds: 9);

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 300),
      value: 0.0,
    );

    // The loading screen alone is allowed to rotate freely with the device.
    SystemChrome.setPreferredOrientations(const [
      DeviceOrientation.portraitUp,
      DeviceOrientation.portraitDown,
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);

    WidgetsBinding.instance.addPostFrameCallback((_) => _startLoading());
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _startLoading() async {
    await Future.any([_runStages(), Future.delayed(_overallDeadline)]);
    await _finishAndGo();
  }

  Future<void> _runStages() async {
    await _stage(_initServices, target: 0.18, minVisualDelay: const Duration(milliseconds: 300));
    await _stage(_precacheGameplayAssets, target: 0.55, minVisualDelay: const Duration(milliseconds: 550));
    await _stage(_precacheUiAssets, target: 0.85, minVisualDelay: const Duration(milliseconds: 450));
    await _stage(_prepareFirstLevel, target: 0.99, minVisualDelay: const Duration(milliseconds: 350));
  }

  Future<void> _stage(
    Future<void> Function() work, {
    required double target,
    required Duration minVisualDelay,
    Duration stageTimeout = const Duration(seconds: 3),
  }) async {
    if (_navigated || !mounted) return;
    await Future.wait([
      _safeWork(work, stageTimeout),
      Future.delayed(minVisualDelay),
    ]);
    if (_navigated || !mounted) return;
    await _controller.animateTo(
      target,
      duration: const Duration(milliseconds: 350),
      curve: Curves.easeOut,
    );
  }

  Future<void> _safeWork(Future<void> Function() work, Duration timeout) async {
    try {
      await work().timeout(timeout);
    } catch (_) {
      // Loading must never get stuck on a single failed/slow step.
    }
  }

  Future<void> _initServices() async {
    final storage = await StorageService.instance();
    await storage.ensureFreshDay();
  }

  Future<void> _precacheGameplayAssets() async {
    if (!mounted) return;
    final itemPaths = <String>[for (final type in ItemType.values) type.assetPath];
    final containerPaths = <String>[
      'assets/golden_woven_basket_asset.webp',
      'assets/Greek_vase_asset.webp',
      'assets/golden_Thunder_Vessel_asset.webp',
    ];
    for (final path in itemPaths) {
      if (!mounted) return;
      await _precache(path, AssetDecodeSize.itemIcon);
    }
    for (final path in containerPaths) {
      if (!mounted) return;
      await _precache(path, AssetDecodeSize.containerArt);
    }
  }

  Future<void> _precacheUiAssets() async {
    if (!mounted) return;
    final backgrounds = <String>[
      'assets/bg1_asset.webp',
      'assets/bg2_asset.webp',
      'assets/bg3_asset.webp',
    ];
    final zeus = <String>[
      'assets/Zeus_standing_asset.webp',
      'assets/Zeus_joyful_asset.webp',
      'assets/Zeus_angry_asset.webp',
    ];
    for (final path in backgrounds) {
      if (!mounted) return;
      await _precache(path, 900);
    }
    for (final path in zeus) {
      if (!mounted) return;
      await _precache(path, AssetDecodeSize.zeus);
    }
    if (!mounted) return;
    await _precache('assets/Game_Name.webp', AssetDecodeSize.logo);
  }

  Future<void> _precache(String path, int decodeSize) async {
    try {
      await precacheImage(gameImageProvider(path, decodeSize: decodeSize), context);
    } catch (_) {
      // Ignore individual asset failures; visuals will still lazy-load.
    }
  }

  Future<void> _prepareFirstLevel() async {
    final storage = await StorageService.instance();
    LevelGenerator().generate(storage.currentLevel);
  }

  Future<void> _finishAndGo() async {
    if (_navigated) return;
    _navigated = true;

    if (mounted && _controller.value < 1.0) {
      try {
        await _controller.animateTo(
          1.0,
          duration: const Duration(milliseconds: 280),
          curve: Curves.easeOut,
        );
      } catch (_) {
        // Widget may already be gone; the value simply won't animate.
      }
    }

    await Future.delayed(const Duration(milliseconds: 220));
    if (!mounted) return;

    await SystemChrome.setPreferredOrientations(const [
      DeviceOrientation.portraitUp,
      DeviceOrientation.portraitDown,
    ]);

    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (_) => const HomeScreen()),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: OrientationBuilder(
        builder: (context, orientation) {
          final isPortrait = orientation == Orientation.portrait;
          final size = MediaQuery.sizeOf(context);
          final bgAsset = isPortrait
              ? 'assets/Vertical_Loading_Screen.webp'
              : 'assets/Horizontal_Loading_Screen.webp';
          final barWidth = isPortrait ? size.width * 0.7 : size.width * 0.5;
          final barHeight = isPortrait ? 18.0 : 18.0;
          final labelSize = isPortrait ? 24.0 : 24.0;
          final pctSize = isPortrait ? 20.0 : 21.0;

          final screenPx = (size.width * MediaQuery.devicePixelRatioOf(context)).round();
          return Stack(
            fit: StackFit.expand,
            children: [
              GameImage(bgAsset, decodeSize: screenPx, fit: BoxFit.cover),
              Align(
                alignment: isPortrait ? const Alignment(0, 0.8) : const Alignment(0, 0.62),
                child: AnimatedBuilder(
                  animation: _controller,
                  builder: (context, _) {
                    final percent = (_controller.value * 100).clamp(0, 100).round();
                    return Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          width: barWidth < 170 ? 170 : barWidth,
                          child: Center(
                            child: AnimatedDotsText(
                              text: 'Loading',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: labelSize,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 1.2,
                                shadows: const [
                                  Shadow(color: Colors.black87, blurRadius: 8),
                                ],
                              ),
                            ),
                          ),
                        ),
                        SizedBox(height: isPortrait ? 14 : 12),
                        LoadingProgressBar(
                          progress: _controller.value,
                          width: barWidth,
                          height: barHeight,
                        ),
                        SizedBox(height: isPortrait ? 10 : 8),
                        Text(
                          '$percent%',
                          style: TextStyle(
                            color: const Color(0xFFFFD54A),
                            fontSize: pctSize,
                            fontWeight: FontWeight.w800,
                            shadows: const [
                              Shadow(color: Colors.black87, blurRadius: 8),
                            ],
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
