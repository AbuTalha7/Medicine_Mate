import 'dart:math' as math;

import 'package:flutter/material.dart';

class OnboardingPage extends StatefulWidget {
  final List<Color> gradientColors;
  final Widget illustration;
  final String title;
  final String description;
  final bool active;
  final bool disableAnimations;
  final double parallaxOffset;
  final Widget footer;
  final double viewPaddingBottom;

  const OnboardingPage({
    super.key,
    required this.gradientColors,
    required this.illustration,
    required this.title,
    required this.description,
    required this.active,
    required this.disableAnimations,
    required this.parallaxOffset,
    required this.footer,
    required this.viewPaddingBottom,
  });

  @override
  State<OnboardingPage> createState() => _OnboardingPageState();
}

class _OnboardingPageState extends State<OnboardingPage>
    with SingleTickerProviderStateMixin {
  late final AnimationController _entranceController;
  late final Animation<double> _scale;
  late final Animation<double> _illustrationFade;
  late final Animation<Offset> _titleSlide;
  late final Animation<double> _titleFade;
  late final Animation<Offset> _descriptionSlide;
  late final Animation<double> _descriptionFade;
  bool _wasActive = false;
  bool _wasReducedMotion = false;

  @override
  void initState() {
    super.initState();
    // One controller staggers the illustration and text entrance.
    _entranceController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 600),
    );
    _scale = Tween<double>(begin: 0.7, end: 1).animate(
      // easeOutBack adds a small overshoot as the illustration settles.
      CurvedAnimation(parent: _entranceController, curve: Curves.easeOutBack),
    );
    _illustrationFade = CurvedAnimation(
      parent: _entranceController,
      curve: const Interval(0, 0.8, curve: Curves.easeOut),
    );
    _titleFade = CurvedAnimation(
      parent: _entranceController,
      // Title and description start at different times for a gentle cascade.
      curve: const Interval(0.2, 0.78, curve: Curves.easeOut),
    );
    _titleSlide = Tween<Offset>(begin: const Offset(0, 0.12), end: Offset.zero)
        .animate(
          CurvedAnimation(
            parent: _entranceController,
            curve: const Interval(0.2, 0.78, curve: Curves.easeOut),
          ),
        );
    _descriptionFade = CurvedAnimation(
      parent: _entranceController,
      curve: const Interval(0.42, 0.98, curve: Curves.easeOut),
    );
    _descriptionSlide =
        Tween<Offset>(begin: const Offset(0, 0.12), end: Offset.zero).animate(
          CurvedAnimation(
            parent: _entranceController,
            curve: const Interval(0.42, 0.98, curve: Curves.easeOut),
          ),
        );
    _syncEntrance();
  }

  @override
  void didUpdateWidget(covariant OnboardingPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active != widget.active ||
        oldWidget.disableAnimations != widget.disableAnimations) {
      _syncEntrance();
    }
  }

  void _syncEntrance() {
    if (widget.disableAnimations) {
      _entranceController.stop();
      _entranceController.value = 1;
    } else if (widget.active) {
      if (!_wasActive || _wasReducedMotion) {
        _entranceController.forward(from: 0);
      }
    } else {
      _entranceController.stop();
      _entranceController.value = 0;
    }
    _wasActive = widget.active;
    _wasReducedMotion = widget.disableAnimations;
  }

  @override
  void dispose() {
    _entranceController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final viewPaddingBottom = MediaQuery.viewPaddingOf(context).bottom;
    return LayoutBuilder(
      builder: (context, constraints) {
        final bottomPadding =
            24 +
            (widget.viewPaddingBottom > viewPaddingBottom
                ? widget.viewPaddingBottom
                : viewPaddingBottom);
        final scaledBodyFontSize = MediaQuery.textScalerOf(context).scale(14);
        final minimumSheetHeight =
            240 + math.max(0, scaledBodyFontSize - 14) * 10 + viewPaddingBottom;
        final sheetHeight = math.min(
          constraints.maxHeight,
          math.max(constraints.maxHeight * 0.4, minimumSheetHeight),
        );
        final gradientHeight = constraints.maxHeight - sheetHeight;

        return Stack(
          fit: StackFit.expand,
          children: [
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: gradientHeight,
              child: ClipRect(
                child: Stack(
                  fit: StackFit.expand,
                  clipBehavior: Clip.hardEdge,
                  children: [
                    Positioned.fill(
                      child: Container(
                        key: ValueKey(
                          'onboarding-gradient-area-${widget.title}',
                        ),
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: widget.gradientColors,
                          ),
                        ),
                      ),
                    ),
                    const Positioned(
                      top: -56,
                      left: -52,
                      child: _Blob(size: 190, opacity: 0.12),
                    ),
                    const Positioned(
                      right: -44,
                      top: 54,
                      child: _Blob(size: 150, opacity: 0.1),
                    ),
                    const Positioned(
                      left: 52,
                      bottom: -96,
                      child: _Blob(size: 180, opacity: 0.08),
                    ),
                    Center(
                      child: RepaintBoundary(
                        child: ClipRect(
                          child: AnimatedBuilder(
                            animation: _entranceController,
                            builder: (context, child) => Transform.translate(
                              offset: Offset(widget.parallaxOffset, 0),
                              child: Transform.scale(
                                scale: _scale.value,
                                child: Opacity(
                                  opacity: _illustrationFade.value,
                                  child: child,
                                ),
                              ),
                            ),
                            child: widget.illustration,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: sheetHeight,
              child: Container(
                key: ValueKey('onboarding-sheet-${widget.title}'),
                decoration: BoxDecoration(
                  color: colorScheme.surface,
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(28),
                  ),
                ),
                child: Padding(
                  padding: EdgeInsets.fromLTRB(28, 20, 28, bottomPadding),
                  child: Column(
                    children: [
                      Expanded(
                        child: SingleChildScrollView(
                          physics: const ClampingScrollPhysics(),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              FadeTransition(
                                opacity: _titleFade,
                                child: SlideTransition(
                                  position: _titleSlide,
                                  child: Text(
                                    widget.title,
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      color: colorScheme.onSurface,
                                      fontSize: 22,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 8),
                              FadeTransition(
                                opacity: _descriptionFade,
                                child: SlideTransition(
                                  position: _descriptionSlide,
                                  child: Text(
                                    widget.description,
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      color: colorScheme.onSurfaceVariant,
                                      fontSize: 14,
                                      height: 1.5,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      widget.footer,
                    ],
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _Blob extends StatelessWidget {
  final double size;
  final double opacity;

  const _Blob({required this.size, required this.opacity});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: opacity),
        shape: BoxShape.circle,
      ),
    );
  }
}
