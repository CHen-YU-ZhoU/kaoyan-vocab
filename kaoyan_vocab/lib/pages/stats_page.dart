import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/vocab_models.dart';
import '../services/tts_service.dart';
import '../services/vocab_store.dart';
import '../theme/expressive_theme.dart';
import '../widgets/expressive_components.dart';
import '../widgets/ui_inspector.dart';

enum _TrendMode {
  count('刷词'),
  duration('时长');

  const _TrendMode(this.label);
  final String label;
}

enum _ChartPeriod {
  day('D'),
  week('W'),
  month('M');

  const _ChartPeriod(this.label);
  final String label;
}

class StatsPage extends StatefulWidget {
  const StatsPage({
    super.key,
    required this.store,
    required this.tts,
  });

  final VocabStore store;
  final TtsService tts;

  @override
  State<StatsPage> createState() => _StatsPageState();
}

class _StatsPageState extends State<StatsPage> {
  _TrendMode _trendMode = _TrendMode.count;
  _TrendMode _cumulativeMode = _TrendMode.count;
  _ChartPeriod _period = _ChartPeriod.day;
  String? _selectedHeatmapDate;

  DateTime? _parseDateKey(String key) {
    final parts = key.split('-');
    if (parts.length != 3) return null;
    final y = int.tryParse(parts[0]);
    final m = int.tryParse(parts[1]);
    final d = int.tryParse(parts[2]);
    if (y == null || m == null || d == null) return null;
    return DateTime(y, m, d);
  }

  List<_PeriodBucket> _buildPeriodBuckets(VocabStore store) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);

    DateTime? earliest;
    store.dailyStats.forEach((key, stat) {
      if (stat.totalReviewed <= 0 && stat.totalStudySeconds <= 0) return;
      final dt = _parseDateKey(key);
      if (dt != null && !dt.isAfter(today)) {
        if (earliest == null || dt.isBefore(earliest!)) {
          earliest = dt;
        }
      }
    });

    final buckets = <_PeriodBucket>[];

    switch (_period) {
      case _ChartPeriod.day:
        final defaultStart = DateTime(today.year, today.month, today.day - 29);
        final start = (earliest != null && earliest!.isBefore(defaultStart))
            ? earliest!
            : defaultStart;
        final totalDays = today.difference(start).inDays + 1;
        var cumReviewed = 0;
        var cumSeconds = 0;
        for (var i = 0; i < totalDays; i++) {
          final dt = DateTime(start.year, start.month, start.day + i);
          final key = VocabStore.formatDateKey(dt);
          final stat = store.dailyStats[key];
          final rev = stat?.totalReviewed ?? 0;
          final fgt = stat?.totalForgot ?? 0;
          final secs = stat?.totalStudySeconds ?? 0;
          cumReviewed += rev;
          cumSeconds += secs;
          final isCurrent = dt == today;
          final lbl = isCurrent
              ? '今'
              : (dt.day == 1 || i == 0 ? '${dt.month}/${dt.day}' : '${dt.day}');
          buckets.add(
            _PeriodBucket(
              label: lbl,
              reviewed: rev,
              forgot: fgt,
              studySeconds: secs,
              cumulativeReviewed: cumReviewed,
              cumulativeSeconds: cumSeconds,
              isCurrent: isCurrent,
            ),
          );
        }

      case _ChartPeriod.week:
        final thisWeekMon = DateTime(
          today.year,
          today.month,
          today.day - (today.weekday - 1),
        );
        final defaultStartMon = DateTime(
          thisWeekMon.year,
          thisWeekMon.month,
          thisWeekMon.day - 11 * 7,
        );
        DateTime startMon = defaultStartMon;
        if (earliest != null) {
          final earliestMon = DateTime(
            earliest!.year,
            earliest!.month,
            earliest!.day - (earliest!.weekday - 1),
          );
          if (earliestMon.isBefore(startMon)) {
            startMon = earliestMon;
          }
        }
        final totalWeeks = (thisWeekMon.difference(startMon).inDays ~/ 7) + 1;
        var cumReviewed = 0;
        var cumSeconds = 0;
        for (var w = 0; w < totalWeeks; w++) {
          final mon = DateTime(
            startMon.year,
            startMon.month,
            startMon.day + w * 7,
          );
          var rev = 0;
          var fgt = 0;
          var secs = 0;
          for (var d = 0; d < 7; d++) {
            final dt = DateTime(mon.year, mon.month, mon.day + d);
            if (dt.isAfter(today)) break;
            final stat = store.dailyStats[VocabStore.formatDateKey(dt)];
            if (stat != null) {
              rev += stat.totalReviewed;
              fgt += stat.totalForgot;
              secs += stat.totalStudySeconds;
            }
          }
          cumReviewed += rev;
          cumSeconds += secs;
          final isCurrent = mon == thisWeekMon;
          buckets.add(
            _PeriodBucket(
              label: isCurrent ? '本周' : '${mon.month}/${mon.day}',
              reviewed: rev,
              forgot: fgt,
              studySeconds: secs,
              cumulativeReviewed: cumReviewed,
              cumulativeSeconds: cumSeconds,
              isCurrent: isCurrent,
            ),
          );
        }

      case _ChartPeriod.month:
        final thisMonthStart = DateTime(today.year, today.month, 1);
        final defaultStartMonth = DateTime(today.year, today.month - 11, 1);
        DateTime startMonth = defaultStartMonth;
        if (earliest != null) {
          final earliestMonth = DateTime(earliest!.year, earliest!.month, 1);
          if (earliestMonth.isBefore(startMonth)) {
            startMonth = earliestMonth;
          }
        }
        final totalMonths =
            (thisMonthStart.year - startMonth.year) * 12 +
            (thisMonthStart.month - startMonth.month) +
            1;
        // Group dailyStats by yyyy-MM once
        final revByMonth = <String, int>{};
        final fgtByMonth = <String, int>{};
        final secByMonth = <String, int>{};
        store.dailyStats.forEach((key, stat) {
          final dt = _parseDateKey(key);
          if (dt == null || dt.isAfter(today)) return;
          final mk = '${dt.year}-${dt.month}';
          revByMonth[mk] = (revByMonth[mk] ?? 0) + stat.totalReviewed;
          fgtByMonth[mk] = (fgtByMonth[mk] ?? 0) + stat.totalForgot;
          secByMonth[mk] = (secByMonth[mk] ?? 0) + stat.totalStudySeconds;
        });

        var cumReviewed = 0;
        var cumSeconds = 0;
        for (var m = 0; m < totalMonths; m++) {
          final cur = DateTime(startMonth.year, startMonth.month + m, 1);
          final mk = '${cur.year}-${cur.month}';
          final rev = revByMonth[mk] ?? 0;
          final fgt = fgtByMonth[mk] ?? 0;
          final secs = secByMonth[mk] ?? 0;
          cumReviewed += rev;
          cumSeconds += secs;
          final isCurrent = cur == thisMonthStart;
          final lbl = isCurrent
              ? '本月'
              : (cur.month == 1
                    ? '${cur.year % 100}/${cur.month}月'
                    : '${cur.month}月');
          buckets.add(
            _PeriodBucket(
              label: lbl,
              reviewed: rev,
              forgot: fgt,
              studySeconds: secs,
              cumulativeReviewed: cumReviewed,
              cumulativeSeconds: cumSeconds,
              isCurrent: isCurrent,
            ),
          );
        }
    }

    return buckets;
  }

  String _formatDuration(int totalSeconds) {
    if (totalSeconds <= 0) return '0m';
    if (totalSeconds < 60) return '${totalSeconds}s';
    final minutes = totalSeconds ~/ 60;
    if (minutes < 60) return '${minutes}m';
    final hours = minutes ~/ 60;
    final remMin = minutes % 60;
    return remMin == 0 ? '${hours}h' : '${hours}h ${remMin}m';
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.store,
      builder: (context, _) {
        final store = widget.store;
        final ds = store.dataset;
        if (!store.initialized || ds == null) {
          return const Center(child: CircularProgressIndicator());
        }

        final stubborn = store.topStubbornEntries(15);
        final buckets = _buildPeriodBuckets(store);
        final screenW = MediaQuery.sizeOf(context).width;
        final isWide = screenW >= 900;
        final twoColCharts = screenW >= 1040;

        return Stack(
          children: [
            ListView(
              padding: EdgeInsets.fromLTRB(
                isWide ? 28 : 16,
                isWide ? 80 : 72,
                isWide ? 28 : 16,
                36,
              ),
              children: [
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 1440),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _buildKpiGrid(context, store),
                        const SizedBox(height: 14),
                        if (twoColCharts) ...[
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                flex: 5,
                                child: _buildTrendCard(context, buckets),
                              ),
                              const SizedBox(width: 14),
                              Expanded(
                                flex: 5,
                                child: _buildCumulativeCard(
                                  context,
                                  store,
                                  buckets,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 14),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                flex: 6,
                                child: _buildHeatmapCard(context, store),
                              ),
                              const SizedBox(width: 14),
                              Expanded(
                                flex: 4,
                                child: _buildMasteryDonutCard(context, store),
                              ),
                            ],
                          ),
                          const SizedBox(height: 14),
                          _buildUnitBarsCard(context, store, ds),
                        ] else ...[
                          _buildTrendCard(context, buckets),
                          const SizedBox(height: 12),
                          _buildCumulativeCard(context, store, buckets),
                          const SizedBox(height: 12),
                          _buildHeatmapCard(context, store),
                          const SizedBox(height: 12),
                          _buildMasteryDonutCard(context, store),
                          const SizedBox(height: 12),
                          _buildUnitBarsCard(context, store, ds),
                        ],
                        const SizedBox(height: 14),
                        _buildStubbornListCard(
                          context,
                          store,
                          stubborn,
                          twoCols: screenW >= 960,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            const Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: StickyBlurredPageHeader(title: '统计'),
            ),
          ],
        );
      },
    );
  }

  Widget _buildKpiGrid(BuildContext context, VocabStore store) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    final tiles = [
      (
        '今日时长',
        _formatDuration(store.todayStudySeconds),
        Icons.timer_outlined,
        scheme.primaryContainer,
        scheme.onPrimaryContainer,
      ),
      (
        '累计时长',
        _formatDuration(store.totalStudySeconds),
        Icons.schedule_rounded,
        scheme.secondaryContainer,
        scheme.onSecondaryContainer,
      ),
      (
        '日均时长',
        _formatDuration(store.averageDailyStudySeconds),
        Icons.av_timer_rounded,
        scheme.tertiaryContainer,
        scheme.onTertiaryContainer,
      ),
      (
        '今日刷词',
        '${store.todayReviewedCount}',
        Icons.bolt_rounded,
        scheme.surfaceContainerLow,
        scheme.onSurface,
      ),
      (
        '连续天数',
        '${store.streakDays}',
        Icons.local_fire_department_rounded,
        scheme.surfaceContainerLow,
        scheme.onSurface,
      ),
      (
        '待攻克',
        '${store.activeErrorCount}',
        Icons.error_outline_rounded,
        scheme.errorContainer,
        scheme.onErrorContainer,
      ),
    ];

    return UiInspectTag(
      page: '统计页',
      label: '顶部 6 格核心指标区',
      symbol: '_buildKpiGrid',
      file: 'lib/pages/stats_page.dart',
      line: 349,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final cols = constraints.maxWidth >= 1000
              ? 6
              : (constraints.maxWidth >= 560 ? 3 : 2);
          final tileW = (constraints.maxWidth - (cols - 1) * 10) / cols;
          return Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (final t in tiles)
                SizedBox(
                  width: tileW,
                  child: UiInspectTag(
                    page: '统计页',
                    label: '核心指标卡 (${t.$1})',
                    symbol: '_buildKpiGrid (kpiTile)',
                    file: 'lib/pages/stats_page.dart',
                    line: 411,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 13,
                      ),
                      decoration: BoxDecoration(
                        color: t.$4,
                        borderRadius: BorderRadius.circular(ExpressiveRadii.md),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(t.$3, size: 15, color: t.$5),
                              const SizedBox(width: 5),
                              Text(
                                t.$1,
                                style: textTheme.labelMedium?.copyWith(
                                  color: t.$5.withValues(alpha: 0.85),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(
                            t.$2,
                            style: textTheme.headlineSmall?.copyWith(
                              color: t.$5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildHeatmapCard(BuildContext context, VocabStore store) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    // Build 12 full weeks ending at the end of current week (Mon=1..Sun=7)
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final daysUntilSun = 7 - today.weekday;
    final gridEnd = today.add(Duration(days: daysUntilSun));
    const totalWeeks = 12;
    final gridStart = gridEnd.subtract(const Duration(days: totalWeeks * 7 - 1));

    var maxScore = 1;
    final cells = <_HeatmapCell>[];
    for (var i = 0; i < totalWeeks * 7; i++) {
      final dt = gridStart.add(Duration(days: i));
      final key = VocabStore.formatDateKey(dt);
      final stat = store.dailyStats[key];
      final reviewed = stat?.totalReviewed ?? 0;
      final secs = stat?.totalStudySeconds ?? 0;
      final score = reviewed + (secs ~/ 30);
      if (score > maxScore) maxScore = score;
      cells.add(
        _HeatmapCell(
          dateKey: key,
          date: dt,
          reviewed: reviewed,
          forgot: stat?.totalForgot ?? 0,
          studySeconds: secs,
          score: score,
          isFuture: dt.isAfter(today),
          isToday: dt == today,
        ),
      );
    }

    final selectedKey = _selectedHeatmapDate ?? VocabStore.formatDateKey(today);
    final selectedCell = cells.firstWhere(
      (c) => c.dateKey == selectedKey,
      orElse: () => cells.last,
    );

    Color levelColor(int score, bool isFuture) {
      if (isFuture) return scheme.surfaceContainerHighest.withValues(alpha: 0.35);
      if (score <= 0) return scheme.surfaceContainerHighest;
      final ratio = score / maxScore;
      if (ratio < 0.25) return scheme.primary.withValues(alpha: 0.26);
      if (ratio < 0.50) return scheme.primary.withValues(alpha: 0.50);
      if (ratio < 0.75) return scheme.primary.withValues(alpha: 0.74);
      return scheme.primary;
    }

    return UiInspectTag(
      page: '统计页',
      label: '学习热图卡片 (近 12 周)',
      symbol: '_buildHeatmapCard',
      file: 'lib/pages/stats_page.dart',
      line: 453,
      child: ExpressiveCard(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text('学习热图', style: textTheme.titleMedium),
              const Spacer(),
              TonalPillBadge(
                label:
                    '${selectedCell.date.month}/${selectedCell.date.day} · '
                    '${selectedCell.reviewed}词 · '
                    '${_formatDuration(selectedCell.studySeconds)}',
                compact: true,
                backgroundColor: scheme.secondaryContainer,
                foregroundColor: scheme.onSecondaryContainer,
              ),
            ],
          ),
          const SizedBox(height: 14),
          LayoutBuilder(
            builder: (context, constraints) {
              const weekdayColW = 20.0;
              const gap = 4.0;
              final availW = constraints.maxWidth - weekdayColW - 6;
              final cellSize = ((availW - gap * (totalWeeks - 1)) / totalWeeks)
                  .clamp(12.0, 26.0);

              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: weekdayColW,
                    child: Column(
                      children: [
                        for (var r = 0; r < 7; r++)
                          SizedBox(
                            height: cellSize + (r < 6 ? gap : 0),
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: Text(
                                r == 0
                                    ? '一'
                                    : (r == 2 ? '三' : (r == 4 ? '五' : '')),
                                style: textTheme.labelSmall?.copyWith(
                                  fontSize: 10,
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        for (var w = 0; w < totalWeeks; w++)
                          Column(
                            children: [
                              for (var d = 0; d < 7; d++) ...[
                                if (d > 0) const SizedBox(height: gap),
                                Builder(
                                  builder: (context) {
                                    final cell = cells[w * 7 + d];
                                    final isSelected =
                                        cell.dateKey == selectedCell.dateKey;
                                    return GestureDetector(
                                      onTap: cell.isFuture
                                          ? null
                                          : () {
                                              HapticFeedback.selectionClick();
                                              setState(
                                                () => _selectedHeatmapDate =
                                                    cell.dateKey,
                                              );
                                            },
                                      child: AnimatedContainer(
                                        duration: const Duration(
                                          milliseconds: 160,
                                        ),
                                        width: cellSize,
                                        height: cellSize,
                                        decoration: BoxDecoration(
                                          color: levelColor(
                                            cell.score,
                                            cell.isFuture,
                                          ),
                                          borderRadius: BorderRadius.circular(
                                            cellSize * 0.28,
                                          ),
                                          border: isSelected
                                              ? Border.all(
                                                  color: scheme.onSurface,
                                                  width: 1.6,
                                                )
                                              : (cell.isToday
                                                  ? Border.all(
                                                      color: scheme.primary,
                                                      width: 1.2,
                                                    )
                                                  : null),
                                        ),
                                      ),
                                    );
                                  },
                                ),
                              ],
                            ],
                          ),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Text(
                '近 12 周',
                style: textTheme.labelSmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const Spacer(),
              Text(
                '少',
                style: textTheme.labelSmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(width: 6),
              for (final a in [0.0, 0.26, 0.50, 0.74, 1.0]) ...[
                Container(
                  width: 11,
                  height: 11,
                  margin: const EdgeInsets.symmetric(horizontal: 2),
                  decoration: BoxDecoration(
                    color: a == 0.0
                        ? scheme.surfaceContainerHighest
                        : scheme.primary.withValues(alpha: a),
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
              ],
              const SizedBox(width: 6),
              Text(
                '多',
                style: textTheme.labelSmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ],
      ),
      ),
    );
  }

  Widget _buildTrendCard(BuildContext context, List<_PeriodBucket> buckets) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final slotW = _period == _ChartPeriod.day ? 42.0 : 56.0;

    return UiInspectTag(
      page: '统计页',
      label: '学习趋势卡片',
      symbol: '_buildTrendCard',
      file: 'lib/pages/stats_page.dart',
      line: 669,
      child: ExpressiveCard(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                Text('学习趋势', style: textTheme.titleMedium),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    width: 114,
                    child: ExpressiveConnectedGroup<_ChartPeriod>(
                      compact: true,
                      items: const [
                        ExpressiveSegmentItem(
                          value: _ChartPeriod.day,
                          label: 'D',
                        ),
                        ExpressiveSegmentItem(
                          value: _ChartPeriod.week,
                          label: 'W',
                        ),
                        ExpressiveSegmentItem(
                          value: _ChartPeriod.month,
                          label: 'M',
                        ),
                      ],
                      selectedValue: _period,
                      onChanged: (p) => setState(() => _period = p),
                    ),
                  ),
                  const SizedBox(width: 6),
                  SizedBox(
                    width: 102,
                    child: ExpressiveConnectedGroup<_TrendMode>(
                      compact: true,
                      items: const [
                        ExpressiveSegmentItem(
                          value: _TrendMode.count,
                          label: '刷词',
                        ),
                        ExpressiveSegmentItem(
                          value: _TrendMode.duration,
                          label: '时长',
                        ),
                      ],
                      selectedValue: _trendMode,
                      onChanged: (m) => setState(() => _trendMode = m),
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 14),
          LayoutBuilder(
            builder: (context, constraints) {
              final canvasW = math.max(
                constraints.maxWidth,
                buckets.length * slotW,
              );
              return SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                reverse: true,
                physics: const BouncingScrollPhysics(),
                child: UiInspectTag(
                  page: '统计页',
                  label: _trendMode == _TrendMode.count
                      ? '刷词堆叠柱状图'
                      : '学习时长折线面积图',
                  symbol: _trendMode == _TrendMode.count
                      ? '_PeriodBarPainter'
                      : '_PeriodAreaPainter',
                  file: 'lib/pages/stats_page.dart',
                  line: _trendMode == _TrendMode.count ? 1284 : 1396,
                  child: SizedBox(
                    height: 172,
                    width: canvasW,
                    child: _trendMode == _TrendMode.count
                        ? CustomPaint(
                            painter: _PeriodBarPainter(
                              buckets: buckets,
                              knownColor: scheme.primary,
                              forgotColor: scheme.error,
                              emptyColor: scheme.surfaceContainerHighest,
                              labelColor: scheme.onSurfaceVariant,
                              currentLabelColor: scheme.primary,
                            ),
                          )
                        : CustomPaint(
                            painter: _PeriodAreaPainter(
                              buckets: buckets,
                              cumulative: false,
                              durationMode: true,
                              lineColor: scheme.tertiary,
                              fillTop: scheme.tertiary.withValues(alpha: 0.28),
                              fillBottom: scheme.tertiary.withValues(alpha: 0.0),
                              gridColor: scheme.outlineVariant.withValues(
                                alpha: 0.35,
                              ),
                              labelColor: scheme.onSurfaceVariant,
                              currentLabelColor: scheme.tertiary,
                            ),
                          ),
                  ),
                ),
              );
            },
          ),
        ],
      ),
      ),
    );
  }

  Widget _buildCumulativeCard(
    BuildContext context,
    VocabStore store,
    List<_PeriodBucket> buckets,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final slotW = _period == _ChartPeriod.day ? 42.0 : 56.0;
    final totalBadge = _cumulativeMode == _TrendMode.count
        ? '累计 ${store.totalReviewedOps} 词'
        : '累计 ${_formatDuration(store.totalStudySeconds)}';

    return UiInspectTag(
      page: '统计页',
      label: '累计曲线卡片',
      symbol: '_buildCumulativeCard',
      file: 'lib/pages/stats_page.dart',
      line: 783,
      child: ExpressiveCard(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('累计曲线', style: textTheme.titleMedium),
                  const SizedBox(width: 8),
                  TonalPillBadge(
                    label: totalBadge,
                    compact: true,
                    backgroundColor: _cumulativeMode == _TrendMode.count
                        ? scheme.primaryContainer
                        : scheme.tertiaryContainer,
                    foregroundColor: _cumulativeMode == _TrendMode.count
                        ? scheme.onPrimaryContainer
                        : scheme.onTertiaryContainer,
                  ),
                ],
              ),
              SizedBox(
                width: 102,
                child: ExpressiveConnectedGroup<_TrendMode>(
                  compact: true,
                  items: const [
                    ExpressiveSegmentItem(
                      value: _TrendMode.count,
                      label: '刷词',
                    ),
                    ExpressiveSegmentItem(
                      value: _TrendMode.duration,
                      label: '时长',
                    ),
                  ],
                  selectedValue: _cumulativeMode,
                  onChanged: (m) => setState(() => _cumulativeMode = m),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          LayoutBuilder(
            builder: (context, constraints) {
              final canvasW = math.max(
                constraints.maxWidth,
                buckets.length * slotW,
              );
              final accent = _cumulativeMode == _TrendMode.count
                  ? scheme.primary
                  : scheme.tertiary;
              return SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                reverse: true,
                physics: const BouncingScrollPhysics(),
                child: UiInspectTag(
                  page: '统计页',
                  label: '累计面积折线图',
                  symbol: '_PeriodAreaPainter',
                  file: 'lib/pages/stats_page.dart',
                  line: 1396,
                  child: SizedBox(
                    height: 172,
                    width: canvasW,
                    child: CustomPaint(
                      painter: _PeriodAreaPainter(
                        buckets: buckets,
                        cumulative: true,
                        durationMode: _cumulativeMode == _TrendMode.duration,
                        lineColor: accent,
                        fillTop: accent.withValues(alpha: 0.28),
                        fillBottom: accent.withValues(alpha: 0.0),
                        gridColor: scheme.outlineVariant.withValues(alpha: 0.35),
                        labelColor: scheme.onSurfaceVariant,
                        currentLabelColor: accent,
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ],
      ),
      ),
    );
  }

  Widget _buildMasteryDonutCard(BuildContext context, VocabStore store) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final total = store.totalUniqueWords;
    final activeErr = store.activeErrorCount;
    final masteredErr = store.masteredCount;
    final cleanFirst =
        math.max(0, store.reviewedUniqueCount - activeErr - masteredErr);
    final unseen = math.max(0, total - store.reviewedUniqueCount);
    final knownRatio =
        total == 0 ? 0.0 : ((cleanFirst + masteredErr) / total).clamp(0.0, 1.0);

    final slices = [
      _DonutSlice('无错掌握', cleanFirst, scheme.primary),
      _DonutSlice('已攻克', masteredErr, scheme.tertiary),
      _DonutSlice('待攻克', activeErr, scheme.error),
      _DonutSlice('未学习', unseen, scheme.surfaceContainerHighest),
    ];

    return UiInspectTag(
      page: '统计页',
      label: '词汇构成环形图卡',
      symbol: '_buildMasteryDonutCard',
      file: 'lib/pages/stats_page.dart',
      line: 882,
      child: ExpressiveCard(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('词汇构成', style: textTheme.titleMedium),
            const SizedBox(height: 14),
            Row(
              children: [
                UiInspectTag(
                  page: '统计页',
                  label: '掌握率环形图',
                  symbol: '_MasteryDonutPainter',
                  file: 'lib/pages/stats_page.dart',
                  line: 1555,
                  child: SizedBox(
                    width: 122,
                    height: 122,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        CustomPaint(
                          size: const Size(122, 122),
                          painter: _MasteryDonutPainter(
                            slices: slices,
                            total: total,
                          ),
                        ),
                        Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              '${(knownRatio * 100).round()}%',
                              style: textTheme.titleLarge?.copyWith(
                                color: scheme.onSurface,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              '掌握率',
                              style: textTheme.labelSmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              const SizedBox(width: 20),
              Expanded(
                child: Column(
                  children: [
                    for (var i = 0; i < slices.length; i++) ...[
                      if (i > 0) const SizedBox(height: 8),
                      Row(
                        children: [
                          Container(
                            width: 10,
                            height: 10,
                            decoration: BoxDecoration(
                              color: slices[i].color,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              slices[i].label,
                              style: textTheme.bodyMedium?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                          Text(
                            '${slices[i].count}',
                            style: textTheme.labelLarge?.copyWith(
                              color: scheme.onSurface,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
      ),
    );
  }

  Widget _buildUnitBarsCard(
    BuildContext context,
    VocabStore store,
    VocabDataset ds,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return UiInspectTag(
      page: '统计页',
      label: '单元进度条卡片',
      symbol: '_buildUnitBarsCard',
      file: 'lib/pages/stats_page.dart',
      line: 988,
      child: ExpressiveCard(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('单元进度', style: textTheme.titleMedium),
          const SizedBox(height: 14),
          for (var i = 0; i < ds.units.length; i++) ...[
            if (i > 0) const SizedBox(height: 10),
            Builder(
              builder: (context) {
                final unit = ds.units[i];
                final summary = store.unitProgress(unit.unit);
                final pct = (summary.masteryRatio * 100).round();
                return Row(
                  children: [
                    SizedBox(
                      width: 52,
                      child: Text(
                        'U${unit.unit}',
                        style: textTheme.labelLarge,
                      ),
                    ),
                    Expanded(
                      child: M3WavyLinearProgressIndicator(
                        value: summary.masteryRatio,
                        height: 8,
                        strokeWidth: 2.6,
                        animate: false,
                      ),
                    ),
                    const SizedBox(width: 12),
                    SizedBox(
                      width: 38,
                      child: Text(
                        '$pct%',
                        textAlign: TextAlign.end,
                        style: textTheme.labelMedium?.copyWith(
                          color: scheme.primary,
                        ),
                      ),
                    ),
                    if (summary.activeErrorUnique > 0) ...[
                      const SizedBox(width: 8),
                      TonalPillBadge(
                        label: '×${summary.activeErrorUnique}',
                        compact: true,
                        backgroundColor: scheme.errorContainer,
                        foregroundColor: scheme.onErrorContainer,
                      ),
                    ],
                  ],
                );
              },
            ),
          ],
        ],
      ),
      ),
    );
  }

  Widget _buildStubbornListCard(
    BuildContext context,
    VocabStore store,
    List<VocabEntry> stubborn, {
    bool twoCols = false,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return UiInspectTag(
      page: '统计页',
      label: '高频错词 Top 15 卡片',
      symbol: '_buildStubbornListCard',
      file: 'lib/pages/stats_page.dart',
      line: 1057,
      child: ExpressiveCard(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('高频错词 Top 15', style: textTheme.titleMedium),
          const SizedBox(height: 12),
          if (stubborn.isEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 22),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerLowest,
                borderRadius: BorderRadius.circular(ExpressiveRadii.md),
              ),
              child: Text(
                '暂无错词记录',
                textAlign: TextAlign.center,
                style: textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            )
          else if (twoCols)
            Column(
              children: [
                for (var i = 0; i < stubborn.length; i += 2) ...[
                  if (i > 0) const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: _buildStubbornRow(
                          context,
                          store,
                          i + 1,
                          stubborn[i],
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: (i + 1 < stubborn.length)
                            ? _buildStubbornRow(
                                context,
                                store,
                                i + 2,
                                stubborn[i + 1],
                              )
                            : const SizedBox.shrink(),
                      ),
                    ],
                  ),
                ],
              ],
            )
          else
            Column(
              children: [
                for (var i = 0; i < stubborn.length; i++) ...[
                  if (i > 0) const SizedBox(height: 8),
                  _buildStubbornRow(context, store, i + 1, stubborn[i]),
                ],
              ],
            ),
        ],
      ),
      ),
    );
  }

  Widget _buildStubbornRow(
    BuildContext context,
    VocabStore store,
    int rank,
    VocabEntry entry,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final progress = store.progressFor(entry.wordKey);

    return UiInspectTag(
      page: '统计页',
      label: '高频错词排行行',
      symbol: '_buildStubbornRow',
      file: 'lib/pages/stats_page.dart',
      line: 1134,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerLowest,
          borderRadius: BorderRadius.circular(ExpressiveRadii.md),
        ),
        child: Row(
        children: [
          Container(
            width: 26,
            height: 26,
            decoration: BoxDecoration(
              color: rank <= 3
                  ? scheme.errorContainer
                  : scheme.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Center(
              child: Text(
                '$rank',
                style: textTheme.labelMedium?.copyWith(
                  color: rank <= 3
                      ? scheme.onErrorContainer
                      : scheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        entry.word,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.titleSmall,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      entry.shortLocation,
                      style: textTheme.labelSmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 1),
                Text(
                  entry.meaning,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          TonalPillBadge(
            label: '×${progress.forgetCount}',
            compact: true,
            backgroundColor: progress.mastered
                ? scheme.tertiaryContainer
                : scheme.errorContainer,
            foregroundColor: progress.mastered
                ? scheme.onTertiaryContainer
                : scheme.onErrorContainer,
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            onPressed: () {
              unawaited(
                widget.tts.speak(
                  entry.word,
                  accent: store.settings.accent,
                  rate: store.settings.speechRate,
                ),
              );
            },
            icon: Icon(
              Icons.volume_up_rounded,
              size: 18,
              color: scheme.primary,
            ),
          ),
        ],
      ),
      ),
    );
  }
}

class _HeatmapCell {
  const _HeatmapCell({
    required this.dateKey,
    required this.date,
    required this.reviewed,
    required this.forgot,
    required this.studySeconds,
    required this.score,
    required this.isFuture,
    required this.isToday,
  });

  final String dateKey;
  final DateTime date;
  final int reviewed;
  final int forgot;
  final int studySeconds;
  final int score;
  final bool isFuture;
  final bool isToday;
}

class _PeriodBucket {
  const _PeriodBucket({
    required this.label,
    required this.reviewed,
    required this.forgot,
    required this.studySeconds,
    required this.cumulativeReviewed,
    required this.cumulativeSeconds,
    required this.isCurrent,
  });

  final String label;
  final int reviewed;
  final int forgot;
  final int studySeconds;
  final int cumulativeReviewed;
  final int cumulativeSeconds;
  final bool isCurrent;
}

class _PeriodBarPainter extends CustomPainter {
  const _PeriodBarPainter({
    required this.buckets,
    required this.knownColor,
    required this.forgotColor,
    required this.emptyColor,
    required this.labelColor,
    required this.currentLabelColor,
  });

  final List<_PeriodBucket> buckets;
  final Color knownColor;
  final Color forgotColor;
  final Color emptyColor;
  final Color labelColor;
  final Color currentLabelColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (buckets.isEmpty || size.width <= 0 || size.height <= 0) return;

    const topLabelHeight = 22.0;
    const bottomLabelHeight = 24.0;
    final chartHeight = math.max(
      24.0,
      size.height - topLabelHeight - bottomLabelHeight,
    );
    final baselineY = topLabelHeight + chartHeight;

    final maxVal = buckets.fold<int>(1, (m, d) => math.max(m, d.reviewed));
    final slotW = size.width / buckets.length;
    final barW = math.min(20.0, slotW * 0.46).clamp(8.0, 20.0);

    final knownPaint = Paint()..color = knownColor;
    final forgotPaint = Paint()..color = forgotColor;
    final emptyPaint = Paint()..color = emptyColor;

    for (var i = 0; i < buckets.length; i++) {
      final d = buckets[i];
      final cx = slotW * (i + 0.5);
      final left = cx - barW / 2;

      if (d.reviewed <= 0) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(left, baselineY - 5, barW, 5),
            Radius.circular(barW / 2),
          ),
          emptyPaint,
        );
      } else {
        final totalH = math.max(10.0, (d.reviewed / maxVal) * chartHeight);
        final forgotClamped = d.forgot.clamp(0, d.reviewed);
        final forgotH = (forgotClamped / d.reviewed) * totalH;

        final fullRect = RRect.fromRectAndRadius(
          Rect.fromLTWH(left, baselineY - totalH, barW, totalH),
          Radius.circular(barW / 2),
        );
        canvas.drawRRect(fullRect, knownPaint);

        if (forgotH >= 2.0) {
          canvas.save();
          canvas.clipRRect(fullRect);
          canvas.drawRect(
            Rect.fromLTWH(left, baselineY - forgotH, barW, forgotH),
            forgotPaint,
          );
          canvas.restore();
        }

        final numPainter = TextPainter(
          text: TextSpan(
            text: '${d.reviewed}',
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w600,
              color: d.isCurrent ? currentLabelColor : labelColor,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        numPainter.paint(
          canvas,
          Offset(cx - numPainter.width / 2, baselineY - totalH - 15),
        );
      }

      final lblPainter = TextPainter(
        text: TextSpan(
          text: d.label,
          style: TextStyle(
            fontSize: 10.5,
            fontWeight: d.isCurrent ? FontWeight.w700 : FontWeight.w500,
            color: d.isCurrent ? currentLabelColor : labelColor,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      lblPainter.paint(
        canvas,
        Offset(cx - lblPainter.width / 2, baselineY + 6),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _PeriodBarPainter oldDelegate) => true;
}

class _PeriodAreaPainter extends CustomPainter {
  const _PeriodAreaPainter({
    required this.buckets,
    required this.cumulative,
    required this.durationMode,
    required this.lineColor,
    required this.fillTop,
    required this.fillBottom,
    required this.gridColor,
    required this.labelColor,
    required this.currentLabelColor,
  });

  final List<_PeriodBucket> buckets;
  final bool cumulative;
  final bool durationMode;
  final Color lineColor;
  final Color fillTop;
  final Color fillBottom;
  final Color gridColor;
  final Color labelColor;
  final Color currentLabelColor;

  String _formatVal(int rawVal) {
    if (!durationMode) return '$rawVal';
    if (rawVal <= 0) return '0';
    if (rawVal < 60) return '${rawVal}s';
    final mins = (rawVal / 60).round();
    if (mins < 60) return '${mins}m';
    final h = mins ~/ 60;
    final rem = mins % 60;
    return rem == 0 ? '${h}h' : '${h}h${rem}m';
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (buckets.isEmpty || size.width <= 0 || size.height <= 0) return;

    const topPad = 22.0;
    const bottomPad = 24.0;
    final chartH = math.max(24.0, size.height - topPad - bottomPad);
    final baselineY = topPad + chartH;

    final gridPaint = Paint()
      ..color = gridColor
      ..strokeWidth = 1;
    canvas.drawLine(
      Offset(0, baselineY),
      Offset(size.width, baselineY),
      gridPaint,
    );
    canvas.drawLine(
      Offset(0, topPad + chartH * 0.5),
      Offset(size.width, topPad + chartH * 0.5),
      gridPaint,
    );

    final rawVals = buckets.map((b) {
      if (cumulative) {
        return durationMode ? b.cumulativeSeconds : b.cumulativeReviewed;
      }
      return durationMode ? b.studySeconds : b.reviewed;
    }).toList();

    final maxVal = rawVals.fold<int>(1, (m, v) => math.max(m, v));
    final slotW = size.width / buckets.length;

    final pts = <Offset>[];
    for (var i = 0; i < buckets.length; i++) {
      final cx = slotW * (i + 0.5);
      final y = baselineY - (rawVals[i] / maxVal) * chartH;
      pts.add(Offset(cx, y));
    }

    final linePath = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (var i = 0; i < pts.length - 1; i++) {
      final p0 = pts[i];
      final p1 = pts[i + 1];
      final midX = (p0.dx + p1.dx) / 2;
      linePath.cubicTo(midX, p0.dy, midX, p1.dy, p1.dx, p1.dy);
    }

    final fillPath = Path.from(linePath)
      ..lineTo(pts.last.dx, baselineY)
      ..lineTo(pts.first.dx, baselineY)
      ..close();

    canvas.drawPath(
      fillPath,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [fillTop, fillBottom],
        ).createShader(Rect.fromLTWH(0, topPad, size.width, chartH)),
    );

    canvas.drawPath(
      linePath,
      Paint()
        ..color = lineColor
        ..strokeWidth = 2.6
        ..strokeCap = StrokeCap.round
        ..style = PaintingStyle.stroke,
    );

    final dotPaint = Paint()..color = lineColor;
    for (var i = 0; i < buckets.length; i++) {
      final d = buckets[i];
      final v = rawVals[i];
      final periodDelta = durationMode ? d.studySeconds : d.reviewed;
      final showPoint = cumulative
          ? (v > 0 && (periodDelta > 0 || d.isCurrent))
          : (v > 0);
      if (showPoint) {
        canvas.drawCircle(pts[i], 3.5, dotPaint);
        final tp = TextPainter(
          text: TextSpan(
            text: _formatVal(v),
            style: TextStyle(
              fontSize: 9.5,
              fontWeight: FontWeight.w600,
              color: d.isCurrent ? currentLabelColor : labelColor,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(canvas, Offset(pts[i].dx - tp.width / 2, pts[i].dy - 15));
      }

      final lbl = TextPainter(
        text: TextSpan(
          text: d.label,
          style: TextStyle(
            fontSize: 10.5,
            fontWeight: d.isCurrent ? FontWeight.w700 : FontWeight.w500,
            color: d.isCurrent ? currentLabelColor : labelColor,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      lbl.paint(canvas, Offset(pts[i].dx - lbl.width / 2, baselineY + 6));
    }
  }

  @override
  bool shouldRepaint(covariant _PeriodAreaPainter oldDelegate) => true;
}

class _DonutSlice {
  const _DonutSlice(this.label, this.count, this.color);

  final String label;
  final int count;
  final Color color;
}

class _MasteryDonutPainter extends CustomPainter {
  const _MasteryDonutPainter({required this.slices, required this.total});

  final List<_DonutSlice> slices;
  final int total;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    const strokeW = 14.0;
    final radius = (size.shortestSide - strokeW) / 2;
    final rect = Rect.fromCircle(center: center, radius: radius);

    if (total <= 0) {
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..color = slices.last.color
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeW,
      );
      return;
    }

    final activeSlices = slices.where((s) => s.count > 0).toList();
    final gapRad = activeSlices.length > 1 ? 0.08 : 0.0;
    var start = -math.pi / 2;

    for (final s in activeSlices) {
      final rawSweep = (s.count / total) * math.pi * 2;
      final sweep = math.max(0.03, rawSweep - gapRad);
      canvas.drawArc(
        rect,
        start + gapRad / 2,
        sweep,
        false,
        Paint()
          ..color = s.color
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeW
          ..strokeCap = StrokeCap.round,
      );
      start += rawSweep;
    }
  }

  @override
  bool shouldRepaint(covariant _MasteryDonutPainter oldDelegate) => true;
}
