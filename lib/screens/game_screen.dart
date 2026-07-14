import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/insight.dart';
import '../game/game_controller.dart';
import '../services/storage_service.dart';
import '../widgets/container_widget.dart';
import '../widgets/game_image.dart';
import '../widgets/top_bar.dart';

class GameScreen extends StatefulWidget {
  const GameScreen({super.key, required this.levelNumber});

  final int levelNumber;

  @override
  State<GameScreen> createState() => _GameScreenState();
}

class _GameScreenState extends State<GameScreen> {
  GameController? _controller;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    Insight.screen('game');
    Insight.tag('level', '${widget.levelNumber}');
    final storage = await StorageService.instance();
    final controller = GameController(storage)..startLevel(widget.levelNumber);
    if (!mounted) return;
    setState(() => _controller = controller);
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    if (controller == null) {
      return const Scaffold(
        backgroundColor: Colors.black,
        body: Center(child: CircularProgressIndicator(color: Color(0xFFFFC107))),
      );
    }
    return ChangeNotifierProvider<GameController>.value(
      value: controller,
      child: const _GameView(),
    );
  }
}

class _GameView extends StatelessWidget {
  const _GameView();

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<GameController>();
    final level = controller.level!;
    final board = controller.board;

    final crossAxisCount = board.containers.length <= 8 ? 3 : 4;
    final screenPx = (MediaQuery.sizeOf(context).width * MediaQuery.devicePixelRatioOf(context)).round();

    return Scaffold(
      backgroundColor: const Color(0xFF120024),
      body: Stack(
        fit: StackFit.expand,
        children: [
          GameImage('assets/bg2_asset.webp', decodeSize: screenPx, fit: BoxFit.cover),
          // Push the (fairly busy) background scenery back visually so the
          // baskets/vases painted on top read clearly against it.
          Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Colors.black.withValues(alpha: 0.55),
                  Colors.black.withValues(alpha: 0.32),
                  Colors.black.withValues(alpha: 0.6),
                ],
              ),
            ),
          ),
          Column(
            children: [
              GameTopBar(
                level: level.number,
                moves: controller.moves,
                points: controller.totalPoints,
                hints: controller.hintsUsed,
                crystals: controller.crystalsCollectedThisLevel,
                bestMoves: controller.bestMovesForCurrentLevel,
                onBack: () => Navigator.of(context).maybePop(),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  child: Container(
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.22),
                      borderRadius: BorderRadius.circular(28),
                      border: Border.all(color: const Color(0xFFFFE9A8).withValues(alpha: 0.28)),
                    ),
                    padding: const EdgeInsets.all(10),
                    child: GridView.builder(
                      physics: const BouncingScrollPhysics(),
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: crossAxisCount,
                        childAspectRatio: 0.62,
                        crossAxisSpacing: 4,
                        mainAxisSpacing: 6,
                      ),
                      itemCount: board.containers.length,
                      itemBuilder: (context, index) {
                        final c = board.containers[index];
                        return Center(
                          child: ContainerWidget(
                            container: c,
                            isSelected: controller.selectedContainerId == c.id,
                            isHintSource: controller.hintMove?.from == c.id,
                            isHintTarget: controller.hintMove?.to == c.id,
                            onTap: () => controller.tapContainer(c.id),
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ),
              Padding(
                padding: EdgeInsets.fromLTRB(
                  20,
                  8,
                  20,
                  MediaQuery.of(context).viewPadding.bottom + 16,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: _ActionButton(
                        icon: Icons.refresh,
                        label: 'Restart',
                        onTap: controller.restart,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _ActionButton(
                        icon: Icons.lightbulb_outline,
                        label: 'Hint',
                        onTap: controller.useHint,
                        highlighted: true,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (controller.isWon) _ResultOverlay(won: true, level: level.number, controller: controller),
          if (controller.isLost) _ResultOverlay(won: false, level: level.number, controller: controller),
        ],
      ),
    );
  }
}

class _ActionButton extends StatelessWidget {
  const _ActionButton({
    required this.icon,
    required this.label,
    required this.onTap,
    this.highlighted = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    return ElevatedButton.icon(
      onPressed: onTap,
      icon: Icon(icon, size: 20),
      label: Text(label, style: const TextStyle(fontWeight: FontWeight.w700)),
      style: ElevatedButton.styleFrom(
        backgroundColor: highlighted ? const Color(0xFF7CFF6B) : Colors.black.withValues(alpha: 0.55),
        foregroundColor: highlighted ? const Color(0xFF083300) : Colors.white,
        padding: const EdgeInsets.symmetric(vertical: 12),
        side: highlighted ? BorderSide.none : const BorderSide(color: Color(0xFFFFD54A)),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
    );
  }
}

class _ResultOverlay extends StatelessWidget {
  const _ResultOverlay({required this.won, required this.level, required this.controller});

  final bool won;
  final int level;
  final GameController controller;

  @override
  Widget build(BuildContext context) {
    return Positioned.fill(
      child: Container(
        color: Colors.black.withValues(alpha: 0.72),
        child: Center(
          child: Container(
            margin: const EdgeInsets.symmetric(horizontal: 36),
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: const Color(0xFF241033),
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: const Color(0xFFFFD54A), width: 1.5),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                GameImage(
                  won ? 'assets/Zeus_joyful_asset.webp' : 'assets/Zeus_angry_asset.webp',
                  decodeSize: AssetDecodeSize.zeus,
                  width: 120,
                ),
                const SizedBox(height: 12),
                Text(
                  won ? 'Level Complete!' : 'No Moves Left',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 8),
                if (won)
                  Text(
                    '+${controller.sessionPoints} points  \u2022  ${controller.moves} moves',
                    style: const TextStyle(color: Color(0xFFFFD54A), fontSize: 15),
                  )
                else
                  const Text(
                    'The vases are stuck. Try again!',
                    style: TextStyle(color: Colors.white70, fontSize: 14),
                  ),
                const SizedBox(height: 20),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => Navigator.of(context).maybePop(),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.white,
                          side: const BorderSide(color: Colors.white54),
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        ),
                        child: const Text('Home'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: ElevatedButton(
                        onPressed: () {
                          if (won) {
                            controller.startLevel(level + 1);
                          } else {
                            controller.restart();
                          }
                        },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFFFFC107),
                          foregroundColor: const Color(0xFF3E2200),
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        ),
                        child: Text(won ? 'Next Level' : 'Retry'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
