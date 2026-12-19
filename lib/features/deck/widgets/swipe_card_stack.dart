import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/byte_formatter.dart';
import '../../../data/models/media_item.dart';
import '../../../intelligence/models/analysis_result.dart';
import '../../../intelligence/models/cull_badge.dart';
import '../deck_controller.dart';

enum SwipeDirection { left, right, up }

class SwipeCardStackController {
  _SwipeCardStackState? _state;

  void _attach(_SwipeCardStackState state) {
    _state = state;
  }

  void _detach(_SwipeCardStackState state) {
    if (_state == state) {
      _state = null;
    }
  }

  Future<void> swipe(SwipeDirection direction) async {
    await _state?.triggerProgrammaticSwipe(direction);
  }
}

class SwipeCardStack extends StatefulWidget {
  const SwipeCardStack({
    required this.items,
    required this.thumbnailCache,
    required this.controller,
    required this.onSwipeCommitted,
    required this.onTapCard,
    super.key,
  });

  final List<MediaItem> items;
  final ThumbnailCache thumbnailCache;
  final SwipeCardStackController controller;
  final ValueChanged<SwipeDirection> onSwipeCommitted;
  final ValueChanged<MediaItem> onTapCard;

  @override
  State<SwipeCardStack> createState() => _SwipeCardStackState();
}

class _SwipeCardStackState extends State<SwipeCardStack>
    with SingleTickerProviderStateMixin {
  static const double _horizontalThresholdFraction = 0.27;
  static const double _upThresholdPx = 105;
  static const double _horizontalVelocityThreshold = 700;
  static const double _upVelocityThreshold = 680;
  static const double _maxRotationRadians = 0.16;

  late final AnimationController _animationController;
  Animation<Offset>? _offsetAnimation;
  Offset _dragOffset = Offset.zero;
  Size _cardSize = const Size(340, 500);
  SwipeDirection? _pendingDirection;
  bool _crossedThreshold = false;
  bool _isAnimatingOut = false;

  @override
  void initState() {
    super.initState();
    widget.controller._attach(this);
    _animationController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
    )..addListener(_onAnimationTick);
    _animationController.addStatusListener(_onAnimationStatus);
  }

  @override
  void didUpdateWidget(covariant SwipeCardStack oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller._detach(this);
      widget.controller._attach(this);
    }

    final oldTopId = oldWidget.items.isEmpty ? null : oldWidget.items.first.id;
    final newTopId = widget.items.isEmpty ? null : widget.items.first.id;
    if (oldTopId != newTopId && !_isAnimatingOut) {
      _resetDragState();
    }
  }

  @override
  void dispose() {
    widget.controller._detach(this);
    _animationController
      ..removeListener(_onAnimationTick)
      ..removeStatusListener(_onAnimationStatus)
      ..dispose();
    super.dispose();
  }

  void _onAnimationTick() {
    final animation = _offsetAnimation;
    if (animation == null) {
      return;
    }
    setState(() {
      _dragOffset = animation.value;
    });
  }

  void _onAnimationStatus(AnimationStatus status) {
    if (status != AnimationStatus.completed) {
      return;
    }
    final committed = _pendingDirection;
    _pendingDirection = null;
    _isAnimatingOut = false;
    _offsetAnimation = null;

    if (committed != null) {
      setState(() {
        _dragOffset = Offset.zero;
        _crossedThreshold = false;
      });
      widget.onSwipeCommitted(committed);
    } else {
      _resetDragState();
    }
  }

  void _resetDragState() {
    if (_dragOffset == Offset.zero && !_crossedThreshold) {
      return;
    }
    setState(() {
      _dragOffset = Offset.zero;
      _crossedThreshold = false;
    });
  }

  SwipeDirection? _resolveDirection(
    Offset offset, {
    Offset velocity = Offset.zero,
  }) {
    final horizontalThreshold = _cardSize.width * _horizontalThresholdFraction;
    final absX = offset.dx.abs();
    final absY = offset.dy.abs();

    final isUpIntent =
        offset.dy < 0 && (absY > absX * 1.1 || velocity.dy < -_upVelocityThreshold);

    if (isUpIntent &&
        (offset.dy <= -_upThresholdPx ||
            velocity.dy <= -_upVelocityThreshold)) {
      return SwipeDirection.up;
    }

    if (offset.dx <= -horizontalThreshold ||
        velocity.dx <= -_horizontalVelocityThreshold) {
      return SwipeDirection.left;
    }

    if (offset.dx >= horizontalThreshold ||
        velocity.dx >= _horizontalVelocityThreshold) {
      return SwipeDirection.right;
    }

    return null;
  }

  SwipeDirection? _visualDirection(Offset offset) {
    if (offset.distance < 12) {
      return null;
    }
    if (offset.dy < 0 && offset.dy.abs() > offset.dx.abs() * 1.15) {
      return SwipeDirection.up;
    }
    if (offset.dx < 0) {
      return SwipeDirection.left;
    }
    if (offset.dx > 0) {
      return SwipeDirection.right;
    }
    return null;
  }

  double _visualProgress(Offset offset, SwipeDirection? direction) {
    if (direction == null) {
      return 0;
    }
    switch (direction) {
      case SwipeDirection.left:
      case SwipeDirection.right:
        final threshold = math.max(1, _cardSize.width * _horizontalThresholdFraction);
        return (offset.dx.abs() / threshold).clamp(0.0, 1.0);
      case SwipeDirection.up:
        return (offset.dy.abs() / _upThresholdPx).clamp(0.0, 1.0);
    }
  }

  Future<void> triggerProgrammaticSwipe(SwipeDirection direction) async {
    if (widget.items.isEmpty || _isAnimatingOut) {
      return;
    }
    unawaited(HapticFeedback.mediumImpact());
    _animateOut(direction);
  }

  void _animateOut(SwipeDirection direction) {
    final target = switch (direction) {
      SwipeDirection.left => Offset(-_cardSize.width * 1.45, _dragOffset.dy * 0.4),
      SwipeDirection.right => Offset(_cardSize.width * 1.45, _dragOffset.dy * 0.4),
      SwipeDirection.up => Offset(_dragOffset.dx * 0.25, -_cardSize.height * 1.25),
    };

    _pendingDirection = direction;
    _isAnimatingOut = true;
    _animationController
      ..duration = const Duration(milliseconds: 210)
      ..reset();
    _offsetAnimation = Tween<Offset>(
      begin: _dragOffset,
      end: target,
    ).animate(
      CurvedAnimation(
        parent: _animationController,
        curve: Curves.easeOutCubic,
      ),
    );
    unawaited(_animationController.forward());
  }

  void _animateBackToCenter() {
    _pendingDirection = null;
    _isAnimatingOut = false;
    _animationController
      ..duration = const Duration(milliseconds: 240)
      ..reset();
    _offsetAnimation = Tween<Offset>(
      begin: _dragOffset,
      end: Offset.zero,
    ).animate(
      CurvedAnimation(
        parent: _animationController,
        curve: Curves.easeOutBack,
      ),
    );
    unawaited(_animationController.forward());
  }

  void _handlePanStart(DragStartDetails details) {
    if (_isAnimatingOut) {
      return;
    }
    if (_animationController.isAnimating) {
      _animationController.stop();
      _offsetAnimation = null;
    }
  }

  void _handlePanUpdate(DragUpdateDetails details) {
    if (_isAnimatingOut) {
      return;
    }
    final nextOffset = _dragOffset + details.delta;
    final crossesNow = _resolveDirection(nextOffset) != null;
    if (crossesNow && !_crossedThreshold) {
      unawaited(HapticFeedback.lightImpact());
    }
    setState(() {
      _dragOffset = nextOffset;
      _crossedThreshold = crossesNow;
    });
  }

  void _handlePanEnd(DragEndDetails details) {
    if (_isAnimatingOut) {
      return;
    }
    final direction = _resolveDirection(
      _dragOffset,
      velocity: details.velocity.pixelsPerSecond,
    );
    if (direction != null) {
      unawaited(HapticFeedback.mediumImpact());
      _animateOut(direction);
    } else {
      _animateBackToCenter();
    }
  }

  void _handlePanCancel() {
    if (_isAnimatingOut) {
      return;
    }
    _animateBackToCenter();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.items.isEmpty) {
      return const SizedBox.shrink();
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final height = constraints.maxHeight;
        _cardSize = Size(width, height);

        final visibleCount = math.min(widget.items.length, 3);
        final visualDirection = _visualDirection(_dragOffset);
        final progress = _visualProgress(_dragOffset, visualDirection);

        final children = <Widget>[];
        for (var i = visibleCount - 1; i >= 0; i--) {
          final item = widget.items[i];
          if (i == 0) {
            final rotation =
                (_dragOffset.dx / math.max(1, width)) * _maxRotationRadians;
            children.add(
              Positioned.fill(
                bottom: 18,
                child: GestureDetector(
                  key: ValueKey<String>('active-card-${item.id}'),
                  onTap: () => widget.onTapCard(item),
                  onPanStart: _handlePanStart,
                  onPanUpdate: _handlePanUpdate,
                  onPanEnd: _handlePanEnd,
                  onPanCancel: _handlePanCancel,
                  child: Transform.translate(
                    offset: _dragOffset,
                    child: Transform.rotate(
                      angle: rotation,
                      child: _SwipeCard(
                        item: item,
                        thumbnailCache: widget.thumbnailCache,
                        overlayDirection: visualDirection,
                        overlayProgress: progress,
                        isTopCard: true,
                      ),
                    ),
                  ),
                ),
              ),
            );
          } else {
            // Smoothly lift backing cards forward as the top card is dragged.
            final baseDepth = i.toDouble();
            final effectiveDepth = (baseDepth - progress).clamp(0.0, 2.0);
            final scale = 1.0 - (effectiveDepth * 0.048);
            final translateY = effectiveDepth * 12.0;
            final dimAlpha = (effectiveDepth * 0.24).clamp(0.0, 0.52);

            children.add(
              Positioned.fill(
                bottom: 18,
                child: IgnorePointer(
                  child: Transform.translate(
                    offset: Offset(0, translateY),
                    child: Transform.scale(
                      scale: scale,
                      alignment: Alignment.bottomCenter,
                      child: _SwipeCard(
                        key: ValueKey<String>('peek-card-${item.id}'),
                        item: item,
                        thumbnailCache: widget.thumbnailCache,
                        dimAlpha: dimAlpha,
                        isTopCard: false,
                      ),
                    ),
                  ),
                ),
              ),
            );
          }
        }

        return Stack(
          clipBehavior: Clip.none,
          children: children,
        );
      },
    );
  }
}

class _SwipeCard extends StatelessWidget {
  const _SwipeCard({
    required this.item,
    required this.thumbnailCache,
    required this.isTopCard,
    this.overlayDirection,
    this.overlayProgress = 0,
    this.dimAlpha = 0,
    super.key,
  });

  final MediaItem item;
  final ThumbnailCache thumbnailCache;
  final bool isTopCard;
  final SwipeDirection? overlayDirection;
  final double overlayProgress;
  final double dimAlpha;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: AppColors.border),
        boxShadow: isTopCard
            ? const <BoxShadow>[
                BoxShadow(
                  color: Color(0x99000000),
                  blurRadius: 28,
                  offset: Offset(0, 14),
                ),
              ]
            : null,
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(27),
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            _CardThumbnail(
              mediaId: item.id,
              thumbnailCache: thumbnailCache,
            ),
            if (dimAlpha > 0)
              ColoredBox(color: Colors.black.withValues(alpha: dimAlpha)),
            if (isTopCard && overlayDirection != null && overlayProgress > 0.02)
              _SwipeWashOverlay(
                direction: overlayDirection!,
                progress: overlayProgress,
              ),
            if (isTopCard) ...<Widget>[
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                height: 112,
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: <Color>[
                          Colors.transparent,
                          Colors.black.withValues(alpha: 0.78),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              if (item.analysis != null && item.analysis!.shouldDisplayPill)
                Positioned(
                  top: 14,
                  left: 14,
                  right: item.isVideo ? 86 : 14,
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: _CardIntelligencePill(analysis: item.analysis!),
                  ),
                ),
              if (item.isVideo)
                Positioned(
                  top: 14,
                  right: 14,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.62),
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: Colors.white12),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        const Icon(
                          Icons.play_arrow_rounded,
                          size: 15,
                          color: AppColors.textPrimary,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          item.formattedDuration,
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: AppColors.textPrimary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              Positioned(
                left: 14,
                right: 14,
                bottom: 14,
                child: Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.58),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.14),
                      ),
                    ),
                    child: Text(
                      '${item.formattedDate}  •  ${item.resolutionLabel}  •  '
                      '${ByteFormatter.format(item.sizeBytes)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w500,
                        letterSpacing: 0.1,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _SwipeWashOverlay extends StatelessWidget {
  const _SwipeWashOverlay({
    required this.direction,
    required this.progress,
  });

  final SwipeDirection direction;
  final double progress;

  @override
  Widget build(BuildContext context) {
    final (color, label, alignment, angle) = switch (direction) {
      SwipeDirection.left => (
        AppColors.trash,
        'TRASH',
        const Alignment(0.75, -0.72),
        0.16,
      ),
      SwipeDirection.right => (
        AppColors.keep,
        'KEEP',
        const Alignment(-0.75, -0.72),
        -0.16,
      ),
      SwipeDirection.up => (
        AppColors.skip,
        'SKIP',
        const Alignment(0, 0.55),
        0.0,
      ),
    };

    return IgnorePointer(
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          ColoredBox(color: color.withValues(alpha: progress * 0.24)),
          Align(
            alignment: alignment,
            child: Opacity(
              opacity: progress.clamp(0.0, 1.0),
              child: Transform.rotate(
                angle: angle,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.52),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: color, width: 2.5),
                  ),
                  child: Text(
                    label,
                    style: TextStyle(
                      color: color,
                      fontSize: 24,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 2.0,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CardThumbnail extends StatefulWidget {
  const _CardThumbnail({
    required this.mediaId,
    required this.thumbnailCache,
  });

  final String mediaId;
  final ThumbnailCache thumbnailCache;

  @override
  State<_CardThumbnail> createState() => _CardThumbnailState();
}

class _CardThumbnailState extends State<_CardThumbnail> {
  Uint8List? _bytes;
  bool _failed = false;
  String? _activeId;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant _CardThumbnail oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.mediaId != widget.mediaId ||
        oldWidget.thumbnailCache != widget.thumbnailCache) {
      _load();
    }
  }

  void _load() {
    final id = widget.mediaId;
    _activeId = id;
    final cached = widget.thumbnailCache.getCached(id);
    if (cached != null) {
      _bytes = cached;
      _failed = false;
      return;
    }

    _bytes = null;
    _failed = false;
    unawaited(
      widget.thumbnailCache.load(id).then((loaded) {
        if (!mounted || _activeId != id) {
          return;
        }
        setState(() {
          _bytes = loaded;
          _failed = loaded == null;
        });
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bytes = _bytes;
    if (bytes != null) {
      return Image.memory(
        bytes,
        fit: BoxFit.cover,
        gaplessPlayback: true,
        filterQuality: FilterQuality.medium,
        errorBuilder: (_, _, _) => const _PlaceholderSurface(failed: true),
      );
    }
    return _PlaceholderSurface(failed: _failed);
  }
}

class _CardIntelligencePill extends StatelessWidget {
  const _CardIntelligencePill({required this.analysis});

  final AnalysisResult analysis;

  @override
  Widget build(BuildContext context) {
    final tierColor = Color(analysis.scoreTier.argb);
    final badge = analysis.primaryBadge;
    final label = analysis.badgeLabel;
    final isDocument = badge == CullBadge.possibleDocument;

    return Container(
      key: const ValueKey<String>('card-intelligence-pill'),
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.68),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: tierColor.withValues(alpha: 0.52),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (isDocument)
            Icon(
              Icons.shield_rounded,
              size: 13.5,
              color: tierColor,
            )
          else
            Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: tierColor,
              ),
            ),
          const SizedBox(width: 6),
          Text(
            '${analysis.cullScore}',
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              fontFeatures: const <FontFeature>[
                FontFeature.tabularFigures(),
              ],
              color: tierColor,
            ),
          ),
          if (label.isNotEmpty) ...<Widget>[
            const Text(
              ' · ',
              style: TextStyle(
                fontSize: 12,
                color: AppColors.textMuted,
              ),
            ),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textPrimary,
                ),
              ),
            ),
          ],
          if (analysis.isHeavyHitter) ...<Widget>[
            const SizedBox(width: 6),
            const Icon(
              Icons.sd_storage_outlined,
              size: 12.5,
              color: AppColors.skip,
            ),
          ],
        ],
      ),
    );
  }
}

class _PlaceholderSurface extends StatelessWidget {
  const _PlaceholderSurface({required this.failed});

  final bool failed;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: AppColors.surfaceElevated,
      child: Center(
        child: Icon(
          failed ? Icons.broken_image_outlined : Icons.photo_outlined,
          size: 40,
          color: AppColors.textMuted.withValues(alpha: failed ? 0.8 : 0.45),
        ),
      ),
    );
  }
}
