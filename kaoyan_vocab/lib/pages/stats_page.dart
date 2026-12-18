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
  _ChartPeriod _trendPeriod = _ChartPeriod.day;
  _ChartPeriod _cumulativePeriod = _ChartPeriod.day;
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

  List<_PeriodBucket> _buildPeriodBuckets(
    VocabStore store,
    _ChartPeriod period,
  ) {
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

    switch (period) {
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
        final trendBuckets = _buildPeriodBuckets(store, _trendPeriod);
        final cumulativeBuckets = _buildPeriodBuckets(store, _cumulativePeriod);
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
                                child: _buildTrendCard(context, trendBuckets),
                              ),
                              const SizedBox(width: 14),
                              Expanded(
                                flex: 5,
                                child: _buildCumulativeCard(
                                  context,
                                  cumulativeBuckets,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 14),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                flex: 65,
                                child: _buildHeatmapCard(context, store),
                              ),
                              const SizedBox(width: 14),
                              Expanded(
                                flex: 35,
                                child: _buildMasteryDonutCard(context, store),
                              ),
                            ],
                          ),
                          const SizedBox(height: 14),
                          _buildUnitBarsCard(context, store, ds),
                        ] else ...[
                          _buildTrendCard(context, trendBuckets),
                          const SizedBox(height: 12),
                          _buildCumulativeCard(context, cumulativeBuckets),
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

    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final daysUntilSun = 7 - today.weekday;
    final gridEnd = today.add(Duration(days: daysUntilSun));

    final selectedKey = _selectedHeatmapDate ?? VocabStore.formatDateKey(today);
    final selectedDate = _parseDateKey(selectedKey) ?? today;
    final selectedStat = store.dailyStats[selectedKey];
    final selectedReviewed = selectedStat?.totalReviewed ?? 0;
    final selectedSeconds = selectedStat?.totalStudySeconds ?? 0;

    return UiInspectTag(
      page: '统计页',
      label: '学习热图卡片',
      symbol: '_buildHeatmapCard',
      file: 'lib/pages/stats_page.dart',
      line: 453,
      child: ExpressiveCard(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Text('学习热图', style: textTheme.titleMedium),
                const Spacer(),
                TonalPillBadge(
                  label:
                      '${selectedDate.month}/${selectedDate.day} · '
                      '$selectedReviewed词 · '
                      '${_formatDuration(selectedSeconds)}',
                  compact: true,
                  backgroundColor: scheme.secondaryContainer,
                  foregroundColor: scheme.onSecondaryContainer,
                ),
              ],
            ),
            const SizedBox(height: 12),
            LayoutBuilder(
              builder: (context, constraints) {
                const weekdayColW = 18.0;
                const labelGap = 6.0;
                const gap = 3.5;
                const monthHeaderH = 18.0;

                final availW = math.max(
                  120.0,
                  constraints.maxWidth - weekdayColW - labelGap,
                );
                // GitHub-style dense uniform square grid: dynamically pick week count
                // that fills available width cleanly with identical horizontal & vertical gaps.
                final maxFitWeeks = math.max(
                  8,
                  ((availW + gap) / (8.0 + gap)).floor(),
                );
                final totalWeeks = ((availW + gap) / 16.5)
                    .floor()
                    .clamp(math.min(12, maxFitWeeks), math.min(53, maxFitWeeks))
                    .toInt();
                final cellSize =
                    ((availW - gap * (totalWeeks - 1)) / totalWeeks)
                        .clamp(7.0, 18.0);
                final pitch = cellSize + gap;
                final gridW = totalWeeks * cellSize + (totalWeeks - 1) * gap;
                final cellRadius = (cellSize * 0.24).clamp(2.2, 4.0);

                final gridStart = gridEnd.subtract(
                  Duration(days: totalWeeks * 7 - 1),
                );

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

                Color levelColor(int score, bool isFuture) {
                  if (isFuture) {
                    return scheme.surfaceContainerHighest.withValues(alpha: 0.30);
                  }
                  if (score <= 0) return scheme.surfaceContainerHighest;
                  final ratio = score / maxScore;
                  if (ratio < 0.25) return scheme.primary.withValues(alpha: 0.28);
                  if (ratio < 0.50) return scheme.primary.withValues(alpha: 0.52);
                  if (ratio < 0.75) return scheme.primary.withValues(alpha: 0.76);
                  return scheme.primary;
                }

                // Compute month labels aligned to week columns (GitHub-style, non-overlapping).
                final monthLabels = <({int weekIndex, String label})>[];
                var lastLabeledWeek = -10;
                int? prevMonth;
                for (var w = 0; w < totalWeeks; w++) {
                  final weekMon = cells[w * 7].date;
                  final month = weekMon.month;
                  if (prevMonth == null || month != prevMonth) {
                    final minSpacing = cellSize < 12 ? 4 : 3;
                    final fitsRightEdge = (w * pitch + 24.0) <= gridW;
                    if (w - lastLabeledWeek >= minSpacing && fitsRightEdge) {
                      monthLabels.add((weekIndex: w, label: '$month月'));
                      lastLabeledWeek = w;
                    }
                    prevMonth = month;
                  }
                }

                final rangeLabel = totalWeeks >= 52
                    ? '近 1 年（$totalWeeks 周）'
                    : '近 $totalWeeks 周';

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          width: weekdayColW,
                          child: Column(
                            children: [
                              const SizedBox(height: monthHeaderH),
                              for (var r = 0; r < 7; r++)
                                SizedBox(
                                  height: cellSize + (r < 6 ? gap : 0),
                                  child: Align(
                                    alignment: Alignment.centerLeft,
                                    child: Text(
                                      r == 0
                                          ? '一'
                                          : (r == 2
                                                ? '三'
                                                : (r == 4 ? '五' : '')),
                                      style: textTheme.labelSmall?.copyWith(
                                        fontSize: 10,
                                        height: 1.0,
                                        color: scheme.onSurfaceVariant,
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(width: labelGap),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              SizedBox(
                                width: gridW,
                                height: monthHeaderH,
                                child: Stack(
                                  clipBehavior: Clip.none,
                                  children: [
                                    for (final m in monthLabels)
                                      Positioned(
                                        left: m.weekIndex * pitch,
                                        top: 0,
                                        child: Text(
                                          m.label,
                                          style: textTheme.labelSmall?.copyWith(
                                            fontSize: 10,
                                            height: 1.2,
                                            color: scheme.onSurfaceVariant,
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  for (var w = 0; w < totalWeeks; w++) ...[
                                    if (w > 0) const SizedBox(width: gap),
                                    Column(
                                      children: [
                                        for (var d = 0; d < 7; d++) ...[
                                          if (d > 0) const SizedBox(height: gap),
                                          Builder(
                                            builder: (context) {
                                              final cell = cells[w * 7 + d];
                                              final isSelected =
                                                  cell.dateKey == selectedKey;
                                              final tip = cell.isFuture
                                                  ? cell.dateKey
                                                  : '${cell.dateKey} · ${cell.reviewed}词 · ${_formatDuration(cell.studySeconds)}';
                                              return Tooltip(
                                                message: tip,
                                                waitDuration: const Duration(
                                                  milliseconds: 350,
                                                ),
                                                child: GestureDetector(
                                                  onTap: cell.isFuture
                                                      ? null
                                                      : () {
                                                          HapticFeedback
                                                              .selectionClick();
                                                          setState(
                                                            () =>
                                                                _selectedHeatmapDate =
                                                                    cell.dateKey,
                                                          );
                                                        },
                                                  child: AnimatedContainer(
                                                    duration: const Duration(
                                                      milliseconds: 140,
                                                    ),
                                                    width: cellSize,
                                                    height: cellSize,
                                                    decoration: BoxDecoration(
                                                      color: levelColor(
                                                        cell.score,
                                                        cell.isFuture,
                                                      ),
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                            cellRadius,
                                                          ),
                                                      border: isSelected
                                                          ? Border.all(
                                                              color: scheme
                                                                  .onSurface,
                                                              width: 1.4,
                                                            )
                                                          : (cell.isToday
                                                                ? Border.all(
                                                                    color: scheme
                                                                        .primary,
                                                                    width: 1.1,
                                                                  )
                                                                : null),
                                                    ),
                                                  ),
                                                ),
                                              );
                                            },
                                          ),
                                        ],
                                      ],
                                    ),
                                  ],
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Text(
                          rangeLabel,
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
                        for (final a in [0.0, 0.28, 0.52, 0.76, 1.0]) ...[
                          Container(
                            width: 11,
                            height: 11,
                            margin: const EdgeInsets.symmetric(horizontal: 1.75),
                            decoration: BoxDecoration(
                              color: a == 0.0
                                  ? scheme.surfaceContainerHighest
                                  : scheme.primary.withValues(alpha: a),
                              borderRadius: BorderRadius.circular(2.8),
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
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTrendCard(BuildContext context, List<_PeriodBucket> buckets) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final slotW = _trendPeriod == _ChartPeriod.day ? 42.0 : 56.0;

    return UiInspectTag(
      page: '统计页',
      label: '学习趋势卡片',
      symbol: '_buildTrendCard',
      file: 'lib/pages/stats_page.dart',
      line: 669,
      child: ExpressiveCard(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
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
                      width: 120,
                      child: ExpressiveConnectedGroup<_ChartPeriod>(
                        compact: true,
                        height: 28,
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
                        selectedValue: _trendPeriod,
                        onChanged: (p) => setState(() => _trendPeriod = p),
                      ),
                    ),
                    const SizedBox(width: 6),
                    SizedBox(
                      width: 112,
                      child: ExpressiveConnectedGroup<_TrendMode>(
                        compact: true,
                        height: 28,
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
    List<_PeriodBucket> buckets,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final slotW = _cumulativePeriod == _ChartPeriod.day ? 42.0 : 56.0;

    return UiInspectTag(
      page: '统计页',
      label: '累计曲线卡片',
      symbol: '_buildCumulativeCard',
      file: 'lib/pages/stats_page.dart',
      line: 783,
      child: ExpressiveCard(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                Text('累计曲线', style: textTheme.titleMedium),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      width: 120,
                      child: ExpressiveConnectedGroup<_ChartPeriod>(
                        compact: true,
                        height: 28,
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
                        selectedValue: _cumulativePeriod,
                        onChanged: (p) =>
                            setState(() => _cumulativePeriod = p),
                      ),
                    ),
                    const SizedBox(width: 6),
                    SizedBox(
                      width: 112,
                      child: ExpressiveConnectedGroup<_TrendMode>(
                        compact: true,
                        height: 28,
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

    final linePath = _buildMonotoneSplinePath(pts);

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
        ..strokeJoin = StrokeJoin.round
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

  /// Fritsch-Carlson monotone cubic Hermite spline (C1-smooth, zero overshoot).
  Path _buildMonotoneSplinePath(List<Offset> pts) {
    final path = Path()..moveTo(pts.first.dx, pts.first.dy);
    final n = pts.length;
    if (n == 1) return path;
    if (n == 2) {
      path.lineTo(pts[1].dx, pts[1].dy);
      return path;
    }

    final dx = List<double>.filled(n - 1, 0);
    final m = List<double>.filled(n - 1, 0);
    for (var i = 0; i < n - 1; i++) {
      dx[i] = pts[i + 1].dx - pts[i].dx;
      m[i] = dx[i].abs() < 1e-6 ? 0.0 : (pts[i + 1].dy - pts[i].dy) / dx[i];
    }

    final tangents = List<double>.filled(n, 0);
    tangents[0] = m[0];
    tangents[n - 1] = m[n - 2];
    for (var i = 1; i < n - 1; i++) {
      if (m[i - 1] * m[i] <= 0) {
        tangents[i] = 0.0;
      } else {
        tangents[i] = (2.0 * m[i - 1] * m[i]) / (m[i - 1] + m[i]);
      }
    }

    // Fritsch-Carlson monotonicity limiter prevents any overshoot or undershoot.
    for (var i = 0; i < n - 1; i++) {
      if (m[i].abs() < 1e-6) {
        tangents[i] = 0.0;
        tangents[i + 1] = 0.0;
      } else {
        final a = tangents[i] / m[i];
        final b = tangents[i + 1] / m[i];
        final sq = a * a + b * b;
        if (sq > 9.0) {
          final tau = 3.0 / math.sqrt(sq);
          tangents[i] = tau * a * m[i];
          tangents[i + 1] = tau * b * m[i];
        }
      }
    }

    for (var i = 0; i < n - 1; i++) {
      final p0 = pts[i];
      final p1 = pts[i + 1];
      final step = dx[i] / 3.0;
      final minY = math.min(p0.dy, p1.dy);
      final maxY = math.max(p0.dy, p1.dy);
      final c1y = (p0.dy + step * tangents[i]).clamp(minY, maxY);
      final c2y = (p1.dy - step * tangents[i + 1]).clamp(minY, maxY);
      path.cubicTo(p0.dx + step, c1y, p1.dx - step, c2y, p1.dx, p1.dy);
    }
    return path;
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
