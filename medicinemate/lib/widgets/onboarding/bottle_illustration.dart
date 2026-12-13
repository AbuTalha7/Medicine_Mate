import 'package:flutter/material.dart';

class BottleIllustration extends StatefulWidget {
  final bool active;
  final bool disableAnimations;

  const BottleIllustration({
    super.key,
    required this.active,
    required this.disableAnimations,
  });

  @override
  State<BottleIllustration> createState() => _BottleIllustrationState();
}

class _BottleIllustrationState extends State<BottleIllustration>
    with SingleTickerProviderStateMixin {
  late final AnimationController _level;

  @override
  void initState() {
    super.initState();
    // Reversing the controller makes the bottle level rise after it falls.
    _level = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 5),
      value: 0.55,
    );
    _syncAnimation();
  }

  @override
  void didUpdateWidget(covariant BottleIllustration oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active != widget.active ||
        oldWidget.disableAnimations != widget.disableAnimations) {
      _syncAnimation();
    }
  }

  void _syncAnimation() {
    if (widget.disableAnimations) {
      _level.stop();
      _level.value = 0.55;
    } else if (widget.active) {
      // Stop the level animation when this slide is off screen.
      _level.repeat(reverse: true);
    } else {
      _level.stop();
      _level.value = 0.55;
    }
  }

  @override
  void dispose() {
    _level.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _level,
      builder: (context, _) {
        final level = 0.25 + _level.value * 0.55;
        final lowBadgeOpacity = ((0.52 - level) / 0.18).clamp(0.0, 1.0);
        return SizedBox(
          width: 190,
          height: 245,
          child: Stack(
            alignment: Alignment.topCenter,
            children: [
              Positioned(
                top: 4,
                child: Container(
                  width: 82,
                  height: 28,
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFC857),
                    borderRadius: BorderRadius.circular(8),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.14),
                        blurRadius: 12,
                        offset: const Offset(0, 5),
                      ),
                    ],
                  ),
                  child: Center(
                    child: Container(
                      width: 58,
                      height: 4,
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.5),
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                top: 27,
                child: Container(
                  width: 132,
                  height: 174,
                  padding: const EdgeInsets.all(9),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.96),
                    borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(15),
                      bottom: Radius.circular(26),
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.17),
                        blurRadius: 26,
                        offset: const Offset(0, 12),
                      ),
                    ],
                  ),
                  child: ClipRRect(
                    borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(9),
                      bottom: Radius.circular(20),
                    ),
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        Container(color: const Color(0xFFE0F2F1)),
                        Align(
                          alignment: Alignment.bottomCenter,
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 100),
                            height: 146 * level,
                            color: const Color(0xFF80CBC4),
                          ),
                        ),
                        Container(
                          width: 92,
                          height: 60,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 7,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.94),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: const [
                                Text(
                                  'MEDICINE',
                                  textScaler: TextScaler.noScaling,
                                  style: TextStyle(
                                    color: Color(0xFF245F68),
                                    fontSize: 10,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 0.8,
                                  ),
                                ),
                                SizedBox(height: 4),
                                SizedBox(
                                  width: 76,
                                  child: Divider(
                                    height: 1,
                                    color: Color(0xFF80CBC4),
                                  ),
                                ),
                                SizedBox(height: 4),
                                Text(
                                  'Daily supply',
                                  textScaler: TextScaler.noScaling,
                                  style: TextStyle(
                                    color: Color(0xFF547B80),
                                    fontSize: 9,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              Positioned(
                top: 112,
                right: 3,
                child: Opacity(
                  opacity: lowBadgeOpacity,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 7,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFE65353),
                      borderRadius: BorderRadius.circular(16),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.18),
                          blurRadius: 12,
                          offset: const Offset(0, 5),
                        ),
                      ],
                    ),
                    child: const Text(
                      'Low',
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 12,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
