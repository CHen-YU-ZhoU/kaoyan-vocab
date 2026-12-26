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
import 'flashcard_page.dart';

enum _HubCategory {
  errors('错词'),
  starred('收藏'),
  unmastered('未掌握'),
  all('全部');

  const _HubCategory(this.label);
  final String label;
}

enum _HubSort {
  mostForgotten('错次'),
  recentForgot('最近'),
  courseOrder('课序'),
  alphabetical('A-Z');

  const _HubSort(this.label);
  final String label;
}

/// Two-layer self-test mask mode:
/// - [off]: both mnemonic & translation visible
/// - [all]: both mnemonic & translation masked (row tap peels layer 1 mnemonic -> layer 2 translation)
/// - [meaningOnly]: mnemonic visible, translation masked (row tap peels translation)
enum _MaskMode {
  off('遮罩'),
  all('全遮'),
  meaningOnly('显助记');

  const _MaskMode(this.label);
  final String label;
}

class ReviewHubPage extends StatefulWidget {
  const ReviewHubPage({
    super.key,
    required this.store,
    required this.tts,
    this.isActive = true,
  });

  final VocabStore store;
  final TtsService tts;
  final bool isActive;

  @override
  State<ReviewHubPage> createState() => _ReviewHubPageState();
}

class _ReviewHubPageState extends State<ReviewHubPage>
    with WidgetsBindingObserver {
  final TextEditingController _searchCtrl = TextEditingController();

  _HubCategory _category = _HubCategory.errors;
  _HubSort _sort = _HubSort.mostForgotten;
  int _minForgetCount = 0;
  final Set<int> _selectedUnits = {};
  final Set<int> _selectedLessons = {};
  bool _onlyStarred = false;
  bool _hideMastered = true;
  bool _onlyWithNote = false;
  bool _filtersExpanded = false;

  _MaskMode _maskMode = _MaskMode.off;
  /// Per-word reveal level when masking is active:
  /// 0 = fully masked, 1 = mnemonic shown (meaning still masked), 2 = fully revealed.
  final Map<String, int> _revealStageByWordKey = {};
  final Set<int> _expandedAllUnits = {1};
  int? _browseUnit;
  int? _browseLesson;

  bool _fabExpanded = false;
  bool _isListening = false;
  bool _isListenPaused = false;
  List<VocabEntry> _listenQueue = const [];
  int _listenIndex = 0;
  String _listenPhase = 'en';
  int _listenRunToken = 0;
  final GlobalKey _playingRowKey = GlobalKey();

  DateTime? _dwellSegmentStart;
  Timer? _dwellFlushTimer;
  String? _reviewSessionId;
  bool _inSubRoute = false;
  bool _appResumed = true;

  bool get _shouldTrackDwell => widget.isActive && !_inSubRoute && _appResumed;

  VocabEntry? get _currentListeningEntry =>
      (_isListening && _listenIndex >= 0 && _listenIndex < _listenQueue.length)
          ? _listenQueue[_listenIndex]
          : null;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _syncDwellTracking();
  }

  @override
  void didUpdateWidget(covariant ReviewHubPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isActive != widget.isActive) {
      if (!widget.isActive) {
        _stopDwellTracking(endSession: true);
        if (_fabExpanded) {
          setState(() => _fabExpanded = false);
        }
        if (_isListening && !_isListenPaused) {
          _pauseListening();
        }
      } else {
        _syncDwellTracking();
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _appResumed = true;
      _syncDwellTracking();
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.detached) {
      _appResumed = false;
      _stopDwellTracking(endSession: false);
    }
  }

  String _currentScopeKey() {
    if (_category == _HubCategory.all) {
      if (_browseLesson != null) return 'review:lesson:$_browseLesson';
      if (_browseUnit != null) return 'review:unit:$_browseUnit';
    }
    return 'review:${_category.name}';
  }

  Map<String, dynamic> _currentDwellMeta() => {
    'category': _category.name,
    'maskMode': _maskMode.name,
    if (_browseUnit != null) 'browseUnit': _browseUnit,
    if (_browseLesson != null) 'browseLesson': _browseLesson,
    if (_minForgetCount > 0) 'minForgetCount': _minForgetCount,
  };

  void _speakEntry(VocabEntry entry) {
    widget.store.logInteraction(
      type: 'tts_play',
      source: StudyTimeSource.reviewHub.wireName,
      sessionId: _reviewSessionId,
      scopeKey: _currentScopeKey(),
      entry: entry,
      meta: {
        'accent': widget.store.settings.accent,
        'rate': widget.store.settings.speechRate,
      },
    );
    unawaited(
      widget.tts.speak(
        entry.word,
        accent: widget.store.settings.accent,
        rate: widget.store.settings.speechRate,
      ),
    );
  }

  int _effectiveRevealStage(String wordKey) {
    switch (_maskMode) {
      case _MaskMode.off:
        return 2;
      case _MaskMode.all:
        return _revealStageByWordKey[wordKey] ?? 0;
      case _MaskMode.meaningOnly:
        return _revealStageByWordKey[wordKey] ?? 1;
    }
  }

  void _syncDwellTracking() {
    if (!_shouldTrackDwell) {
      _stopDwellTracking(endSession: false);
      return;
    }
    if (_reviewSessionId == null && widget.store.initialized) {
      _reviewSessionId = widget.store.startStudySession(
        source: StudyTimeSource.reviewHub,
        title: '词本 · ${_category.label}',
        scopeKey: _currentScopeKey(),
        meta: _currentDwellMeta(),
      );
    }
    _dwellSegmentStart ??= DateTime.now();
    _dwellFlushTimer ??= Timer.periodic(
      const Duration(seconds: 10),
      (_) => _flushDwellTime(restart: _shouldTrackDwell),
    );
  }

  void _flushDwellTime({bool restart = false}) {
    final start = _dwellSegmentStart;
    if (start != null) {
      final secs = DateTime.now().difference(start).inSeconds;
      if (secs > 0) {
        if (_reviewSessionId == null && widget.store.initialized) {
          _reviewSessionId = widget.store.startStudySession(
            source: StudyTimeSource.reviewHub,
            title: '词本 · ${_category.label}',
            scopeKey: _currentScopeKey(),
            meta: _currentDwellMeta(),
          );
        }
        widget.store.recordStudySeconds(
          math.min(secs, 120),
          source: StudyTimeSource.reviewHub,
          sessionId: _reviewSessionId,
          scopeKey: _currentScopeKey(),
          meta: _currentDwellMeta(),
        );
      }
      _dwellSegmentStart = restart ? DateTime.now() : null;
    } else if (restart) {
      _dwellSegmentStart = DateTime.now();
    }
  }

  void _stopDwellTracking({required bool endSession}) {
    _dwellFlushTimer?.cancel();
    _dwellFlushTimer = null;
    _flushDwellTime(restart: false);
    if (endSession && _reviewSessionId != null) {
      widget.store.finishStudySession(_reviewSessionId!, completed: true);
      _reviewSessionId = null;
    }
  }

  Future<void> _pushFlashcardRoute(MaterialPageRoute<void> route) async {
    if (_isListening) {
      _stopListening();
    }
    _inSubRoute = true;
    _stopDwellTracking(endSession: false);
    try {
      await Navigator.of(context).push(route);
    } finally {
      _inSubRoute = false;
      if (mounted) {
        _syncDwellTracking();
      }
    }
  }

  void _startListening(List<VocabEntry> entries, {int startIndex = 0}) {
    if (entries.isEmpty) return;
    HapticFeedback.selectionClick();
    final queue = List<VocabEntry>.of(entries);
    final clampedStart = startIndex.clamp(0, queue.length - 1);
    final token = ++_listenRunToken;
    setState(() {
      _listenQueue = queue;
      _listenIndex = clampedStart;
      _isListening = true;
      _isListenPaused = false;
      _listenPhase = 'en';
    });
    widget.store.logInteraction(
      type: 'listen_start',
      source: StudyTimeSource.reviewHub.wireName,
      sessionId: _reviewSessionId,
      scopeKey: _currentScopeKey(),
      entry: queue[clampedStart],
      meta: {
        'count': queue.length,
        'accent': widget.store.settings.accent,
        'listenRate': widget.store.settings.listenRate,
      },
    );
    _scheduleScrollPlayingRowIntoView();
    unawaited(_runListenLoop(token));
  }

  void _pauseListening() {
    if (!_isListening || _isListenPaused) return;
    _listenRunToken++;
    unawaited(widget.tts.stop());
    if (mounted) {
      setState(() => _isListenPaused = true);
    } else {
      _isListenPaused = true;
    }
  }

  void _resumeListening() {
    if (!_isListening || !_isListenPaused || _listenQueue.isEmpty) return;
    HapticFeedback.selectionClick();
    final token = ++_listenRunToken;
    setState(() {
      _isListenPaused = false;
      _listenPhase = 'en';
    });
    _scheduleScrollPlayingRowIntoView();
    unawaited(_runListenLoop(token));
  }

  void _stepListening(int delta) {
    if (!_isListening || _listenQueue.isEmpty) return;
    final next = (_listenIndex + delta).clamp(0, _listenQueue.length - 1);
    if (next == _listenIndex && _isListenPaused) return;
    HapticFeedback.selectionClick();
    final token = ++_listenRunToken;
    unawaited(widget.tts.stop());
    setState(() {
      _listenIndex = next;
      _listenPhase = 'en';
    });
    _scheduleScrollPlayingRowIntoView();
    if (!_isListenPaused) {
      unawaited(_runListenLoop(token));
    }
  }

  void _jumpListeningToIndex(int index) {
    if (!_isListening || index < 0 || index >= _listenQueue.length) return;
    HapticFeedback.selectionClick();
    final token = ++_listenRunToken;
    unawaited(widget.tts.stop());
    setState(() {
      _listenIndex = index;
      _isListenPaused = false;
      _listenPhase = 'en';
    });
    _scheduleScrollPlayingRowIntoView();
    unawaited(_runListenLoop(token));
  }

  void _stopListening({bool notify = true}) {
    if (!_isListening && _listenQueue.isEmpty) return;
    _listenRunToken++;
    unawaited(widget.tts.stop());
    if (notify && mounted) {
      setState(() {
        _isListening = false;
        _isListenPaused = false;
        _listenQueue = const [];
        _listenIndex = 0;
        _listenPhase = 'en';
      });
    } else {
      _isListening = false;
      _isListenPaused = false;
      _listenQueue = const [];
      _listenIndex = 0;
      _listenPhase = 'en';
    }
  }

  void _scheduleScrollPlayingRowIntoView() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_isListening) return;
      final ctx = _playingRowKey.currentContext;
      if (ctx != null) {
        Scrollable.ensureVisible(
          ctx,
          alignment: 0.35,
          duration: const Duration(milliseconds: 280),
          curve: Curves.easeOutCubic,
        );
      }
    });
  }

  Future<void> _runListenLoop(int token) async {
    while (mounted &&
        _isListening &&
        !_isListenPaused &&
        token == _listenRunToken &&
        _listenIndex < _listenQueue.length) {
      final entry = _listenQueue[_listenIndex];
      if (mounted) {
        setState(() => _listenPhase = 'en');
        _scheduleScrollPlayingRowIntoView();
      }

      final rate = widget.store.settings.listenRate.clamp(0.5, 2.0);
      final accent = widget.store.settings.accent;

      await widget.tts.speakAndWait(
        entry.word,
        accent: accent,
        rate: rate,
      );
      if (!mounted ||
          !_isListening ||
          _isListenPaused ||
          token != _listenRunToken) {
        return;
      }

      final zhText = TtsService.formatMeaningForSpeech(entry.meaning);
      if (zhText.isNotEmpty) {
        final enToZhMs = (280 / rate).round().clamp(140, 460);
        await Future<void>.delayed(Duration(milliseconds: enToZhMs));
        if (!mounted ||
            !_isListening ||
            _isListenPaused ||
            token != _listenRunToken) {
          return;
        }

        if (mounted) {
          setState(() => _listenPhase = 'zh');
        }
        final zhRate = widget.store.settings.listenRate.clamp(0.5, 2.0);
        await widget.tts.speakAndWait(
          zhText,
          accent: 'zh-CN',
          rate: zhRate,
        );
        if (!mounted ||
            !_isListening ||
            _isListenPaused ||
            token != _listenRunToken) {
          return;
        }
      }

      if (_listenIndex + 1 >= _listenQueue.length) {
        final total = _listenQueue.length;
        if (mounted) {
          setState(() {
            _isListening = false;
            _isListenPaused = false;
            _listenQueue = const [];
            _listenIndex = 0;
            _listenPhase = 'en';
          });
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('听词完成（$total 词）')),
          );
        }
        return;
      }

      final nextRate = widget.store.settings.listenRate.clamp(0.5, 2.0);
      final betweenWordsMs = (580 / nextRate).round().clamp(260, 960);
      await Future<void>.delayed(Duration(milliseconds: betweenWordsMs));
      if (!mounted ||
          !_isListening ||
          _isListenPaused ||
          token != _listenRunToken) {
        return;
      }

      if (mounted) {
        setState(() {
          _listenIndex++;
          _listenPhase = 'en';
        });
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _stopListening(notify: false);
    _stopDwellTracking(endSession: true);
    _searchCtrl.dispose();
    super.dispose();
  }

  bool get _hasActiveFilters =>
      _minForgetCount > 0 ||
      _selectedUnits.isNotEmpty ||
      _selectedLessons.isNotEmpty ||
      _onlyStarred ||
      _onlyWithNote ||
      (_category == _HubCategory.errors && !_hideMastered) ||
      _searchCtrl.text.trim().isNotEmpty;

  bool get _showAllCourseBrowser =>
      _category == _HubCategory.all &&
      _browseUnit == null &&
      _browseLesson == null &&
      !_hasActiveFilters;

  void _resetFilters() {
    if (_isListening) {
      _stopListening();
    }
    setState(() {
      _searchCtrl.clear();
      _minForgetCount = 0;
      _selectedUnits.clear();
      _selectedLessons.clear();
      _onlyStarred = false;
      _hideMastered = _category == _HubCategory.errors;
      _onlyWithNote = false;
      _revealStageByWordKey.clear();
    });
  }

  void _openScopeFlashcards({
    required String title,
    required List<VocabEntry> entries,
    StudyOrder? order,
    String? sequentialScopeKey,
  }) {
    if (entries.isEmpty) return;
    final settings = widget.store.settings;
    final effectiveOrder = order ??
        (settings.defaultShuffle ? StudyOrder.shuffle : StudyOrder.original);
    final effectiveStart = (effectiveOrder == StudyOrder.original &&
            sequentialScopeKey != null)
        ? widget.store.nextSequentialIndex(sequentialScopeKey, entries)
        : 0;
    unawaited(
      _pushFlashcardRoute(
        MaterialPageRoute<void>(
          builder: (_) => FlashcardPage(
            store: widget.store,
            tts: widget.tts,
            title: title,
            entries: entries,
            order: effectiveOrder,
            requeueEnabled: settings.requeueForgotten,
            reverseMode: settings.reverseMode,
            initialIndex: effectiveStart,
            sequentialScopeKey: sequentialScopeKey,
          ),
        ),
      ),
    );
  }

  List<VocabEntry> _computeFilteredEntries(VocabStore store) {
    final ds = store.dataset;
    if (ds == null) return const [];

    final query = _searchCtrl.text.trim().toLowerCase();
    final matched = <VocabEntry>[];

    if (_category == _HubCategory.all &&
        (_browseLesson != null || _browseUnit != null)) {
      final scoped = _browseLesson != null
          ? (ds.entriesByLesson[_browseLesson!] ?? const <VocabEntry>[])
          : (ds.entriesByUnit[_browseUnit!] ?? const <VocabEntry>[]);
      for (final candidate in scoped) {
        final p = store.progressFor(candidate.wordKey);
        if (_hideMastered && p.mastered && p.forgetCount > 0) continue;
        if (_minForgetCount > 0 && p.forgetCount < _minForgetCount) continue;
        if (_onlyStarred && !p.starred) continue;
        if (_onlyWithNote && p.note.isEmpty) continue;
        if (query.isNotEmpty) {
          final inWord = candidate.word.toLowerCase().contains(query);
          final inMeaning = candidate.meaning.toLowerCase().contains(query);
          final inNote = p.note.toLowerCase().contains(query);
          final inMnemonic = candidate.mnemonic.toLowerCase().contains(query);
          final inExampleSource =
              candidate.exampleSource.toLowerCase().contains(query);
          if (!inWord && !inMeaning && !inNote && !inMnemonic && !inExampleSource) {
            continue;
          }
        }
        matched.add(candidate);
      }
    } else {
      for (final key in ds.uniqueWordKeys) {
        final list = ds.entriesByWordKey[key];
        if (list == null || list.isEmpty) continue;
        final p = store.progressFor(key);

        VocabEntry? candidate;
        if (_selectedUnits.isEmpty && _selectedLessons.isEmpty) {
          candidate = list.first;
        } else {
          for (final item in list) {
            final unitOk =
                _selectedUnits.isEmpty || _selectedUnits.contains(item.unit);
            final lessonOk = _selectedLessons.isEmpty ||
                _selectedLessons.contains(item.lesson);
            if (unitOk && lessonOk) {
              candidate = item;
              break;
            }
          }
        }
        if (candidate == null) continue;

        switch (_category) {
          case _HubCategory.errors:
            if (p.forgetCount < 1) continue;
            if (_hideMastered && p.mastered) continue;
          case _HubCategory.starred:
            if (!p.starred) continue;
          case _HubCategory.unmastered:
            if (p.hasReviewed && !p.isActiveError) continue;
          case _HubCategory.all:
            if (_hideMastered && p.mastered && p.forgetCount > 0) continue;
        }

        if (_minForgetCount > 0 && p.forgetCount < _minForgetCount) continue;
        if (_onlyStarred && !p.starred) continue;
        if (_onlyWithNote && p.note.isEmpty) continue;

        if (query.isNotEmpty) {
          final inWord = candidate.word.toLowerCase().contains(query);
          final inMeaning = candidate.meaning.toLowerCase().contains(query);
          final inNote = p.note.toLowerCase().contains(query);
          final inMnemonic = candidate.mnemonic.toLowerCase().contains(query);
          final inExampleSource =
              candidate.exampleSource.toLowerCase().contains(query);
          if (!inWord && !inMeaning && !inNote && !inMnemonic && !inExampleSource) {
            continue;
          }
        }

        matched.add(candidate);
      }
    }

    final effectiveSort =
        (_category == _HubCategory.all &&
                (_browseLesson != null || _browseUnit != null) &&
                _sort == _HubSort.mostForgotten &&
                !_hasActiveFilters)
            ? _HubSort.courseOrder
            : _sort;

    matched.sort((a, b) {
      final pa = store.progressFor(a.wordKey);
      final pb = store.progressFor(b.wordKey);
      switch (effectiveSort) {
        case _HubSort.mostForgotten:
          final fc = pb.forgetCount.compareTo(pa.forgetCount);
          if (fc != 0) return fc;
          final rf = pb.lastForgotAt.compareTo(pa.lastForgotAt);
          if (rf != 0) return rf;
          return a.order.compareTo(b.order);
        case _HubSort.recentForgot:
          final rf = pb.lastForgotAt.compareTo(pa.lastForgotAt);
          if (rf != 0) return rf;
          final fc = pb.forgetCount.compareTo(pa.forgetCount);
          if (fc != 0) return fc;
          return a.order.compareTo(b.order);
        case _HubSort.courseOrder:
          return a.order.compareTo(b.order);
        case _HubSort.alphabetical:
          return a.wordKey.compareTo(b.wordKey);
      }
    });

    return matched;
  }

  Future<void> _launchFilteredDeck(List<VocabEntry> entries) async {
    if (entries.isEmpty) return;

    var selectedOrder = _sort == _HubSort.mostForgotten
        ? StudyOrder.mostForgotten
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
              page: '词本页',
              label: '筛选专刷底部抽屉',
              symbol: '_launchFilteredDeck',
              file: 'lib/pages/review_hub_page.dart',
              line: 243,
              child: SafeArea(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Text('筛选专刷', style: textTheme.titleLarge),
                          const Spacer(),
                          TonalPillBadge(
                            label: '${entries.length} 词',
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
                            value: StudyOrder.mostForgotten,
                            label: '错次↓',
                          ),
                          ExpressiveSegmentItem(
                            value: StudyOrder.shuffle,
                            label: '乱序',
                          ),
                          ExpressiveSegmentItem(
                            value: StudyOrder.original,
                            label: '列表序',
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
      final suffix = _minForgetCount > 0 ? ' ≥$_minForgetCount次' : '';
      String deckTitle = '${_category.label}$suffix';
      String? scopeKey;
      if (_category == _HubCategory.all && !_hasActiveFilters) {
        if (_browseLesson != null) {
          deckTitle = 'Lesson $_browseLesson';
          scopeKey = 'lesson:$_browseLesson';
        } else if (_browseUnit != null) {
          deckTitle = 'Unit $_browseUnit';
          scopeKey = 'unit:$_browseUnit';
        }
      }
      final startIdx = (selectedOrder == StudyOrder.original && scopeKey != null)
          ? widget.store.nextSequentialIndex(scopeKey, entries)
          : 0;
      unawaited(
        _pushFlashcardRoute(
          MaterialPageRoute<void>(
            builder: (_) => FlashcardPage(
              store: widget.store,
              tts: widget.tts,
              title: deckTitle,
              entries: entries,
              order: selectedOrder,
              requeueEnabled: requeue,
              reverseMode: reverse,
              initialIndex: startIdx,
              sequentialScopeKey: scopeKey,
            ),
          ),
        ),
      );
    }
  }

  Future<void> _showWordDetailSheet(VocabEntry entry) async {
    final ds = widget.store.dataset;
    final allLocations = ds?.entriesByWordKey[entry.wordKey] ?? [entry];
    widget.store.logInteraction(
      type: 'word_inspect',
      source: StudyTimeSource.reviewHub.wireName,
      sessionId: _reviewSessionId,
      scopeKey: _currentScopeKey(),
      entry: entry,
    );

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) {
        return ListenableBuilder(
          listenable: widget.store,
          builder: (ctx, _) {
            final progress = widget.store.progressFor(entry.wordKey);
            final scheme = Theme.of(ctx).colorScheme;
            final textTheme = Theme.of(ctx).textTheme;

            return UiInspectTag(
              page: '词本页',
              label: '单词详情底部抽屉',
              symbol: '_showWordDetailSheet',
              file: 'lib/pages/review_hub_page.dart',
              line: 359,
              child: SafeArea(
                child: SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(
                  20,
                  4,
                  20,
                  24 + MediaQuery.viewInsetsOf(ctx).bottom,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            entry.word,
                            style: textTheme.headlineMedium?.copyWith(
                              color: scheme.primary,
                            ),
                          ),
                        ),
                        IconButton.filledTonal(
                          onPressed: () {
                            widget.store.logInteraction(
                              type: 'tts_play',
                              source: StudyTimeSource.reviewHub.wireName,
                              sessionId: _reviewSessionId,
                              entry: entry,
                              meta: {
                                'accent': widget.store.settings.accent,
                                'rate': widget.store.settings.speechRate,
                              },
                            );
                            unawaited(
                              widget.tts.speak(
                                entry.word,
                                accent: widget.store.settings.accent,
                                rate: widget.store.settings.speechRate,
                              ),
                            );
                          },
                          icon: const Icon(Icons.volume_up_rounded),
                        ),
                        const SizedBox(width: 6),
                        IconButton.filledTonal(
                          onPressed: () {
                            HapticFeedback.selectionClick();
                            widget.store.toggleStar(
                              entry.wordKey,
                              source: StudyTimeSource.reviewHub.wireName,
                              sessionId: _reviewSessionId,
                              entry: entry,
                            );
                          },
                          icon: Icon(
                            progress.starred
                                ? Icons.star_rounded
                                : Icons.star_border_rounded,
                            color: progress.starred
                                ? const Color(0xFFE09F1F)
                                : scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final loc in allLocations)
                          TonalPillBadge(
                            label: loc.shortLocation,
                            compact: true,
                          ),
                        TonalPillBadge(
                          label: '不会 ×${progress.forgetCount}',
                          compact: true,
                          backgroundColor: progress.forgetCount > 0
                              ? scheme.errorContainer
                              : scheme.surfaceContainerHigh,
                          foregroundColor: progress.forgetCount > 0
                              ? scheme.onErrorContainer
                              : scheme.onSurfaceVariant,
                        ),
                        TonalPillBadge(
                          label: '认识 ×${progress.knowCount}',
                          compact: true,
                          backgroundColor: scheme.tertiaryContainer,
                          foregroundColor: scheme.onTertiaryContainer,
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    ExpressiveCard(
                      color: scheme.surfaceContainerLowest,
                      padding: const EdgeInsets.all(14),
                      child: MeaningFormattedText(
                        meaning: entry.meaning,
                        fontSize: 16,
                      ),
                    ),
                    if (entry.hasExample) ...[
                      const SizedBox(height: 10),
                      VocabExampleCard(
                        word: entry.word,
                        example: entry.example,
                        exampleZh: entry.exampleZh,
                        exampleSource: entry.exampleSource,
                        compact: true,
                        onSpeak: () {
                          widget.store.logInteraction(
                            type: 'tts_play',
                            source: StudyTimeSource.reviewHub.wireName,
                            sessionId: _reviewSessionId,
                            entry: entry,
                            meta: {
                              'accent': widget.store.settings.accent,
                              'rate': widget.store.settings.speechRate,
                              'target': 'example',
                            },
                          );
                          unawaited(
                            widget.tts.speak(
                              entry.example,
                              accent: widget.store.settings.accent,
                              rate: widget.store.settings.speechRate,
                            ),
                          );
                        },
                      ),
                    ],
                    if (entry.hasMnemonic) ...[
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: scheme.primaryContainer.withValues(alpha: 0.3),
                          borderRadius: BorderRadius.circular(ExpressiveRadii.lg),
                          border: Border.all(
                            color: scheme.primary.withValues(alpha: 0.16),
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(
                                  Icons.account_tree_rounded,
                                  size: 16,
                                  color: scheme.primary,
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  '词根 / 助记',
                                  style: textTheme.labelMedium?.copyWith(
                                    color: scheme.primary,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(
                              entry.mnemonic,
                              style: textTheme.bodyMedium?.copyWith(
                                color: scheme.onSurface,
                                height: 1.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 10),
                    ExpressiveCard(
                      color: scheme.surfaceContainerHigh.withValues(alpha: 0.6),
                      padding: const EdgeInsets.all(14),
                      onTap: () => unawaited(_editNoteDialog(ctx, entry)),
                      child: Row(
                        children: [
                          Icon(
                            Icons.edit_note_rounded,
                            color: scheme.primary,
                            size: 20,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              progress.note.isNotEmpty
                                  ? progress.note
                                  : '添加助记笔记',
                              style: textTheme.bodyMedium?.copyWith(
                                color: progress.note.isNotEmpty
                                    ? scheme.onSurface
                                    : scheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        if (progress.forgetCount > 0) ...[
                          Expanded(
                            child: FilledButton.tonal(
                              onPressed: () {
                                HapticFeedback.selectionClick();
                                widget.store.toggleMastered(
                                  entry.wordKey,
                                  source: StudyTimeSource.reviewHub.wireName,
                                  sessionId: _reviewSessionId,
                                  entry: entry,
                                );
                              },
                              child: Text(
                                progress.mastered ? '取消攻克' : '已攻克',
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          IconButton.outlined(
                            tooltip: '清零不会次数',
                            onPressed: () async {
                              final ok = await showDialog<bool>(
                                context: ctx,
                                builder: (dCtx) => AlertDialog(
                                  title: const Text('清零不会次数'),
                                  content: Text('重置「${entry.word}」的不会次数为 0？'),
                                  actions: [
                                    TextButton(
                                      onPressed: () =>
                                          Navigator.of(dCtx).pop(false),
                                      child: const Text('取消'),
                                    ),
                                    FilledButton(
                                      onPressed: () =>
                                          Navigator.of(dCtx).pop(true),
                                      child: const Text('清零'),
                                    ),
                                  ],
                                ),
                              );
                              if (ok == true) {
                                widget.store.resetWordForgetCount(
                                  entry.wordKey,
                                  source: StudyTimeSource.reviewHub.wireName,
                                  entry: entry,
                                );
                              }
                            },
                            icon: const Icon(Icons.restart_alt_rounded),
                          ),
                          const SizedBox(width: 8),
                        ],
                        Expanded(
                          child: FilledButton(
                            onPressed: () {
                              Navigator.of(ctx).pop();
                              unawaited(
                                _pushFlashcardRoute(
                                  MaterialPageRoute<void>(
                                    builder: (_) => FlashcardPage(
                                      store: widget.store,
                                      tts: widget.tts,
                                      title: entry.word,
                                      entries: [entry],
                                      order: StudyOrder.original,
                                      requeueEnabled: false,
                                    ),
                                  ),
                                ),
                              );
                            },
                            child: const Text('单卡复习'),
                          ),
                        ),
                      ],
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
  }

  Future<void> _editNoteDialog(BuildContext sheetCtx, VocabEntry entry) async {
    final current = widget.store.progressFor(entry.wordKey).note;
    final ctrl = TextEditingController(text: current);
    final res = await showDialog<String>(
      context: sheetCtx,
      builder: (dCtx) => UiInspectTag(
        page: '词本页',
        label: '编辑笔记弹窗',
        symbol: '_editNoteDialog',
        file: 'lib/pages/review_hub_page.dart',
        line: 612,
        child: AlertDialog(
          title: Text('笔记 · ${entry.word}'),
          content: TextField(
            controller: ctrl,
            autofocus: true,
            maxLines: 4,
            minLines: 2,
            decoration: const InputDecoration(hintText: '词根、联想或语境...'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dCtx).pop(),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dCtx).pop(ctrl.text),
              child: const Text('保存'),
            ),
          ],
        ),
      ),
    );
    ctrl.dispose();
    if (res != null) {
      widget.store.updateNote(
        entry.wordKey,
        res,
        source: StudyTimeSource.reviewHub.wireName,
        sessionId: _reviewSessionId,
        entry: entry,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.store,
      builder: (context, _) {
        final store = widget.store;
        final ds = store.dataset;
        final scheme = Theme.of(context).colorScheme;

        if (!store.initialized || ds == null) {
          return const Center(child: CircularProgressIndicator());
        }

        final entries = _computeFilteredEntries(store);
        final availableLessons = <LessonMeta>[];
        if (_selectedUnits.isNotEmpty) {
          final sortedUnits = _selectedUnits.toList()..sort();
          for (final u in sortedUnits) {
            final unitMeta = ds.unitById[u];
            if (unitMeta != null) {
              availableLessons.addAll(unitMeta.lessons);
            }
          }
        }

        final screenW = MediaQuery.sizeOf(context).width;
        final isWide = screenW >= 900;
        final hPad = isWide ? 28.0 : 16.0;
        final wordCols = screenW >= 1200 ? 2 : 1;
        final rowCount = (entries.length + wordCols - 1) ~/ wordCols;

        final categoryGroup = ExpressiveConnectedGroup<_HubCategory>(
          compact: true,
          items: const [
            ExpressiveSegmentItem(value: _HubCategory.errors, label: '错词'),
            ExpressiveSegmentItem(value: _HubCategory.starred, label: '收藏'),
            ExpressiveSegmentItem(value: _HubCategory.unmastered, label: '未掌握'),
            ExpressiveSegmentItem(value: _HubCategory.all, label: '全部'),
          ],
          selectedValue: _category,
          onChanged: (v) {
            if (_isListening) {
              _stopListening();
            }
            setState(() {
              _category = v;
              _hideMastered = v == _HubCategory.errors;
              _revealStageByWordKey.clear();
              _fabExpanded = false;
              if (v != _HubCategory.all) {
                _browseUnit = null;
                _browseLesson = null;
              }
            });
          },
        );

        final searchFilterRow = UiInspectTag(
          page: '词本页',
          label: '搜索框与筛选按钮栏',
          symbol: 'ReviewHubPage.build (searchFilterRow)',
          file: 'lib/pages/review_hub_page.dart',
          line: 697,
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _searchCtrl,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    hintText: '搜索单词、释义、助记或年份',
                    prefixIcon: const Icon(Icons.search_rounded, size: 20),
                    suffixIcon: _searchCtrl.text.isEmpty
                        ? null
                        : IconButton(
                            onPressed: () {
                              _searchCtrl.clear();
                              setState(() {});
                            },
                            icon: const Icon(Icons.close_rounded, size: 18),
                          ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              UiInspectTag(
                page: '词本页',
                label: '筛选面板展开按钮',
                symbol: 'ReviewHubPage.build (filterToggleBtn)',
                file: 'lib/pages/review_hub_page.dart',
                line: 719,
                child: Material(
                  color: _filtersExpanded || _hasActiveFilters
                      ? scheme.primaryContainer
                      : scheme.surfaceContainerHigh,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(18),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    customBorder: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(18),
                    ),
                    onTap: () =>
                        setState(() => _filtersExpanded = !_filtersExpanded),
                    child: SizedBox(
                      height: 48,
                      width: 48,
                      child: Icon(
                        _filtersExpanded
                            ? Icons.tune_rounded
                            : Icons.filter_list_rounded,
                        size: 21,
                        color: _filtersExpanded || _hasActiveFilters
                            ? scheme.onPrimaryContainer
                            : scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );

        return Stack(
          children: [
            CustomScrollView(
              slivers: [
                SliverToBoxAdapter(child: SizedBox(height: isWide ? 78 : 70)),
                SliverToBoxAdapter(
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 1440),
                      child: Padding(
                        padding: EdgeInsets.symmetric(horizontal: hPad),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (isWide)
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.center,
                                children: [
                                  Expanded(flex: 5, child: categoryGroup),
                                  const SizedBox(width: 14),
                                  Expanded(flex: 6, child: searchFilterRow),
                                ],
                              )
                            else ...[
                              categoryGroup,
                              const SizedBox(height: 10),
                              searchFilterRow,
                            ],
                            const SizedBox(height: 10),
                            if (!_showAllCourseBrowser)
                              _buildQuickForgetRow(context),
                            if (_category == _HubCategory.all &&
                                (_browseUnit != null || _browseLesson != null)) ...[
                              const SizedBox(height: 10),
                              _buildBrowseScopeBar(context, ds, entries),
                            ],
                            ExpressiveAccordionReveal(
                              expanded: _filtersExpanded,
                              child: Padding(
                                padding: const EdgeInsets.only(top: 10),
                                child: _buildFilterDeck(
                                  context,
                                  ds,
                                  availableLessons,
                                ),
                              ),
                            ),
                            if (!_showAllCourseBrowser) ...[
                              const SizedBox(height: 10),
                              Row(
                                children: [
                                  Text(
                                    '${entries.length} 词',
                                    style: Theme.of(context)
                                        .textTheme
                                        .labelMedium
                                        ?.copyWith(
                                          color: scheme.onSurfaceVariant,
                                        ),
                                  ),
                                  const Spacer(),
                                  if (_hasActiveFilters)
                                    TextButton(
                                      style: TextButton.styleFrom(
                                        visualDensity: VisualDensity.compact,
                                      ),
                                      onPressed: _resetFilters,
                                      child: const Text('重置'),
                                    ),
                                ],
                              ),
                              const SizedBox(height: 6),
                            ] else
                              const SizedBox(height: 12),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                if (_showAllCourseBrowser)
                  SliverPadding(
                    padding: EdgeInsets.fromLTRB(hPad, 0, hPad, 96),
                    sliver: SliverToBoxAdapter(
                      child: Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 1440),
                          child: _buildAllCourseUnitsBrowser(
                            context,
                            store,
                            ds,
                            twoColUnits: screenW >= 1080,
                          ),
                        ),
                      ),
                    ),
                  )
                else if (entries.isEmpty)
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.inbox_rounded,
                              size: 40,
                              color: scheme.onSurfaceVariant.withValues(
                                alpha: 0.6,
                              ),
                            ),
                            const SizedBox(height: 10),
                            Text(
                              '暂无匹配词汇',
                              style: Theme.of(context)
                                  .textTheme
                                  .titleSmall
                                  ?.copyWith(color: scheme.onSurfaceVariant),
                            ),
                            if (_hasActiveFilters) ...[
                              const SizedBox(height: 12),
                              FilledButton.tonal(
                                onPressed: _resetFilters,
                                child: const Text('重置筛选'),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  )
                else
                  SliverPadding(
                    padding: EdgeInsets.fromLTRB(hPad, 0, hPad, 96),
                    sliver: SliverList.builder(
                      itemCount: rowCount,
                      itemBuilder: (context, rowIndex) {
                        final start = rowIndex * wordCols;
                        final isFirstRow = rowIndex == 0;
                        final isLastRow = rowIndex == rowCount - 1;
                        return Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 1440),
                            child: Material(
                              color: scheme.surfaceContainerLow,
                              borderRadius: BorderRadius.vertical(
                                top: isFirstRow
                                    ? const Radius.circular(ExpressiveRadii.lg)
                                    : Radius.zero,
                                bottom: isLastRow
                                    ? const Radius.circular(ExpressiveRadii.lg)
                                    : Radius.zero,
                              ),
                              clipBehavior: Clip.antiAlias,
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (wordCols == 1)
                                    Builder(
                                      builder: (context) {
                                        final entry = entries[start];
                                        final progress =
                                            store.progressFor(entry.wordKey);
                                        final revealStage =
                                            _effectiveRevealStage(entry.wordKey);
                                        final isPlaying =
                                            _currentListeningEntry?.id ==
                                                entry.id;
                                        return _buildWordRow(
                                          context,
                                          entry,
                                          progress,
                                          revealStage,
                                          isPlaying: isPlaying,
                                        );
                                      },
                                    )
                                  else
                                    IntrinsicHeight(
                                      child: Row(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.stretch,
                                        children: [
                                          for (var c = 0; c < wordCols; c++) ...[
                                            if (c > 0)
                                              VerticalDivider(
                                                width: 1,
                                                thickness: 1,
                                                color: scheme.outlineVariant
                                                    .withValues(alpha: 0.35),
                                              ),
                                            Expanded(
                                              child: (start + c < entries.length)
                                                  ? Builder(
                                                      builder: (context) {
                                                        final entry =
                                                            entries[start + c];
                                                        final progress =
                                                            store.progressFor(
                                                          entry.wordKey,
                                                        );
                                                        final revealStage =
                                                            _effectiveRevealStage(
                                                          entry.wordKey,
                                                        );
                                                        final isPlaying =
                                                            _currentListeningEntry
                                                                    ?.id ==
                                                                entry.id;
                                                        return _buildWordRow(
                                                          context,
                                                          entry,
                                                          progress,
                                                          revealStage,
                                                          isPlaying: isPlaying,
                                                        );
                                                      },
                                                    )
                                                  : const SizedBox.shrink(),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                  if (!isLastRow)
                                    Divider(
                                      height: 1,
                                      thickness: 1,
                                      indent: 14,
                                      endIndent: 14,
                                      color: scheme.outlineVariant
                                          .withValues(alpha: 0.35),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
              ],
            ),
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: StickyBlurredPageHeader(
                title: '词本',
                trailing: [
                  UiInspectTag(
                    page: '词本页',
                    label: '释义遮罩开关药丸',
                    symbol: 'ReviewHubPage.build (maskMeaningsPill)',
                    file: 'lib/pages/review_hub_page.dart',
                    line: 1001,
                    layer: 10,
                    child: Material(
                      color: _maskMode == _MaskMode.off
                          ? scheme.surfaceContainerHigh
                          : (_maskMode == _MaskMode.all
                                ? scheme.primaryContainer
                                : scheme.tertiaryContainer),
                      shape: const StadiumBorder(),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        customBorder: const StadiumBorder(),
                        onTap: () {
                          HapticFeedback.selectionClick();
                          setState(() {
                            _maskMode = switch (_maskMode) {
                              _MaskMode.off => _MaskMode.all,
                              _MaskMode.all => _MaskMode.meaningOnly,
                              _MaskMode.meaningOnly => _MaskMode.off,
                            };
                            _revealStageByWordKey.clear();
                          });
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 7,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                _maskMode == _MaskMode.off
                                    ? Icons.visibility_outlined
                                    : (_maskMode == _MaskMode.all
                                          ? Icons.visibility_off_rounded
                                          : Icons.lightbulb_outline_rounded),
                                size: 16,
                                color: _maskMode == _MaskMode.off
                                    ? scheme.onSurfaceVariant
                                    : (_maskMode == _MaskMode.all
                                          ? scheme.onPrimaryContainer
                                          : scheme.onTertiaryContainer),
                              ),
                              const SizedBox(width: 5),
                              Text(
                                _maskMode.label,
                                style: Theme.of(context)
                                    .textTheme
                                    .labelSmall
                                    ?.copyWith(
                                      color: _maskMode == _MaskMode.off
                                          ? scheme.onSurfaceVariant
                                          : (_maskMode == _MaskMode.all
                                                ? scheme.onPrimaryContainer
                                                : scheme.onTertiaryContainer),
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
              ),
            ),
            if (_isListening && _currentListeningEntry != null)
              Positioned(
                left: 16,
                right: (!_showAllCourseBrowser && entries.isNotEmpty) ? 84 : 16,
                bottom: 16,
                child: Align(
                  alignment: Alignment.bottomLeft,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 440),
                    child: _buildListeningPlayerBar(
                      context,
                      _currentListeningEntry!,
                      store.settings.listenRate,
                    ),
                  ),
                ),
              ),
            if (!_showAllCourseBrowser && entries.isNotEmpty)
              ExpressiveFabMenu(
                expanded: _fabExpanded,
                onExpandedChanged: (v) => setState(() => _fabExpanded = v),
                actions: [
                  ExpressiveFabMenuAction(
                    label: _isListening ? '停止听词' : '听词 (${entries.length})',
                    icon: _isListening
                        ? Icons.stop_rounded
                        : Icons.headphones_rounded,
                    onTap: () {
                      if (_isListening) {
                        _stopListening();
                      } else {
                        _startListening(entries);
                      }
                    },
                  ),
                  ExpressiveFabMenuAction(
                    label: '开刷 (${entries.length})',
                    icon: Icons.play_arrow_rounded,
                    onTap: () {
                      if (_isListening) {
                        _stopListening();
                      }
                      unawaited(_launchFilteredDeck(entries));
                    },
                  ),
                ],
              ),
          ],
        );
      },
    );
  }

  Widget _buildQuickForgetRow(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    const thresholds = [
      (0, '不限'),
      (1, '≥1'),
      (2, '≥2'),
      (3, '≥3'),
      (5, '≥5'),
    ];
    // Strict single horizontal row — equal distribution on mobile, never wraps!
    return UiInspectTag(
      page: '词本页',
      label: '快捷错次筛选行',
      symbol: '_buildQuickForgetRow',
      file: 'lib/pages/review_hub_page.dart',
      line: 1098,
      child: Row(
        children: [
          for (var i = 0; i < thresholds.length; i++) ...[
            if (i > 0) const SizedBox(width: 6),
            Expanded(
              child: _CompactTogglePill(
                label: thresholds[i].$2,
                selected: _minForgetCount == thresholds[i].$1,
                selectedBg: thresholds[i].$1 == 0
                    ? scheme.primaryContainer
                    : scheme.errorContainer,
                selectedFg: thresholds[i].$1 == 0
                    ? scheme.onPrimaryContainer
                    : scheme.onErrorContainer,
                onTap: () {
                  HapticFeedback.selectionClick();
                  setState(() => _minForgetCount = thresholds[i].$1);
                },
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildFilterDeck(
    BuildContext context,
    VocabDataset ds,
    List<LessonMeta> availableLessons,
  ) {
    final textTheme = Theme.of(context).textTheme;

    return UiInspectTag(
      page: '词本页',
      label: '高级筛选面板',
      symbol: '_buildFilterDeck',
      file: 'lib/pages/review_hub_page.dart',
      line: 1133,
      child: ExpressiveCard(
        padding: const EdgeInsets.all(16),
        child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ExpressiveSliderBlock(
            label: '不会阈值',
            valueBadge: _minForgetCount == 0 ? '不限' : '≥ $_minForgetCount 次',
            value: _minForgetCount.toDouble(),
            min: 0,
            max: 10,
            divisions: 10,
            floatingLabelBuilder: (v) {
              final r = v.round();
              return r == 0 ? '不限' : '≥ $r 次';
            },
            onChanged: (v) => setState(() => _minForgetCount = v.round()),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Text('单元', style: textTheme.labelLarge),
              const Spacer(),
              if (_selectedUnits.isNotEmpty)
                TextButton(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                  ),
                  onPressed: () {
                    setState(() {
                      _selectedUnits.clear();
                      _selectedLessons.clear();
                    });
                  },
                  child: const Text('全部'),
                ),
            ],
          ),
          const SizedBox(height: 6),
          LayoutBuilder(
            builder: (context, constraints) {
              final maxW = constraints.maxWidth;
              final unitCols = maxW >= 680 ? 10 : 5;
              final lessonCols = maxW >= 720 ? 8 : (maxW >= 480 ? 6 : 4);
              final wideControls = maxW >= 680;

              final flagsRow = Row(
                children: [
                  Expanded(
                    child: _CompactTogglePill(
                      label: '仅收藏',
                      selected: _onlyStarred,
                      onTap: () => setState(() => _onlyStarred = !_onlyStarred),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: _CompactTogglePill(
                      label: '隐藏攻克',
                      selected: _hideMastered,
                      onTap: () =>
                          setState(() => _hideMastered = !_hideMastered),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: _CompactTogglePill(
                      label: '有笔记',
                      selected: _onlyWithNote,
                      onTap: () =>
                          setState(() => _onlyWithNote = !_onlyWithNote),
                    ),
                  ),
                ],
              );

              final sortGroup = ExpressiveConnectedGroup<_HubSort>(
                compact: true,
                height: 34,
                items: const [
                  ExpressiveSegmentItem(
                    value: _HubSort.mostForgotten,
                    label: '错次↓',
                  ),
                  ExpressiveSegmentItem(
                    value: _HubSort.recentForgot,
                    label: '最近↓',
                  ),
                  ExpressiveSegmentItem(
                    value: _HubSort.courseOrder,
                    label: '课序',
                  ),
                  ExpressiveSegmentItem(
                    value: _HubSort.alphabetical,
                    label: 'A-Z',
                  ),
                ],
                selectedValue: _sort,
                onChanged: (s) => setState(() => _sort = s),
              );

              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  GridView.builder(
                    itemCount: ds.units.length,
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: unitCols,
                      mainAxisSpacing: 6,
                      crossAxisSpacing: 6,
                      mainAxisExtent: 34,
                    ),
                    itemBuilder: (context, idx) {
                      final unit = ds.units[idx];
                      return _CompactTogglePill(
                        label: 'U${unit.unit}',
                        selected: _selectedUnits.contains(unit.unit),
                        onTap: () {
                          HapticFeedback.selectionClick();
                          setState(() {
                            if (!_selectedUnits.add(unit.unit)) {
                              _selectedUnits.remove(unit.unit);
                              for (final l in unit.lessons) {
                                _selectedLessons.remove(l.lesson);
                              }
                            }
                          });
                        },
                      );
                    },
                  ),
                  if (availableLessons.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    GridView.builder(
                      itemCount: availableLessons.length,
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: lessonCols,
                        mainAxisSpacing: 6,
                        crossAxisSpacing: 6,
                        mainAxisExtent: 32,
                      ),
                      itemBuilder: (context, idx) {
                        final lesson = availableLessons[idx];
                        return _CompactTogglePill(
                          label: 'L${lesson.lesson}',
                          selected: _selectedLessons.contains(lesson.lesson),
                          onTap: () {
                            HapticFeedback.selectionClick();
                            setState(() {
                              if (!_selectedLessons.add(lesson.lesson)) {
                                _selectedLessons.remove(lesson.lesson);
                              }
                            });
                          },
                        );
                      },
                    ),
                  ],
                  const SizedBox(height: 12),
                  if (wideControls)
                    Row(
                      children: [
                        Expanded(flex: 3, child: flagsRow),
                        const SizedBox(width: 12),
                        Expanded(flex: 4, child: sortGroup),
                      ],
                    )
                  else ...[
                    flagsRow,
                    const SizedBox(height: 10),
                    sortGroup,
                  ],
                ],
              );
            },
          ),
        ],
      ),
      ),
    );
  }

  Widget _buildBrowseScopeBar(
    BuildContext context,
    VocabDataset ds,
    List<VocabEntry> entries,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final String scopeTitle;
    final String? scopeKey;
    if (_browseLesson != null) {
      final u = ds.unitForLesson[_browseLesson!];
      scopeTitle = u != null ? 'Unit $u · Lesson $_browseLesson' : 'Lesson $_browseLesson';
      scopeKey = 'lesson:$_browseLesson';
    } else {
      scopeTitle = _minForgetCount > 0
          ? 'Unit $_browseUnit · 错词'
          : 'Unit $_browseUnit · 整单元';
      scopeKey = 'unit:$_browseUnit';
    }

    return UiInspectTag(
      page: '词本页',
      label: '浏览范围面包屑条',
      symbol: '_buildBrowseScopeBar',
      file: 'lib/pages/review_hub_page.dart',
      line: 1289,
      child: ExpressiveCard(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        color: scheme.primaryContainer.withValues(alpha: 0.42),
        borderRadius: ExpressiveRadii.md,
        child: Row(
        children: [
          Material(
            color: scheme.surfaceContainerLowest,
            shape: const StadiumBorder(),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              customBorder: const StadiumBorder(),
              onTap: () {
                HapticFeedback.selectionClick();
                if (_isListening) {
                  _stopListening();
                }
                setState(() {
                  _browseLesson = null;
                  _browseUnit = null;
                  _minForgetCount = 0;
                  _fabExpanded = false;
                  _revealStageByWordKey.clear();
                });
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.arrow_back_rounded,
                      size: 16,
                      color: scheme.onSurface,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      '目录',
                      style: textTheme.labelMedium?.copyWith(
                        color: scheme.onSurface,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              scopeTitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: textTheme.titleSmall?.copyWith(
                color: scheme.onPrimaryContainer,
              ),
            ),
          ),
          if (entries.isNotEmpty) ...[
            const SizedBox(width: 6),
            Material(
              color: scheme.primary,
              shape: const StadiumBorder(),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                customBorder: const StadiumBorder(),
                onTap: () {
                  HapticFeedback.selectionClick();
                  _openScopeFlashcards(
                    title: _browseLesson != null
                        ? 'Lesson $_browseLesson'
                        : 'Unit $_browseUnit',
                    entries: entries,
                    order: StudyOrder.original,
                    sequentialScopeKey: !_hasActiveFilters ? scopeKey : null,
                  );
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 11,
                    vertical: 6,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.play_arrow_rounded,
                        size: 16,
                        color: scheme.onPrimary,
                      ),
                      const SizedBox(width: 3),
                      Text(
                        '顺序背',
                        style: textTheme.labelSmall?.copyWith(
                          color: scheme.onPrimary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(width: 6),
            Material(
              color: scheme.surfaceContainerLowest,
              shape: const StadiumBorder(),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                customBorder: const StadiumBorder(),
                onTap: () {
                  HapticFeedback.selectionClick();
                  _openScopeFlashcards(
                    title: _browseLesson != null
                        ? 'Lesson $_browseLesson · 乱序'
                        : 'Unit $_browseUnit · 乱序',
                    entries: entries,
                    order: StudyOrder.shuffle,
                  );
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.shuffle_rounded,
                        size: 14,
                        color: scheme.onSurface,
                      ),
                      const SizedBox(width: 3),
                      Text(
                        '乱序',
                        style: textTheme.labelSmall?.copyWith(
                          color: scheme.onSurface,
                          fontWeight: FontWeight.w600,
                        ),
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
    );
  }

  Widget _buildAllCourseUnitsBrowser(
    BuildContext context,
    VocabStore store,
    VocabDataset ds, {
    required bool twoColUnits,
  }) {
    if (twoColUnits) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < ds.units.length; i += 2) ...[
                  _buildAllUnitCard(context, store, ds.units[i]),
                  const SizedBox(height: 12),
                ],
              ],
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 1; i < ds.units.length; i += 2) ...[
                  _buildAllUnitCard(context, store, ds.units[i]),
                  const SizedBox(height: 12),
                ],
              ],
            ),
          ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final unit in ds.units) ...[
          _buildAllUnitCard(context, store, unit),
          const SizedBox(height: 10),
        ],
      ],
    );
  }

  Widget _buildAllUnitCard(
    BuildContext context,
    VocabStore store,
    UnitMeta unit,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final summary = store.unitProgress(unit.unit);
    final expanded = _expandedAllUnits.contains(unit.unit);

    final lessonNumbers = unit.lessons.map((l) => l.lesson).toList();
    final lessonRange = lessonNumbers.isEmpty
        ? ''
        : 'L${lessonNumbers.first}–L${lessonNumbers.last}';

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
      page: '词本页',
      label: '全部词库单元卡 (${unit.title})',
      symbol: '_buildAllUnitCard',
      file: 'lib/pages/review_hub_page.dart',
      line: 1505,
      child: Material(
        color: scheme.surfaceContainerLow,
        shape: cardShape,
        clipBehavior: Clip.antiAlias,
        child: Column(
        children: [
          InkWell(
            customBorder: headerShape,
            onTap: () {
              HapticFeedback.selectionClick();
              setState(() {
                if (!_expandedAllUnits.add(unit.unit)) {
                  _expandedAllUnits.remove(unit.unit);
                }
              });
            },
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 10, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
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
                                if (summary.activeErrorUnique > 0) ...[
                                  const SizedBox(width: 6),
                                  Material(
                                    color: scheme.errorContainer,
                                    shape: const StadiumBorder(),
                                    clipBehavior: Clip.antiAlias,
                                    child: InkWell(
                                      customBorder: const StadiumBorder(),
                                      onTap: () {
                                        HapticFeedback.selectionClick();
                                        setState(() {
                                          _browseUnit = unit.unit;
                                          _browseLesson = null;
                                          _minForgetCount = 1;
                                          _hideMastered = true;
                                          _revealStageByWordKey.clear();
                                        });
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
                                              '错 ${summary.activeErrorUnique}',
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
                                ],
                              ],
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '$lessonRange · ${summary.cleanKnownUnique}/${summary.totalUnique}',
                              style: textTheme.bodySmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Material(
                        color: scheme.secondaryContainer,
                        shape: const StadiumBorder(),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          customBorder: const StadiumBorder(),
                          onTap: () {
                            HapticFeedback.selectionClick();
                            setState(() {
                              _browseUnit = unit.unit;
                              _browseLesson = null;
                              _minForgetCount = 0;
                              _revealStageByWordKey.clear();
                            });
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
                      const SizedBox(width: 2),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        onPressed: () {
                          setState(() {
                            if (!_expandedAllUnits.add(unit.unit)) {
                              _expandedAllUnits.remove(unit.unit);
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
                    value: summary.masteryRatio,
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
                          _buildAllLessonTile(context, store, unit, unit.lessons[i]),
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
                          child: _buildAllLessonTile(context, store, unit, lesson),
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
    );
  }

  Widget _buildAllLessonTile(
    BuildContext context,
    VocabStore store,
    UnitMeta unit,
    LessonMeta lesson,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final summary = store.lessonProgress(lesson.lesson);
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(ExpressiveRadii.md),
    );

    void openLessonWordList() {
      HapticFeedback.selectionClick();
      setState(() {
        _browseUnit = unit.unit;
        _browseLesson = lesson.lesson;
        _minForgetCount = 0;
        _revealStageByWordKey.clear();
      });
    }

    return UiInspectTag(
      page: '词本页',
      label: '全部词库课时卡 (${lesson.title})',
      symbol: '_buildAllLessonTile',
      file: 'lib/pages/review_hub_page.dart',
      line: 1735,
      child: Material(
        color: scheme.surfaceContainerLowest,
        shape: shape,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
        customBorder: shape,
        onTap: openLessonWordList,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(lesson.title, style: textTheme.titleSmall),
                  const SizedBox(width: 6),
                  Text(
                    '${summary.cleanKnownUnique}/${lesson.count}',
                    style: textTheme.labelSmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  const Spacer(),
                  Material(
                    color: scheme.primaryContainer,
                    shape: const StadiumBorder(),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      customBorder: const StadiumBorder(),
                      onTap: openLessonWordList,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.list_alt_rounded,
                              size: 15,
                              color: scheme.onPrimaryContainer,
                            ),
                            const SizedBox(width: 3),
                            Text(
                              '词表',
                              style: textTheme.labelSmall?.copyWith(
                                color: scheme.onPrimaryContainer,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 18,
                    color: scheme.onSurfaceVariant,
                  ),
                ],
              ),
              const SizedBox(height: 8),
              M3WavyLinearProgressIndicator(
                value: summary.masteryRatio,
                height: 7,
                strokeWidth: 2.5,
                animate: false,
              ),
            ],
          ),
        ),
      ),
      ),
    );
  }

  Widget _buildListeningPlayerBar(
    BuildContext context,
    VocabEntry entry,
    double listenRate,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final phaseLabel = _isListenPaused
        ? '暂停'
        : (_listenPhase == 'zh' ? '中' : '英');

    return UiInspectTag(
      page: '词本页',
      label: '听词悬浮播放条',
      symbol: '_buildListeningPlayerBar',
      file: 'lib/pages/review_hub_page.dart',
      line: 2431,
      layer: 20,
      child: Material(
        color: scheme.secondaryContainer,
        elevation: 2,
        shadowColor: Colors.black.withValues(alpha: 0.16),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
        ),
        clipBehavior: Clip.antiAlias,
        child: SizedBox(
          height: 58,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 0, 6, 0),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: _isListenPaused
                        ? scheme.surfaceContainerHighest
                        : (_listenPhase == 'zh'
                              ? scheme.tertiaryContainer
                              : scheme.primary),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    phaseLabel,
                    style: textTheme.labelSmall?.copyWith(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: _isListenPaused
                          ? scheme.onSurfaceVariant
                          : (_listenPhase == 'zh'
                                ? scheme.onTertiaryContainer
                                : scheme.onPrimary),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        entry.word,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: scheme.onSecondaryContainer,
                        ),
                      ),
                      Text(
                        '${_listenIndex + 1}/${_listenQueue.length} · ${listenRate.toStringAsFixed(1)}×',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.labelSmall?.copyWith(
                          fontSize: 10.5,
                          color: scheme.onSecondaryContainer.withValues(
                            alpha: 0.78,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                SizedBox(
                  width: 32,
                  height: 36,
                  child: IconButton(
                    tooltip: '上一个',
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(),
                    onPressed:
                        _listenIndex > 0 ? () => _stepListening(-1) : null,
                    icon: Icon(
                      Icons.skip_previous_rounded,
                      size: 20,
                      color: _listenIndex > 0
                          ? scheme.onSecondaryContainer
                          : scheme.onSecondaryContainer.withValues(alpha: 0.35),
                    ),
                  ),
                ),
                Material(
                  color: scheme.primary,
                  shape: const CircleBorder(),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: () {
                      if (_isListenPaused) {
                        _resumeListening();
                      } else {
                        _pauseListening();
                      }
                    },
                    child: SizedBox(
                      width: 34,
                      height: 34,
                      child: Icon(
                        _isListenPaused
                            ? Icons.play_arrow_rounded
                            : Icons.pause_rounded,
                        size: 20,
                        color: scheme.onPrimary,
                      ),
                    ),
                  ),
                ),
                SizedBox(
                  width: 32,
                  height: 36,
                  child: IconButton(
                    tooltip: '下一个',
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(),
                    onPressed: _listenIndex + 1 < _listenQueue.length
                        ? () => _stepListening(1)
                        : null,
                    icon: Icon(
                      Icons.skip_next_rounded,
                      size: 20,
                      color: _listenIndex + 1 < _listenQueue.length
                          ? scheme.onSecondaryContainer
                          : scheme.onSecondaryContainer.withValues(alpha: 0.35),
                    ),
                  ),
                ),
                SizedBox(
                  width: 30,
                  height: 36,
                  child: IconButton(
                    tooltip: '停止听词',
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(),
                    onPressed: _stopListening,
                    icon: Icon(
                      Icons.close_rounded,
                      size: 18,
                      color: scheme.onSecondaryContainer.withValues(alpha: 0.8),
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

  Widget _buildWordRow(
    BuildContext context,
    VocabEntry entry,
    WordProgress progress,
    int revealStage, {
    bool isPlaying = false,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final showLocationBadge = _browseLesson == null;

    final String auxText;
    final bool auxIsPersonalNote;
    if (entry.hasMnemonic && progress.note.isNotEmpty) {
      auxText = '${entry.mnemonic} · 笔记：${progress.note}';
      auxIsPersonalNote = false;
    } else if (entry.hasMnemonic) {
      auxText = entry.mnemonic;
      auxIsPersonalNote = false;
    } else if (progress.note.isNotEmpty) {
      auxText = progress.note;
      auxIsPersonalNote = true;
    } else {
      auxText = '';
      auxIsPersonalNote = false;
    }

    final hasAux = auxText.isNotEmpty;
    final isMeaningMasked = revealStage < 2;
    final isAuxMasked = revealStage < 1;

    return UiInspectTag(
      page: '词本页',
      label: '词条列表行',
      symbol: '_buildWordRow',
      file: 'lib/pages/review_hub_page.dart',
      line: 1845,
      child: ColoredBox(
        key: isPlaying ? _playingRowKey : null,
        color: isPlaying
            ? scheme.primaryContainer.withValues(alpha: 0.42)
            : Colors.transparent,
        child: InkWell(
          onTap: () {
            if (_maskMode != _MaskMode.off) {
              final int nextStage;
              if (_maskMode == _MaskMode.all) {
                if (revealStage == 0) {
                  // Layer 1: show mnemonic first (if present), otherwise jump straight to translation.
                  nextStage = hasAux ? 1 : 2;
                } else if (revealStage == 1) {
                  // Layer 2: reveal translation as well.
                  nextStage = 2;
                } else {
                  nextStage = 0;
                }
              } else {
                // meaningOnly: mnemonic is already visible (stage 1), toggle translation (stage 2).
                nextStage = revealStage >= 2 ? 1 : 2;
              }
              setState(() {
                _revealStageByWordKey[entry.wordKey] = nextStage;
              });
              widget.store.logInteraction(
                type: 'meaning_reveal',
                source: StudyTimeSource.reviewHub.wireName,
                sessionId: _reviewSessionId,
                scopeKey: _currentScopeKey(),
                entry: entry,
                meta: {
                  'maskMode': _maskMode.name,
                  'stage': nextStage,
                  'mnemonicVisible': nextStage >= 1,
                  'meaningVisible': nextStage >= 2,
                },
              );
            } else if (_isListening) {
              final idx = _listenQueue.indexWhere((e) => e.id == entry.id);
              if (idx >= 0) {
                _jumpListeningToIndex(idx);
              } else {
                _speakEntry(entry);
              }
            } else {
              _speakEntry(entry);
            }
          },
          onLongPress: () => unawaited(_showWordDetailSheet(entry)),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 7, 6, 7),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.baseline,
                        textBaseline: TextBaseline.alphabetic,
                        children: [
                          Text(
                            entry.word,
                            style: textTheme.titleSmall?.copyWith(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w700,
                              color: isPlaying
                                  ? scheme.primary
                                  : scheme.onSurface,
                            ),
                          ),
                      if (progress.forgetCount > 0) ...[
                        const SizedBox(width: 5),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 5,
                            vertical: 1,
                          ),
                          decoration: BoxDecoration(
                            color: progress.mastered
                                ? scheme.tertiaryContainer
                                : scheme.errorContainer,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            progress.mastered
                                ? '✓${progress.forgetCount}'
                                : '×${progress.forgetCount}',
                            style: textTheme.labelSmall?.copyWith(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              color: progress.mastered
                                  ? scheme.onTertiaryContainer
                                  : scheme.onErrorContainer,
                            ),
                          ),
                        ),
                      ],
                      if (showLocationBadge) ...[
                        const SizedBox(width: 5),
                        Text(
                          entry.shortLocation,
                          style: textTheme.labelSmall?.copyWith(
                            fontSize: 10.5,
                            color: scheme.onSurfaceVariant.withValues(
                              alpha: 0.72,
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(width: 8),
                      Expanded(
                        child: isMeaningMasked
                            ? Align(
                                alignment: Alignment.centerLeft,
                                child: Container(
                                  height: 16,
                                  width: 84,
                                  decoration: BoxDecoration(
                                    color: scheme.surfaceContainerHighest,
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                ),
                              )
                            : Text(
                                entry.meaning,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: textTheme.bodySmall?.copyWith(
                                  fontSize: 13,
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                      ),
                    ],
                  ),
                  if (hasAux) ...[
                    const SizedBox(height: 2),
                    if (isAuxMasked)
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Container(
                          height: 12,
                          width: 112,
                          margin: const EdgeInsets.symmetric(vertical: 1.5),
                          decoration: BoxDecoration(
                            color: scheme.primaryContainer.withValues(
                              alpha: 0.45,
                            ),
                            borderRadius: BorderRadius.circular(5),
                          ),
                        ),
                      )
                    else
                      Text(
                        auxIsPersonalNote ? '笔记：$auxText' : auxText,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.bodySmall?.copyWith(
                          fontSize: 11.5,
                          height: 1.3,
                          color: auxIsPersonalNote
                              ? scheme.tertiary
                              : scheme.primary.withValues(alpha: 0.85),
                        ),
                      ),
                  ],
                ],
              ),
            ),
            SizedBox(
              width: 32,
              height: 32,
              child: IconButton(
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(),
                onPressed: () {
                  if (_isListening) {
                    final idx = _listenQueue.indexWhere((e) => e.id == entry.id);
                    if (idx >= 0) {
                      _jumpListeningToIndex(idx);
                      return;
                    }
                  }
                  _speakEntry(entry);
                },
                icon: Icon(
                  isPlaying
                      ? (_isListenPaused
                            ? Icons.pause_circle_outline_rounded
                            : Icons.graphic_eq_rounded)
                      : Icons.volume_up_rounded,
                  size: 17,
                  color: scheme.primary,
                ),
              ),
            ),
            SizedBox(
              width: 32,
              height: 32,
              child: IconButton(
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(),
                onPressed: () {
                  HapticFeedback.selectionClick();
                  widget.store.toggleStar(
                    entry.wordKey,
                    source: StudyTimeSource.reviewHub.wireName,
                    sessionId: _reviewSessionId,
                    entry: entry,
                  );
                },
                icon: Icon(
                  progress.starred
                      ? Icons.star_rounded
                      : Icons.star_border_rounded,
                  size: 18,
                  color: progress.starred
                      ? const Color(0xFFE09F1F)
                      : scheme.onSurfaceVariant.withValues(alpha: 0.7),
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

class _CompactTogglePill extends StatelessWidget {
  const _CompactTogglePill({
    required this.label,
    required this.selected,
    required this.onTap,
    this.selectedBg,
    this.selectedFg,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final Color? selectedBg;
  final Color? selectedFg;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final bg = selected
        ? (selectedBg ?? scheme.primaryContainer)
        : scheme.surfaceContainerHigh;
    final fg = selected
        ? (selectedFg ?? scheme.onPrimaryContainer)
        : scheme.onSurfaceVariant;

    return UiInspectTag(
      page: '词本页',
      label: '紧凑切换药丸 ($label)',
      symbol: '_CompactTogglePill',
      file: 'lib/pages/review_hub_page.dart',
      line: 2039,
      child: Material(
        color: bg,
        shape: const StadiumBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: SizedBox(
            height: 34,
            child: Center(
              child: Text(
                label,
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  fontSize: 12,
                  color: fg,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
