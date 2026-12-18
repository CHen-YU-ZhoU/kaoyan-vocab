import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/vocab_models.dart';
import '../services/tts_service.dart';
import '../services/vocab_store.dart';
import '../theme/expressive_theme.dart';
import '../widgets/expressive_components.dart';
import '../widgets/ui_inspector.dart';
import 'flashcard_page.dart';

class CoursesPage extends StatefulWidget {
  const CoursesPage({
    super.key,
    required this.store,
    required this.tts,
  });

  final VocabStore store;
  final TtsService tts;

  @override
  State<CoursesPage> createState() => _CoursesPageState();
}

class _CoursesPageState extends State<CoursesPage> {
  final Set<int> _expandedUnits = {1};
  bool _multiSelectMode = false;
  bool _fabExpanded = false;
  final Set<int> _selectedLessons = {};

  void _openFlashcards({
    required String title,
    required List<VocabEntry> entries,
    StudyOrder? order,
    bool? requeueEnabled,
    bool? reverseMode,
    int initialIndex = 0,
    int initialKnown = 0,
    int initialForgot = 0,
    bool resumeExistingQueue = false,
    String? sequentialScopeKey,
  }) {
    if (entries.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('当前范围内暂无词条')),
      );
      return;
    }
    final settings = widget.store.settings;
    final effectiveOrder = order ??
        (settings.defaultShuffle ? StudyOrder.shuffle : StudyOrder.original);
    final effectiveStart = (effectiveOrder == StudyOrder.original &&
            !resumeExistingQueue &&
            initialIndex == 0 &&
            sequentialScopeKey != null)
        ? widget.store.nextSequentialIndex(sequentialScopeKey, entries)
        : initialIndex;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => FlashcardPage(
          store: widget.store,
          tts: widget.tts,
          title: title,
          entries: entries,
          order: effectiveOrder,
          requeueEnabled: requeueEnabled ?? settings.requeueForgotten,
          reverseMode: reverseMode ?? settings.reverseMode,
          initialIndex: effectiveStart,
          initialKnown: initialKnown,
          initialForgot: initialForgot,
          resumeExistingQueue: resumeExistingQueue,
          sequentialScopeKey: sequentialScopeKey,
        ),
      ),
    );
  }

  void _toggleUnitSelection(UnitMeta unit) {
    HapticFeedback.selectionClick();
    final unitLessonIds = unit.lessons.map((l) => l.lesson).toSet();
    final allSelected = unitLessonIds.every(_selectedLessons.contains);
    setState(() {
      if (allSelected) {
        _selectedLessons.removeAll(unitLessonIds);
      } else {
        _selectedLessons.addAll(unitLessonIds);
      }
    });
  }

  void _toggleLessonSelection(int lessonId) {
    HapticFeedback.selectionClick();
    setState(() {
      if (!_selectedLessons.add(lessonId)) {
        _selectedLessons.remove(lessonId);
      }
    });
  }

  Future<void> _showCombinedLaunchSheet() async {
    final entries = widget.store.entriesForLessons(_selectedLessons);
    if (entries.isEmpty) return;

    var selectedOrder = widget.store.settings.defaultShuffle
        ? StudyOrder.shuffle
        : StudyOrder.original;
    var requeue = widget.store.settings.requeueForgotten;
    var reverse = widget.store.settings.reverseMode;

    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            final textTheme = Theme.of(ctx).textTheme;
            final scheme = Theme.of(ctx).colorScheme;
            return UiInspectTag(
              page: '课程页',
              label: '联合抽卡底部抽屉',
              symbol: '_showCombinedLaunchSheet',
              file: 'lib/pages/courses_page.dart',
              line: 102,
              child: SafeArea(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Text('组合抽卡', style: textTheme.titleLarge),
                          const Spacer(),
                          TonalPillBadge(
                            label: '${_selectedLessons.length} 课 · ${entries.length} 词',
                            compact: true,
                            backgroundColor: scheme.primaryContainer,
                            foregroundColor: scheme.onPrimaryContainer,
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      ExpressiveConnectedGroup<StudyOrder>(
                        compact: true,
                        items: const [
                          ExpressiveSegmentItem(
                            value: StudyOrder.original,
                            label: '顺序',
                          ),
                          ExpressiveSegmentItem(
                            value: StudyOrder.shuffle,
                            label: '乱序',
                          ),
                          ExpressiveSegmentItem(
                            value: StudyOrder.mostForgotten,
                            label: '错词优先',
                          ),
                        ],
                        selectedValue: selectedOrder,
                        onChanged: (v) => setModalState(() => selectedOrder = v),
                      ),
                      const SizedBox(height: 12),
                      ExpressiveSwitchRow(
                        title: '错词回炉',
                        value: requeue,
                        onChanged: (v) => setModalState(() => requeue = v),
                      ),
                      ExpressiveSwitchRow(
                        title: '反向自测（中→英）',
                        value: reverse,
                        onChanged: (v) => setModalState(() => reverse = v),
                      ),
                      const SizedBox(height: 16),
                      FilledButton.icon(
                        onPressed: () => Navigator.of(ctx).pop(true),
                        icon: const Icon(Icons.play_arrow_rounded),
                        label: Text('开始 (${entries.length})'),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );

    if (confirmed == true && mounted) {
      final sortedLessons = _selectedLessons.toList()..sort();
      final title = sortedLessons.length <= 3
          ? 'L${sortedLessons.join(" · L")}'
          : '组合 ${sortedLessons.length} 课';
      setState(() {
        _multiSelectMode = false;
        _selectedLessons.clear();
      });
      _openFlashcards(
        title: title,
        entries: entries,
        order: selectedOrder,
        requeueEnabled: requeue,
        reverseMode: reverse,
      );
    }
  }

  Future<void> _triggerQuickSync() async {
    if (!widget.store.syncConfig.isConfigured) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请先在“同步”页配置云同步')),
      );
      return;
    }
    final res = await widget.store.syncNow();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(res.message)),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.store,
      builder: (context, _) {
        final store = widget.store;
        final dataset = store.dataset;
        final scheme = Theme.of(context).colorScheme;
        final selectedEntriesCount =
            _multiSelectMode ? store.entriesForLessons(_selectedLessons).length : 0;

        if (!store.initialized) {
          return const Center(child: CircularProgressIndicator());
        }
        if (store.loadError != null || dataset == null) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(store.loadError ?? '未能加载词库'),
            ),
          );
        }

        final fabActions = <ExpressiveFabMenuAction>[
          ExpressiveFabMenuAction(
            label: store.latestErrorCount > 0
                ? '全部错词 (${store.latestErrorCount})'
                : '全部错词',
            icon: Icons.local_fire_department_rounded,
            onTap: () {
              _openFlashcards(
                title: '全部错词',
                entries: store.latestErrorEntries(),
                order: StudyOrder.mostForgotten,
              );
            },
          ),
          ExpressiveFabMenuAction(
            label: '随机 50',
            icon: Icons.casino_rounded,
            onTap: () {
              _openFlashcards(
                title: '全库随机 50 词',
                entries: store.randomSampleEntries(50),
                order: StudyOrder.shuffle,
              );
            },
          ),
          ExpressiveFabMenuAction(
            label: '组合',
            icon: Icons.checklist_rtl_rounded,
            onTap: () {
              setState(() => _multiSelectMode = true);
            },
          ),
        ];

        final screenW = MediaQuery.sizeOf(context).width;
        final isWide = screenW >= 900;
        final twoColUnits = screenW >= 1080;

        return Stack(
          children: [
            ListView(
              padding: EdgeInsets.fromLTRB(
                isWide ? 28 : 16,
                isWide ? 80 : 72,
                isWide ? 28 : 16,
                96,
              ),
              children: [
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 1440),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _buildHeroCard(context, store, isWide: isWide),
                        if (_multiSelectMode) ...[
                          const SizedBox(height: 12),
                          _buildMultiSelectBar(context, dataset),
                        ],
                        const SizedBox(height: 14),
                        if (twoColUnits)
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    for (var i = 0;
                                        i < dataset.units.length;
                                        i += 2) ...[
                                      _buildUnitCard(
                                        context,
                                        store,
                                        dataset.units[i],
                                      ),
                                      const SizedBox(height: 12),
                                    ],
                                  ],
                                ),
                              ),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    for (var i = 1;
                                        i < dataset.units.length;
                                        i += 2) ...[
                                      _buildUnitCard(
                                        context,
                                        store,
                                        dataset.units[i],
                                      ),
                                      const SizedBox(height: 12),
                                    ],
                                  ],
                                ),
                              ),
                            ],
                          )
                        else
                          for (final unit in dataset.units) ...[
                            _buildUnitCard(context, store, unit),
                            const SizedBox(height: 10),
                          ],
                      ],
                    ),
                  ),
                ),
              ],
            ),
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: StickyBlurredPageHeader(
                title: '课程',
                trailing: [
                  _SyncPillButton(
                    isSyncing: store.isSyncing,
                    isConfigured: store.syncConfig.isConfigured,
                    onTap: () => unawaited(_triggerQuickSync()),
                  ),
                ],
              ),
            ),
            if (_multiSelectMode)
              Positioned(
                right: 16,
                bottom: 16,
                child: UiInspectTag(
                  page: '课程页',
                  label: '多选底部悬浮按钮',
                  symbol: 'CoursesPage.build (multiSelectActions)',
                  file: 'lib/pages/courses_page.dart',
                  line: 370,
                  layer: 20,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Material(
                        color: scheme.surfaceContainerHigh,
                        shape: const StadiumBorder(),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          customBorder: const StadiumBorder(),
                          onTap: () {
                            setState(() {
                              _multiSelectMode = false;
                              _selectedLessons.clear();
                            });
                          },
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 14,
                            ),
                            child: Text(
                              '取消',
                              style: Theme.of(context)
                                  .textTheme
                                  .labelLarge
                                  ?.copyWith(color: scheme.onSurface),
                            ),
                          ),
                        ),
                      ),
                      if (selectedEntriesCount > 0) ...[
                        const SizedBox(width: 8),
                        Material(
                          color: scheme.primary,
                          shape: const StadiumBorder(),
                          clipBehavior: Clip.antiAlias,
                          child: InkWell(
                            customBorder: const StadiumBorder(),
                            onTap: () => unawaited(_showCombinedLaunchSheet()),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 20,
                                vertical: 14,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.play_arrow_rounded,
                                    size: 20,
                                    color: scheme.onPrimary,
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    '开始 ($selectedEntriesCount)',
                                    style: Theme.of(context)
                                        .textTheme
                                        .labelLarge
                                        ?.copyWith(color: scheme.onPrimary),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              )
            else
              ExpressiveFabMenu(
                expanded: _fabExpanded,
                onExpandedChanged: (v) => setState(() => _fabExpanded = v),
                actions: fabActions,
              ),
          ],
        );
      },
    );
  }

  Widget _buildMultiSelectBar(BuildContext context, VocabDataset dataset) {
    final scheme = Theme.of(context).colorScheme;
    final allSelected = _selectedLessons.length == dataset.lessonById.length;
    return UiInspectTag(
      page: '课程页',
      label: '多选状态提示条',
      symbol: '_buildMultiSelectBar',
      file: 'lib/pages/courses_page.dart',
      line: 454,
      child: ExpressiveCard(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        color: scheme.primaryContainer.withValues(alpha: 0.55),
        borderRadius: ExpressiveRadii.md,
        child: Row(
          children: [
            Icon(Icons.checklist_rtl_rounded, size: 18, color: scheme.primary),
            const SizedBox(width: 8),
            Text(
              '已选 ${_selectedLessons.length} 课',
              style: Theme.of(context).textTheme.labelLarge?.copyWith(
                color: scheme.onPrimaryContainer,
              ),
            ),
            const Spacer(),
            TextButton(
              onPressed: () {
                setState(() {
                  if (allSelected) {
                    _selectedLessons.clear();
                  } else {
                    _selectedLessons.addAll(dataset.lessonById.keys);
                  }
                });
              },
              child: Text(allSelected ? '清空' : '全选'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHeroCard(
    BuildContext context,
    VocabStore store, {
    bool isWide = false,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final totalUnique = store.totalUniqueWords;
    final cleanKnown =
        (store.reviewedUniqueCount - store.latestErrorCount).clamp(0, totalUnique);
    final masteryRatio = totalUnique == 0 ? 0.0 : cleanKnown / totalUnique;
    final pct = (masteryRatio * 100).toStringAsFixed(1);

    final progressBlock = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Text(
              '$pct%',
              style: textTheme.headlineMedium?.copyWith(
                color: scheme.primary,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(width: 10),
            Text(
              '$cleanKnown / $totalUnique',
              style: textTheme.bodyMedium?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
            const Spacer(),
            if (store.streakDays > 0)
              TonalPillBadge(
                label: '${store.streakDays} 天',
                icon: Icons.local_fire_department_rounded,
                compact: true,
                backgroundColor: scheme.tertiaryContainer,
                foregroundColor: scheme.onTertiaryContainer,
              ),
          ],
        ),
        const SizedBox(height: 10),
        M3WavyLinearProgressIndicator(value: masteryRatio, height: 12),
      ],
    );

    final statsRow = Row(
      children: [
        Expanded(
          child: _HeroMiniStat(
            label: '今日',
            value: '${store.todayReviewedCount}',
            icon: Icons.bolt_rounded,
            color: scheme.primary,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _HeroMiniStat(
            label: '错词',
            value: '${store.latestErrorCount}',
            icon: Icons.error_outline_rounded,
            color: scheme.error,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _HeroMiniStat(
            label: '收藏',
            value: '${store.starredCount}',
            icon: Icons.star_rounded,
            color: const Color(0xFFD68D0B),
          ),
        ),
      ],
    );

    return UiInspectTag(
      page: '课程页',
      label: '顶部总览大卡 (Hero 卡)',
      symbol: '_buildHeroCard',
      file: 'lib/pages/courses_page.dart',
      line: 489,
      child: ExpressiveCard(
        padding: EdgeInsets.all(isWide ? 22 : 18),
        color: scheme.primaryContainer.withValues(alpha: 0.42),
        child: isWide
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(flex: 6, child: progressBlock),
                  const SizedBox(width: 24),
                  Expanded(flex: 5, child: statsRow),
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  progressBlock,
                  const SizedBox(height: 14),
                  statsRow,
                ],
              ),
      ),
    );
  }

  Widget _buildUnitCard(
    BuildContext context,
    VocabStore store,
    UnitMeta unit,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final summary = store.unitProgress(unit.unit);
    final expanded = _expandedUnits.contains(unit.unit);

    final lessonNumbers = unit.lessons.map((l) => l.lesson).toList();
    final lessonRange = lessonNumbers.isEmpty
        ? ''
        : 'L${lessonNumbers.first}–L${lessonNumbers.last}';
    final selectedCountInUnit =
        lessonNumbers.where(_selectedLessons.contains).length;
    final allUnitSelected =
        lessonNumbers.isNotEmpty && selectedCountInUnit == lessonNumbers.length;

    final cardShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(ExpressiveRadii.lg),
    );
    final headerShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(
        top: const Radius.circular(ExpressiveRadii.lg),
        bottom: Radius.circular(expanded ? 0 : ExpressiveRadii.lg),
      ),
    );

    return UiInspectTag(
      page: '课程页',
      label: '单元折叠大卡 (${unit.title})',
      symbol: '_buildUnitCard',
      file: 'lib/pages/courses_page.dart',
      line: 593,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 260),
        curve: const Cubic(0.18, 0.88, 0.24, 1.0),
        decoration: BoxDecoration(
          color: expanded
              ? scheme.surfaceContainer
              : scheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(ExpressiveRadii.lg),
          border: Border.all(
            color: expanded
                ? scheme.primary.withValues(alpha: 0.16)
                : Colors.transparent,
            width: 1,
          ),
        ),
        child: Material(
          color: Colors.transparent,
          shape: cardShape,
          clipBehavior: Clip.antiAlias,
          child: Column(
        children: [
          InkWell(
            customBorder: headerShape,
            onTap: () {
              if (_multiSelectMode) {
                _toggleUnitSelection(unit);
              } else {
                HapticFeedback.selectionClick();
                setState(() {
                  if (!_expandedUnits.add(unit.unit)) {
                    _expandedUnits.remove(unit.unit);
                  }
                });
              }
            },
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 10, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      if (_multiSelectMode)
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: Checkbox(
                            value: allUnitSelected
                                ? true
                                : (selectedCountInUnit > 0 ? null : false),
                            tristate: true,
                            onChanged: (_) => _toggleUnitSelection(unit),
                          ),
                        )
                      else
                        Container(
                          width: 38,
                          height: 38,
                          margin: const EdgeInsets.only(right: 12),
                          decoration: BoxDecoration(
                            color: scheme.primaryContainer,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Center(
                            child: Text(
                              'U${unit.unit}',
                              style: textTheme.labelLarge?.copyWith(
                                color: scheme.onPrimaryContainer,
                              ),
                            ),
                          ),
                        ),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Text(unit.title, style: textTheme.titleMedium),
                                if (summary.latestErrorUnique > 0) ...[
                                  const SizedBox(width: 6),
                                  UiInspectTag(
                                    page: '课程页',
                                    label: '单元错词快捷药丸',
                                    symbol: 'CoursesPage._buildUnitCard(errorPill)',
                                    file: 'lib/pages/courses_page.dart',
                                    line: 687,
                                    child: Material(
                                      color: scheme.errorContainer,
                                      shape: const StadiumBorder(),
                                      clipBehavior: Clip.antiAlias,
                                      child: InkWell(
                                        customBorder: const StadiumBorder(),
                                        onTap: _multiSelectMode
                                            ? null
                                            : () {
                                                HapticFeedback.selectionClick();
                                                final errorEntries = store
                                                    .latestErrorEntries(
                                                      unit: unit.unit,
                                                    );
                                                _openFlashcards(
                                                  title: '${unit.title} · 错词',
                                                  entries: errorEntries,
                                                  order: StudyOrder.mostForgotten,
                                                );
                                              },
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 9,
                                            vertical: 3,
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Icon(
                                                Icons.local_fire_department_rounded,
                                                size: 13,
                                                color: scheme.onErrorContainer,
                                              ),
                                              const SizedBox(width: 3),
                                              Text(
                                                '错 ${summary.latestErrorUnique}',
                                                style: textTheme.labelSmall
                                                    ?.copyWith(
                                                      color:
                                                          scheme.onErrorContainer,
                                                      fontWeight: FontWeight.w600,
                                                    ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '$lessonRange · ${summary.cleanLatestKnownUnique}/${summary.totalUnique}',
                              style: textTheme.bodySmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (!_multiSelectMode)
                        UiInspectTag(
                          page: '课程页',
                          label: '整单元学习药丸',
                          symbol: '_buildUnitCard (wholeUnitPill)',
                          file: 'lib/pages/courses_page.dart',
                          line: 749,
                          child: Material(
                            color: scheme.secondaryContainer,
                            shape: const StadiumBorder(),
                            clipBehavior: Clip.antiAlias,
                            child: InkWell(
                              customBorder: const StadiumBorder(),
                              onTap: () {
                                final entries =
                                    store.dataset?.entriesByUnit[unit.unit] ??
                                    const [];
                                _openFlashcards(
                                  title: unit.title,
                                  entries: entries,
                                  order: StudyOrder.original,
                                  sequentialScopeKey: 'unit:${unit.unit}',
                                );
                              },
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 7,
                                ),
                                child: Text(
                                  '整单元',
                                  style: textTheme.labelMedium?.copyWith(
                                    color: scheme.onSecondaryContainer,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      const SizedBox(width: 2),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        onPressed: () {
                          setState(() {
                            if (!_expandedUnits.add(unit.unit)) {
                              _expandedUnits.remove(unit.unit);
                            }
                          });
                        },
                        icon: AnimatedRotation(
                          turns: expanded ? 0.5 : 0.0,
                          duration: const Duration(milliseconds: 280),
                          curve: const Cubic(0.22, 1.0, 0.36, 1.0),
                          child: const Icon(Icons.expand_more_rounded),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  M3WavyLinearProgressIndicator(
                    value: summary.latestMasteryRatio,
                    height: 9,
                    strokeWidth: 2.8,
                    animate: false,
                  ),
                ],
              ),
            ),
          ),
          ExpressiveAccordionReveal(
            expanded: expanded,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final twoCols = constraints.maxWidth >= 560;
                  if (!twoCols) {
                    return Column(
                      children: [
                        for (var i = 0; i < unit.lessons.length; i++) ...[
                          if (i > 0) const SizedBox(height: 8),
                          _buildLessonTile(context, store, unit.lessons[i]),
                        ],
                      ],
                    );
                  }
                  return Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final lesson in unit.lessons)
                        SizedBox(
                          width: (constraints.maxWidth - 8) / 2,
                          child: _buildLessonTile(context, store, lesson),
                        ),
                    ],
                  );
                },
              ),
            ),
          ),
        ],
      ),
      ),
      ),
    );
  }

  Widget _buildLessonTile(
    BuildContext context,
    VocabStore store,
    LessonMeta lesson,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final summary = store.lessonProgress(lesson.lesson);
    final selected = _selectedLessons.contains(lesson.lesson);
    final entries = store.dataset?.entriesByLesson[lesson.lesson] ?? const [];
    final scopeKey = 'lesson:${lesson.lesson}';
    final nextSeqIdx = store.nextSequentialIndex(scopeKey, entries);
    final seqLabel = nextSeqIdx > 0 ? '续 #${nextSeqIdx + 1}' : '顺序';
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(ExpressiveRadii.md),
    );

    return UiInspectTag(
      page: '课程页',
      label: '课时子卡 (${lesson.title})',
      symbol: '_buildLessonTile',
      file: 'lib/pages/courses_page.dart',
      line: 849,
      child: Material(
        color: selected
            ? scheme.primaryContainer.withValues(alpha: 0.7)
            : scheme.surfaceContainerLowest,
        shape: shape,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
        customBorder: shape,
        onTap: _multiSelectMode
            ? () => _toggleLessonSelection(lesson.lesson)
            : () => _openFlashcards(
                  title: lesson.title,
                  entries: entries,
                  order: StudyOrder.original,
                  sequentialScopeKey: scopeKey,
                ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  if (_multiSelectMode)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: Icon(
                        selected
                            ? Icons.check_circle_rounded
                            : Icons.radio_button_unchecked_rounded,
                        size: 19,
                        color: selected
                            ? scheme.primary
                            : scheme.onSurfaceVariant,
                      ),
                    ),
                  Text(lesson.title, style: textTheme.titleSmall),
                  const Spacer(),
                  Text(
                    '${summary.cleanLatestKnownUnique}/${lesson.count}',
                    style: textTheme.labelSmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              M3WavyLinearProgressIndicator(
                value: summary.latestMasteryRatio,
                height: 7,
                strokeWidth: 2.5,
                animate: false,
              ),
              if (!_multiSelectMode) ...[
                const SizedBox(height: 10),
                // Strict single-row layout that never wraps into awkward 2 lines on 360dp phones
                Row(
                  children: [
                    Expanded(
                      child: _LessonActionPill(
                        label: seqLabel,
                        icon: Icons.play_arrow_rounded,
                        bg: scheme.primaryContainer,
                        fg: scheme.onPrimaryContainer,
                        onTap: () => _openFlashcards(
                          title: lesson.title,
                          entries: entries,
                          order: StudyOrder.original,
                          sequentialScopeKey: scopeKey,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: _LessonActionPill(
                        label: '乱序',
                        icon: Icons.shuffle_rounded,
                        bg: scheme.secondaryContainer,
                        fg: scheme.onSecondaryContainer,
                        onTap: () => _openFlashcards(
                          title: '${lesson.title} · 乱序',
                          entries: entries,
                          order: StudyOrder.shuffle,
                        ),
                      ),
                    ),
                    if (summary.latestErrorUnique > 0) ...[
                      const SizedBox(width: 6),
                      Expanded(
                        child: _LessonActionPill(
                          label: '错 ${summary.latestErrorUnique}',
                          icon: Icons.local_fire_department_rounded,
                          bg: scheme.errorContainer,
                          fg: scheme.onErrorContainer,
                          onTap: () {
                            final errorEntries = store.latestErrorEntries(
                              lesson: lesson.lesson,
                            );
                            _openFlashcards(
                              title: '${lesson.title} · 错词',
                              entries: errorEntries,
                              order: StudyOrder.mostForgotten,
                            );
                          },
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
      ),
    );
  }
}

class _HeroMiniStat extends StatelessWidget {
  const _HeroMiniStat({
    required this.label,
    required this.value,
    required this.icon,
    required this.color,
  });

  final String label;
  final String value;
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return UiInspectTag(
      page: '课程页',
      label: '总览迷你数据块 ($label)',
      symbol: 'CoursesPage._HeroMiniStat($label)',
      file: 'lib/pages/courses_page.dart',
      line: 984,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerLowest.withValues(alpha: 0.85),
          borderRadius: BorderRadius.circular(ExpressiveRadii.md),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 14, color: color),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.labelSmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 3),
            Text(
              value,
              style: textTheme.titleLarge?.copyWith(
                color: scheme.onSurface,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LessonActionPill extends StatelessWidget {
  const _LessonActionPill({
    required this.label,
    required this.icon,
    required this.bg,
    required this.fg,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final Color bg;
  final Color fg;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return UiInspectTag(
      page: '课程页',
      label: '课时操作药丸 ($label)',
      symbol: 'CoursesPage._LessonActionPill($label)',
      file: 'lib/pages/courses_page.dart',
      line: 1041,
      child: Material(
        color: bg,
        shape: const StadiumBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: 14, color: fg),
                const SizedBox(width: 4),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: fg,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SyncPillButton extends StatelessWidget {
  const _SyncPillButton({
    required this.isSyncing,
    required this.isConfigured,
    required this.onTap,
  });

  final bool isSyncing;
  final bool isConfigured;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final bg = isConfigured
        ? scheme.secondaryContainer
        : scheme.surfaceContainerHigh;
    final fg = isConfigured
        ? scheme.onSecondaryContainer
        : scheme.onSurfaceVariant;

    return UiInspectTag(
      page: '课程页',
      label: '快捷同步药丸按钮',
      symbol: '_SyncPillButton',
      file: 'lib/pages/courses_page.dart',
      line: 1092,
      layer: 10,
      child: Material(
        color: bg,
        shape: const StadiumBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: isSyncing ? null : onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (isSyncing)
                  SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(strokeWidth: 2, color: fg),
                  )
                else
                  Icon(
                    isConfigured
                        ? Icons.cloud_done_outlined
                        : Icons.cloud_off_outlined,
                    size: 15,
                    color: fg,
                  ),
                const SizedBox(width: 5),
                Text(
                  isSyncing ? '同步中' : (isConfigured ? '同步' : '未同步'),
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: fg,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
