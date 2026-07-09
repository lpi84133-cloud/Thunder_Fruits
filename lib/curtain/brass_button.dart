import 'package:flutter/material.dart';

// ------------------------------------------------------------
// BrassButton — pressable pill for gray-part promo/offline screens
// ------------------------------------------------------------
// Distinct visual style from the yellow gradient used elsewhere in
// the white part: a rounded brass-gold gradient with a soft rim
// highlight and a subtle inset shadow, plus a scale-and-glow reaction
// when pressed. Designed to sit on the busy Zeus artwork without
// blending in.
// ------------------------------------------------------------

class BrassButton extends StatefulWidget {
  const BrassButton({
    super.key,
    required this.label,
    required this.onTap,
    this.width,
    this.height = 56,
    this.busy = false,
  });

  final String label;
  final VoidCallback onTap;
  final double? width;
  final double height;
  final bool busy;

  @override
  State<BrassButton> createState() => _BrassButtonState();
}

class _BrassButtonState extends State<BrassButton> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final bool disabled = widget.busy;
    return GestureDetector(
      onTapDown: disabled ? null : (_) => setState(() => _down = true),
      onTapUp: disabled
          ? null
          : (_) {
              setState(() => _down = false);
              widget.onTap();
            },
      onTapCancel: disabled ? null : () => setState(() => _down = false),
      child: AnimatedScale(
        scale: _down ? 0.95 : 1.0,
        duration: const Duration(milliseconds: 90),
        curve: Curves.easeOut,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          width: widget.width,
          height: widget.height,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: <Color>[
                disabled ? const Color(0xFF9E7A2A) : const Color(0xFFFFD966),
                disabled ? const Color(0xFF5F4915) : const Color(0xFFB5851F),
              ],
            ),
            border: Border.all(
              color: Colors.white.withValues(alpha: 0.55),
              width: 1.4,
            ),
            boxShadow: <BoxShadow>[
              BoxShadow(
                color: const Color(0xFFFFCC55).withValues(alpha: _down ? 0.15 : 0.45),
                blurRadius: _down ? 8 : 18,
                spreadRadius: _down ? 0 : 1,
              ),
              const BoxShadow(
                color: Color(0x66000000),
                offset: Offset(0, 4),
                blurRadius: 10,
              ),
            ],
          ),
          alignment: Alignment.center,
          child: widget.busy
              ? const SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.6,
                    valueColor:
                        AlwaysStoppedAnimation<Color>(Color(0xFF3A2600)),
                  ),
                )
              : Text(
                  widget.label,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Color(0xFF2E1B00),
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.6,
                    height: 1.0,
                  ),
                ),
        ),
      ),
    );
  }
}

/// Slim outlined text pill used for Skip / secondary actions. Different
/// silhouette from BrassButton so the Accept vs Skip hierarchy is
/// obvious.
class SlateButton extends StatefulWidget {
  const SlateButton({
    super.key,
    required this.label,
    required this.onTap,
    this.width,
    this.height = 46,
  });

  final String label;
  final VoidCallback onTap;
  final double? width;
  final double height;

  @override
  State<SlateButton> createState() => _SlateButtonState();
}

class _SlateButtonState extends State<SlateButton> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown: (_) => setState(() => _down = true),
      onTapUp: (_) {
        setState(() => _down = false);
        widget.onTap();
      },
      onTapCancel: () => setState(() => _down = false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        width: widget.width,
        height: widget.height,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          color: Colors.black.withValues(alpha: _down ? 0.75 : 0.55),
          border: Border.all(
            color: Colors.white.withValues(alpha: 0.65),
            width: 1.2,
          ),
        ),
        alignment: Alignment.center,
        child: Text(
          widget.label,
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 15,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.4,
            height: 1.0,
          ),
        ),
      ),
    );
  }
}
