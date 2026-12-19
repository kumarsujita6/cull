import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/byte_formatter.dart';
import '../../../data/models/image_tier.dart';
import '../../../data/models/media_item.dart';
import '../../../intelligence/models/analysis_result.dart';
import '../../../intelligence/models/cull_badge.dart';
import '../deck_controller.dart';
import 'media_thumbnail.dart';

class LightTableView extends StatefulWidget {
  const LightTableView({
    required this.items,
    required this.thumbnailCache,
    required this.stagedCount,
    required this.canUndo,
    required this.onIncinerate,
    required this.onVault,
    required this.onUndo,
    required this.onOpenTray,
    required this.onTapCard,
    required this.onScrubTo,
    this.isBossMode = false,
    this.bossTargetBytes = 0,
    this.bossCurrentHpBytes = 0,
    this.bossHpFraction = 0,
    this.isBossDefeated = false,
    this.onExitBossMode,
    super.key,
  });

  final List<MediaItem> items;
  final ThumbnailCache thumbnailCache;
  final int stagedCount;
  final bool canUndo;
  final ValueChanged<MediaItem> onIncinerate;
  final ValueChanged<MediaItem> onVault;
  final VoidCallback onUndo;
  final VoidCallback onOpenTray;
  final ValueChanged<MediaItem> onTapCard;
  final ValueChanged<String> onScrubTo;

  final bool isBossMode;
  final int bossTargetBytes;
  final int bossCurrentHpBytes;
  final double bossHpFraction;
  final bool isBossDefeated;
  final VoidCallback? onExitBossMode;

  @override
  State<LightTableView> createState() => _LightTableViewState();
}

class _LightTableViewState extends State<LightTableView>
    with SingleTickerProviderStateMixin {
  static const double _commitThresholdPx = 95;
  static const double _commitVelocityPx = 620;

  late final AnimationController _animController;
  Animation<double>? _dyAnimation;
  double _dragDy = 0;
  bool _crossedThreshold = false;
  bool _isAnimatingOut = false;
  int _pendingAction = 0; // -1 = vault (up), +1 = incinerate (down)
  int? _lastScrubIndex;

  @override
  void initState() {
    super.initState();
    _animController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 200),
    )..addListener(_onTick);
    _animController.addStatusListener(_onStatus);
  }

  @override
  void didUpdateWidget(covariant LightTableView oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldId = oldWidget.items.isEmpty ? null : oldWidget.items.first.id;
    final newId = widget.items.isEmpty ? null : widget.items.first.id;
    if (oldId != newId && !_isAnimatingOut) {
      _resetDrag();
    }
  }

  @override
  void dispose() {
    _animController
      ..removeListener(_onTick)
      ..removeStatusListener(_onStatus)
      ..dispose();
    super.dispose();
  }

  void _onTick() {
    final animation = _dyAnimation;
    if (animation == null) {
      return;
    }
    setState(() {
      _dragDy = animation.value;
    });
  }

  void _onStatus(AnimationStatus status) {
    if (status != AnimationStatus.completed) {
      return;
    }
    final action = _pendingAction;
    _pendingAction = 0;
    _isAnimatingOut = false;
    _dyAnimation = null;

    final current = widget.items.isEmpty ? null : widget.items.first;
    setState(() {
      _dragDy = 0;
      _crossedThreshold = false;
    });

    if (current == null) {
      return;
    }
    if (action == 1) {
      widget.onIncinerate(current);
    } else if (action == -1) {
      widget.onVault(current);
    }
  }

  void _resetDrag() {
    if (_dragDy == 0 && !_crossedThreshold) {
      return;
    }
    setState(() {
      _dragDy = 0;
      _crossedThreshold = false;
    });
  }

  void _triggerAction(int direction) {
    if (widget.items.isEmpty || _isAnimatingOut) {
      return;
    }
    unawaited(HapticFeedback.mediumImpact());
    _pendingAction = direction;
    _isAnimatingOut = true;
    final endDy = direction == 1 ? 360.0 : -380.0;
    _animController
      ..duration = const Duration(milliseconds: 190)
      ..reset();
    _dyAnimation = Tween<double>(begin: _dragDy, end: endDy).animate(
      CurvedAnimation(parent: _animController, curve: Curves.easeOutCubic),
    );
    unawaited(_animController.forward());
  }

  void _springBack() {
    _pendingAction = 0;
    _isAnimatingOut = false;
    _animController
      ..duration = const Duration(milliseconds: 220)
      ..reset();
    _dyAnimation = Tween<double>(begin: _dragDy, end: 0).animate(
      CurvedAnimation(parent: _animController, curve: Curves.easeOutBack),
    );
    unawaited(_animController.forward());
  }

  void _onDragStart(DragStartDetails details) {
    if (_isAnimatingOut) {
      return;
    }
    if (_animController.isAnimating) {
      _animController.stop();
      _dyAnimation = null;
    }
  }

  void _onDragUpdate(DragUpdateDetails details) {
    if (_isAnimatingOut) {
      return;
    }
    final nextDy = _dragDy + details.delta.dy;
    final crosses = nextDy.abs() >= _commitThresholdPx;
    if (crosses && !_crossedThreshold) {
      unawaited(HapticFeedback.lightImpact());
    }
    setState(() {
      _dragDy = nextDy;
      _crossedThreshold = crosses;
    });
  }

  void _onDragEnd(DragEndDetails details) {
    if (_isAnimatingOut) {
      return;
    }
    final vy = details.velocity.pixelsPerSecond.dy;
    if (_dragDy >= _commitThresholdPx || vy >= _commitVelocityPx) {
      _triggerAction(1);
    } else if (_dragDy <= -_commitThresholdPx || vy <= -_commitVelocityPx) {
      _triggerAction(-1);
    } else {
      _springBack();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.isBossMode && widget.isBossDefeated) {
      return _BossVictoryView(
        targetBytes: widget.bossTargetBytes,
        stagedCount: widget.stagedCount,
        onOpenTray: widget.onOpenTray,
        onExit: widget.onExitBossMode,
      );
    }

    if (widget.items.isEmpty) {
      return const SizedBox.shrink();
    }

    final current = widget.items.first;
    final downProgress = (_dragDy / _commitThresholdPx).clamp(0.0, 1.0);
    final upProgress = (-_dragDy / _commitThresholdPx).clamp(0.0, 1.0);
    // Shrink smoothly as photo pulls downward into the Incinerator Dock.
    final scale = 1.0 - (downProgress * 0.24);
    final vaultGlow = upProgress;
    final incineratorGlow = downProgress;

    return Column(
      children: <Widget>[
        if (widget.isBossMode)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: _BossHpBar(
              targetBytes: widget.bossTargetBytes,
              currentHpBytes: widget.bossCurrentHpBytes,
              fraction: widget.bossHpFraction,
            ),
          ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Stack(
              children: <Widget>[
                // Top emerald Vault flash hint during upward flick.
                if (vaultGlow > 0.05)
                  Positioned(
                    top: 6,
                    left: 0,
                    right: 0,
                    child: Center(
                      child: Opacity(
                        opacity: vaultGlow,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.keep.withValues(alpha: 0.22),
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(color: AppColors.keep),
                          ),
                          child: const Text(
                            '▲ VAULT (KEEP)',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 1.2,
                              color: AppColors.keep,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                Positioned.fill(
                  child: GestureDetector(
                    key: ValueKey<String>('light-table-photo-${current.id}'),
                    onTap: () => widget.onTapCard(current),
                    onVerticalDragStart: _onDragStart,
                    onVerticalDragUpdate: _onDragUpdate,
                    onVerticalDragEnd: _onDragEnd,
                    onVerticalDragCancel: _springBack,
                    child: Transform.translate(
                      offset: Offset(0, _dragDy * 0.72),
                      child: Transform.scale(
                        scale: scale,
                        child: _DarkroomViewport(
                          item: current,
                          thumbnailCache: widget.thumbnailCache,
                          downProgress: incineratorGlow,
                          upProgress: vaultGlow,
                          isBossMode: widget.isBossMode,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        _IncineratorDockHint(glow: incineratorGlow, isBossMode: widget.isBossMode),
        const SizedBox(height: 8),
        if (!widget.isBossMode && widget.items.length > 1)
          _FilmstripScrubberDock(
            items: widget.items.take(16).toList(growable: false),
            thumbnailCache: widget.thumbnailCache,
            onScrubIndex: (idx) {
              if (idx <= 0 || idx >= widget.items.length) {
                return;
              }
              if (_lastScrubIndex != idx) {
                _lastScrubIndex = idx;
                unawaited(HapticFeedback.selectionClick());
              }
              widget.onScrubTo(widget.items[idx].id);
            },
            onTapItem: (item) {
              unawaited(HapticFeedback.selectionClick());
              widget.onScrubTo(item.id);
            },
          ),
        _LightTableActionBar(
          canUndo: widget.canUndo,
          stagedCount: widget.stagedCount,
          onUndo: widget.onUndo,
          onIncinerate: () => _triggerAction(1),
          onVault: () => _triggerAction(-1),
          onOpenTray: widget.onOpenTray,
        ),
      ],
    );
  }
}

class _DarkroomViewport extends StatelessWidget {
  const _DarkroomViewport({
    required this.item,
    required this.thumbnailCache,
    required this.downProgress,
    required this.upProgress,
    required this.isBossMode,
  });

  final MediaItem item;
  final ThumbnailCache thumbnailCache;
  final double downProgress;
  final double upProgress;
  final bool isBossMode;

  @override
  Widget build(BuildContext context) {
    final borderColor = downProgress > 0.08
        ? AppColors.trash.withValues(alpha: 0.35 + downProgress * 0.65)
        : upProgress > 0.08
        ? AppColors.keep.withValues(alpha: 0.35 + upProgress * 0.65)
        : AppColors.border;

    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: borderColor, width: downProgress > 0.08 || upProgress > 0.08 ? 1.8 : 1),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(21),
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            MediaThumbnail(
              mediaId: item.id,
              thumbnailCache: thumbnailCache,
              tier: ImageTier.preview,
              originalWidth: item.width,
              originalHeight: item.height,
              progressive: true,
              fit: BoxFit.contain,
            ),
            if (downProgress > 0.04)
              ColoredBox(
                color: AppColors.trash.withValues(alpha: downProgress * 0.24),
              ),
            if (upProgress > 0.04)
              ColoredBox(
                color: AppColors.keep.withValues(alpha: upProgress * 0.22),
              ),
            if (item.analysis != null && item.analysis!.shouldDisplayPill)
              Positioned(
                top: 12,
                left: 12,
                right: item.isVideo ? 92 : 12,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: _IntelligenceBadgePill(analysis: item.analysis!),
                ),
              ),
            if (item.isVideo)
              Positioned(
                top: 12,
                right: 12,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.72),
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
                      const SizedBox(width: 3),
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
              left: 12,
              right: 12,
              bottom: 12,
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.68),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: isBossMode
                          ? AppColors.trash.withValues(alpha: 0.5)
                          : Colors.white.withValues(alpha: 0.14),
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
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _IntelligenceBadgePill extends StatelessWidget {
  const _IntelligenceBadgePill({required this.analysis});

  final AnalysisResult analysis;

  @override
  Widget build(BuildContext context) {
    final tierColor = Color(analysis.scoreTier.argb);
    final label = analysis.badgeLabel;
    final isDoc = analysis.primaryBadge == CullBadge.possibleDocument;

    return Container(
      key: const ValueKey<String>('card-intelligence-pill'),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.72),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: tierColor.withValues(alpha: 0.55)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (isDoc)
            Icon(Icons.shield_rounded, size: 13, color: tierColor)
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
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: tierColor,
            ),
          ),
          if (label.isNotEmpty) ...<Widget>[
            const Text(' · ', style: TextStyle(color: AppColors.textMuted)),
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
        ],
      ),
    );
  }
}

class _IncineratorDockHint extends StatelessWidget {
  const _IncineratorDockHint({
    required this.glow,
    required this.isBossMode,
  });

  final double glow;
  final bool isBossMode;

  @override
  Widget build(BuildContext context) {
    final active = glow > 0.05;
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 36),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
      decoration: BoxDecoration(
        color: active
            ? AppColors.trash.withValues(alpha: 0.14 + glow * 0.22)
            : AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: active
              ? AppColors.trash.withValues(alpha: 0.45 + glow * 0.5)
              : AppColors.borderSubtle,
        ),
      ),
      child: Text(
        active
            ? (isBossMode ? '▼ DEAL DAMAGE TO BOSS' : '▼ DROP TO INCINERATE')
            : '▲ Flick up to Vault   •   ▼ Flick down to Incinerate',
        textAlign: TextAlign.center,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: active ? FontWeight.w800 : FontWeight.w500,
          letterSpacing: active ? 0.9 : 0.1,
          color: active ? AppColors.trash : AppColors.textMuted,
        ),
      ),
    );
  }
}

class _FilmstripScrubberDock extends StatelessWidget {
  const _FilmstripScrubberDock({
    required this.items,
    required this.thumbnailCache,
    required this.onScrubIndex,
    required this.onTapItem,
  });

  final List<MediaItem> items;
  final ThumbnailCache thumbnailCache;
  final ValueChanged<int> onScrubIndex;
  final ValueChanged<MediaItem> onTapItem;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const ValueKey<String>('filmstrip-scrubber'),
      height: 54,
      margin: const EdgeInsets.fromLTRB(14, 0, 14, 6),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          return GestureDetector(
            onHorizontalDragUpdate: (details) {
              final ratio =
                  (details.localPosition.dx / math.max(1, constraints.maxWidth))
                      .clamp(0.0, 0.999);
              final index = (ratio * items.length).floor();
              onScrubIndex(index);
            },
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: items.length,
              separatorBuilder: (_, _) => const SizedBox(width: 5),
              itemBuilder: (context, index) {
                final item = items[index];
                final isCurrent = index == 0;
                return GestureDetector(
                  onTap: () => onTapItem(item),
                  child: Container(
                    width: 40,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: isCurrent
                            ? AppColors.textPrimary
                            : AppColors.border,
                        width: isCurrent ? 2 : 1,
                      ),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Opacity(
                      opacity: isCurrent ? 1.0 : 0.65,
                      child: MediaThumbnail(
                        mediaId: item.id,
                        thumbnailCache: thumbnailCache,
                        tier: ImageTier.micro,
                        fit: BoxFit.cover,
                      ),
                    ),
                  ),
                );
              },
            ),
          );
        },
      ),
    );
  }
}

class _LightTableActionBar extends StatelessWidget {
  const _LightTableActionBar({
    required this.canUndo,
    required this.stagedCount,
    required this.onUndo,
    required this.onIncinerate,
    required this.onVault,
    required this.onOpenTray,
  });

  final bool canUndo;
  final int stagedCount;
  final VoidCallback onUndo;
  final VoidCallback onIncinerate;
  final VoidCallback onVault;
  final VoidCallback onOpenTray;

  @override
  Widget build(BuildContext context) {
    final hasStaged = stagedCount > 0;
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 4, 14, 14),
      child: Row(
        children: <Widget>[
          _DockActionButton(
            key: const ValueKey<String>('action-undo'),
            tooltip: 'Undo',
            icon: Icons.undo_rounded,
            color: AppColors.textPrimary,
            enabled: canUndo,
            onPressed: onUndo,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: _DockPrimaryButton(
              key: const ValueKey<String>('action-trash'),
              label: 'Incinerate',
              icon: Icons.local_fire_department_rounded,
              color: AppColors.trash,
              onPressed: onIncinerate,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: _DockPrimaryButton(
              key: const ValueKey<String>('action-keep'),
              label: 'Vault',
              icon: Icons.verified_outlined,
              color: AppColors.keep,
              onPressed: onVault,
            ),
          ),
          const SizedBox(width: 8),
          _DockActionButton(
            key: const ValueKey<String>('dock-tray-button'),
            tooltip: 'Trash Tray',
            icon: Icons.delete_outline_rounded,
            color: hasStaged ? AppColors.trash : AppColors.textSecondary,
            enabled: true,
            badgeText: hasStaged ? '$stagedCount' : null,
            onPressed: onOpenTray,
          ),
        ],
      ),
    );
  }
}

class _DockActionButton extends StatelessWidget {
  const _DockActionButton({
    required this.tooltip,
    required this.icon,
    required this.color,
    required this.enabled,
    required this.onPressed,
    this.badgeText,
    super.key,
  });

  final String tooltip;
  final IconData icon;
  final Color color;
  final bool enabled;
  final VoidCallback onPressed;
  final String? badgeText;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      enabled: enabled,
      label: tooltip,
      child: Stack(
        clipBehavior: Clip.none,
        children: <Widget>[
          Material(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(18),
            child: InkWell(
              onTap: enabled ? onPressed : null,
              borderRadius: BorderRadius.circular(18),
              child: Container(
                width: 50,
                height: 50,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(
                    color: enabled ? AppColors.border : AppColors.borderSubtle,
                  ),
                ),
                child: Icon(
                  icon,
                  size: 22,
                  color: enabled ? color : AppColors.textMuted,
                ),
              ),
            ),
          ),
          if (badgeText != null)
            Positioned(
              top: -4,
              right: -4,
              child: Container(
                constraints: const BoxConstraints(minWidth: 18),
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                decoration: BoxDecoration(
                  color: AppColors.trash,
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Text(
                  badgeText!,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _DockPrimaryButton extends StatelessWidget {
  const _DockPrimaryButton({
    required this.label,
    required this.icon,
    required this.color,
    required this.onPressed,
    super.key,
  });

  final String label;
  final IconData icon;
  final Color color;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: color.withValues(alpha: 0.14),
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(18),
        child: Container(
          height: 50,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: color.withValues(alpha: 0.45)),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              Icon(icon, size: 17, color: color),
              const SizedBox(width: 5),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: color,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BossHpBar extends StatelessWidget {
  const _BossHpBar({
    required this.targetBytes,
    required this.currentHpBytes,
    required this.fraction,
  });

  final int targetBytes;
  final int currentHpBytes;
  final double fraction;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.trash.withValues(alpha: 0.45)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              const Icon(
                Icons.shield_outlined,
                size: 15,
                color: AppColors.trash,
              ),
              const SizedBox(width: 6),
              const Text(
                'STORAGE BOSS',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.0,
                  color: AppColors.trash,
                ),
              ),
              const Spacer(),
              Text(
                '${ByteFormatter.format(currentHpBytes)} / ${ByteFormatter.format(targetBytes)}',
                style: const TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textPrimary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: SizedBox(
              height: 8,
              child: LinearProgressIndicator(
                value: fraction.clamp(0.0, 1.0),
                backgroundColor: AppColors.surfaceElevated,
                valueColor: const AlwaysStoppedAnimation<Color>(AppColors.trash),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _BossVictoryView extends StatelessWidget {
  const _BossVictoryView({
    required this.targetBytes,
    required this.stagedCount,
    required this.onOpenTray,
    this.onExit,
  });

  final int targetBytes;
  final int stagedCount;
  final VoidCallback onOpenTray;
  final VoidCallback? onExit;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(20),
      child: Container(
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(26),
          border: Border.all(color: AppColors.keep.withValues(alpha: 0.45)),
        ),
        padding: const EdgeInsets.all(28),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const Icon(
                Icons.workspace_premium_rounded,
                size: 56,
                color: AppColors.skip,
              ),
              const SizedBox(height: 16),
              const Text(
                'Boss Defeated!',
                style: TextStyle(
                  fontSize: 26,
                  fontWeight: FontWeight.w800,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'You staged ${ByteFormatter.format(targetBytes)} of heavy files. '
                'Commit your Trash Tray to claim victory.',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 14,
                  height: 1.4,
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: 22),
              if (stagedCount > 0)
                SizedBox(
                  width: double.infinity,
                  height: 50,
                  child: ElevatedButton(
                    onPressed: onOpenTray,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.trash,
                      foregroundColor: AppColors.textPrimary,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(25),
                      ),
                    ),
                    child: Text('Review Trash Tray ($stagedCount)'),
                  ),
                ),
              if (onExit != null) ...<Widget>[
                const SizedBox(height: 10),
                TextButton(
                  onPressed: onExit,
                  child: const Text(
                    'Back to Light Table',
                    style: TextStyle(color: AppColors.textSecondary),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
