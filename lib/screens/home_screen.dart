import 'package:flutter/material.dart';

import '../core/insight.dart';
import '../services/storage_service.dart';
import '../widgets/game_image.dart';
import 'daily_tasks_screen.dart';
import 'game_screen.dart';
import 'webview_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  StorageService? _storage;

  @override
  void initState() {
    super.initState();
    Insight.screen('menu');
    StorageService.instance().then((s) {
      if (mounted) setState(() => _storage = s);
    });
  }

  void _refresh() => setState(() {});

  @override
  Widget build(BuildContext context) {
    final storage = _storage;
    final screenPx =
        (MediaQuery.sizeOf(context).width * MediaQuery.devicePixelRatioOf(context)).round();
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          GameImage('assets/bg1_asset.webp', decodeSize: screenPx, fit: BoxFit.cover),
          Container(color: Colors.black.withValues(alpha: 0.18)),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
              child: Column(
                children: [
                  Align(
                    alignment: Alignment.topRight,
                    child: _PointsBadge(points: storage?.totalPoints ?? 0),
                  ),
                  const Spacer(flex: 2),
                  GameImage(
                    'assets/Game_Name.webp',
                    decodeSize: AssetDecodeSize.logo,
                    width: 260,
                  ),
                  const Spacer(flex: 3),
                  _MenuButton(
                    label: storage == null
                        ? 'Play'
                        : 'Play  \u2022  Level ${storage.currentLevel}',
                    icon: Icons.play_arrow_rounded,
                    primary: true,
                    onTap: storage == null
                        ? null
                        : () async {
                            await Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) =>
                                    GameScreen(levelNumber: storage.currentLevel),
                              ),
                            );
                            _refresh();
                          },
                  ),
                  const SizedBox(height: 14),
                  _MenuButton(
                    label: 'Daily Tasks',
                    icon: Icons.checklist_rounded,
                    onTap: () async {
                      await Navigator.of(context).push(
                        MaterialPageRoute(builder: (_) => const DailyTasksScreen()),
                      );
                      _refresh();
                    },
                  ),
                  const Spacer(flex: 2),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      _LinkButton(
                        label: 'Privacy Policy',
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => const WebViewScreen(
                              title: 'Privacy Policy',
                              url: 'https://thunderfruits.com/privacy-policy.html',
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 18),
                      Container(width: 1, height: 14, color: Colors.white38),
                      const SizedBox(width: 18),
                      _LinkButton(
                        label: 'Support',
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => const WebViewScreen(
                              title: 'Support',
                              url: 'https://thunderfruits.com/support.html',
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PointsBadge extends StatelessWidget {
  const _PointsBadge({required this.points});
  final int points;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: const Color(0xFFFFD54A), width: 1.2),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          GameImage(
            'assets/golden_crystal_asset.webp',
            decodeSize: 60,
            width: 20,
            height: 20,
          ),
          const SizedBox(width: 6),
          Text(
            '$points',
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w800,
              fontSize: 15,
            ),
          ),
        ],
      ),
    );
  }
}

class _MenuButton extends StatelessWidget {
  const _MenuButton({
    required this.label,
    required this.icon,
    required this.onTap,
    this.primary = false,
  });

  final String label;
  final IconData icon;
  final VoidCallback? onTap;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      height: primary ? 62 : 52,
      child: ElevatedButton.icon(
        onPressed: onTap,
        icon: Icon(icon, size: primary ? 28 : 22),
        label: Text(
          label,
          style: TextStyle(
            fontSize: primary ? 19 : 16,
            fontWeight: FontWeight.w800,
          ),
        ),
        style: ElevatedButton.styleFrom(
          backgroundColor: primary ? const Color(0xFFFFC107) : Colors.black.withValues(alpha: 0.5),
          foregroundColor: primary ? const Color(0xFF3E2200) : Colors.white,
          elevation: primary ? 8 : 0,
          side: primary
              ? BorderSide.none
              : const BorderSide(color: Color(0xFFFFD54A), width: 1.2),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        ),
      ),
    );
  }
}

class _LinkButton extends StatelessWidget {
  const _LinkButton({required this.label, required this.onTap});
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Text(
        label,
        style: const TextStyle(
          color: Colors.white70,
          fontSize: 13,
          decoration: TextDecoration.underline,
          decorationColor: Colors.white54,
        ),
      ),
    );
  }
}
