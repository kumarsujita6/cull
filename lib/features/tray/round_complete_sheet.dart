import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/byte_formatter.dart';
import '../../core/utils/rank_calculator.dart';
import '../../data/models/session_summary.dart';

class RoundCompleteSheet extends StatelessWidget {
  const RoundCompleteSheet({
    required this.summary,
    super.key,
  });

  final SessionSummary summary;

  static Future<void> show(BuildContext context, SessionSummary summary) {
    return showModalBottomSheet<void>(
      context: context,
      isDismissible: true,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      builder: (_) => RoundCompleteSheet(summary: summary),
    );
  }

  @override
  Widget build(BuildContext context) {
    final countLabel = summary.clearedCount == 1 ? 'photo' : 'photos';
    final rankProgress = RankCalculator.evaluate(
      summary.lifetimeStats.totalFreedBytes,
    );
    final streak = summary.progression.dailyStreak;
    final bestCombo = summary.progression.bestCombo;

    return Container(
      decoration: const BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        border: Border(
          top: BorderSide(color: AppColors.border),
          left: BorderSide(color: AppColors.border),
          right: BorderSide(color: AppColors.border),
        ),
      ),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 14, 24, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppColors.border,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 20),
              Center(
                child: Container(
                  width: 60,
                  height: 60,
                  decoration: BoxDecoration(
                    color: AppColors.keep.withValues(alpha: 0.14),
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: AppColors.keep.withValues(alpha: 0.45),
                    ),
                  ),
                  child: const Icon(
                    Icons.check_rounded,
                    color: AppColors.keep,
                    size: 32,
                  ),
                ),
              ),
              const SizedBox(height: 16),
              const Text(
                'Round Complete',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 23,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Moved ${summary.clearedCount} $countLabel to Android\'s '
                '30-day Recycle Bin.',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 14,
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: 18),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: AppColors.background,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: AppColors.border),
                ),
                child: Column(
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: _SummaryMetric(
                            label: 'This Round',
                            value: ByteFormatter.format(summary.freedBytes),
                            accent: AppColors.keep,
                          ),
                        ),
                        Container(
                          width: 1,
                          height: 36,
                          color: AppColors.border,
                        ),
                        Expanded(
                          child: _SummaryMetric(
                            label: 'Lifetime Reclaimed',
                            value: ByteFormatter.format(
                              summary.lifetimeStats.totalFreedBytes,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 12),
                      child: Divider(color: AppColors.borderSubtle),
                    ),
                    Row(
                      children: <Widget>[
                        const Icon(
                          Icons.workspace_premium_rounded,
                          size: 18,
                          color: AppColors.skip,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            rankProgress.currentRank.name,
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: AppColors.textPrimary,
                            ),
                          ),
                        ),
                        Text(
                          rankProgress.isMaxRank
                              ? 'MAX RANK'
                              : '${ByteFormatter.format(rankProgress.bytesToNext)} to ${rankProgress.nextRank!.name}',
                          style: const TextStyle(
                            fontSize: 11,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(5),
                      child: SizedBox(
                        height: 6,
                        child: LinearProgressIndicator(
                          value: rankProgress.progress,
                          backgroundColor: AppColors.surfaceElevated,
                          valueColor: const AlwaysStoppedAnimation<Color>(
                            AppColors.keep,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: <Widget>[
                        Flexible(
                          child: _BadgeStat(
                            icon: Icons.local_fire_department_rounded,
                            color: AppColors.trash,
                            label: '$streak day${streak == 1 ? '' : 's'} streak',
                          ),
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: _BadgeStat(
                            icon: Icons.bolt_rounded,
                            color: AppColors.skip,
                            label: 'Peak ${bestCombo}x combo',
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              if (summary.remainingInTray > 0) ...<Widget>[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 9,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.skip.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: AppColors.skip.withValues(alpha: 0.35),
                    ),
                  ),
                  child: Text(
                    '${summary.remainingInTray} '
                    '${summary.remainingInTray == 1 ? 'item remains' : 'items remain'} '
                    'safely in your Trash Tray.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 12.5,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 18),
              SizedBox(
                height: 50,
                child: ElevatedButton(
                  onPressed: () => Navigator.of(context).pop(),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.textPrimary,
                    foregroundColor: AppColors.background,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(25),
                    ),
                    textStyle: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  child: const Text('Done'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SummaryMetric extends StatelessWidget {
  const _SummaryMetric({
    required this.label,
    required this.value,
    this.accent,
  });

  final String label;
  final String value;
  final Color? accent;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: <Widget>[
        Text(
          value,
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w700,
            color: accent ?? AppColors.textPrimary,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          label,
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontSize: 11.5,
            color: AppColors.textSecondary,
          ),
        ),
      ],
    );
  }
}

class _BadgeStat extends StatelessWidget {
  const _BadgeStat({
    required this.icon,
    required this.color,
    required this.label,
  });

  final IconData icon;
  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Icon(icon, size: 15, color: color),
        const SizedBox(width: 4),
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
    );
  }
}
