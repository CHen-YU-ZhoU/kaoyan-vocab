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

class FlashcardPage extends StatefulWidget {
  const FlashcardPage({
    super.key,
    required this.store,
    required this.tts,
    required this.title,
    required this.entries,
    this.order = StudyOrder.original,
    this.requeueEnabled = true,
    this.reverseMode = false,
    this.initialIndex = 0,
    this.initialKnown = 0,
    this.initialForgot = 0,
    this.resumeExistingQueue = false,
    this.sequentialScopeKey,
  });

  final VocabStore store;
  final TtsService tts;
  final String title;
  final List<VocabEntry> entries;
  final StudyOrder order;
  final bool requeueEnabled;
  final bool reverseMode;
  final int initialIndex;
  final int initialKnown;
  final int initialForgot;
  final bool resumeExistingQueue;
  final String? sequentialScopeKey;

  @override
  State<FlashcardPage> createState() => _FlashcardPageState();
}

class _SessionUndoStep {
  const _SessionUndoStep({
    required this.storeRecord,
    required this.previousIndex,
    required this.previousQueue,
    required this.previousKnown,
    required this.previousForgot,
    required this.previousForgottenIds,
    required this.previousSeenWordKeys,
    required this.previousSeenEntryIds,
  });

  final UndoRecord storeRecord;
  final int previousIndex;
  final List<VocabEntry> previousQueue;
  final int previousKnown;
  final int previousForgot;
  final Set<String> previousForgottenIds;
  final Set<String> previousSeenWordKeys;
  final Set<String> previousSeenEntryIds;
}

class _FlashcardPageState extends State<FlashcardPage>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  late String _sessionTitle;
  late List<VocabEntry> _queue;
  late int _currentIndex;
  late int _knownInSession;
  late int _forgotInSession;
  late bool _requeueEnabled;
  late bool _reverseMode;
  late bool _autoSpeak;
  late StudyOrder _order;

  final Set<String> _sessionForgottenIds = {};
  final List<_SessionUndoStep> _undoStack = [];
  final FocusNode _focusNode = FocusNode();
  final ScrollController _backScrollController = ScrollController();

  late final AnimationController _flipController;
  late final AnimationController _swipeController;

  DateTime? _studySegmentStart;
  Timer? _studyFlushTimer;
  String? _sessionId;
  DateTime _cardShownAt = DateTime.now();
  bool _cardFlipped = false;
  int _cardFlipCount = 0;
  int _cardTtsCount = 0;
  bool _forgotHintShown = false;
  UndoRecord? _pendingForgotRecord;
  final Set<String> _seenWordKeysInSession = {};
  final Set<String> _seenEntryIdsInSession = {};

  Offset _dragOffset = Offset.zero;
  Offset _swipeStartOffset = Offset.zero;
  Offset _swipeTargetOffset = Offset.zero;
  int _animationEpoch = 0;
  bool _isAnimatingOut = false;
  bool _isDialogOpen = false;
  bool _completed = false;

  bool get _isFlipped => _flipController.value >= 0.5;

  VocabEntry? get _currentEntry =>
      (_currentIndex >= 0 && _currentIndex < _queue.length)
          ? _queue[_currentIndex]
          : null;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _sessionTitle = widget.title;
    _order = widget.order;
    _requeueEnabled = widget.requeueEnabled;
    _reverseMode = widget.reverseMode;
    _autoSpeak = widget.store.settings.autoSpeak;

    _flipController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 320),
    );
    _swipeController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 230),
    )..addListener(() {
        setState(() {
          final t = Curves.easeOutCubic.transform(_swipeController.value);
          _dragOffset = Offset.lerp(_swipeStartOffset, _swipeTargetOffset, t)!;
        });
      });

    _initQueue(
      entries: widget.entries,
      order: widget.order,
      startIndex: widget.initialIndex,
      known: widget.initialKnown,
      forgot: widget.initialForgot,
      preserveOrder: widget.resumeExistingQueue,
    );
    _startStudyTimer();
  }

  void _startStudyTimer() {
    if (_completed) return;
    _studySegmentStart ??= DateTime.now();
    _studyFlushTimer ??= Timer.periodic(
      const Duration(seconds: 10),
      (_) => _flushStudyTime(restart: !_completed),
    );
  }

  void _flushStudyTime({bool restart = false}) {
    final start = _studySegmentStart;
    if (start != null) {
      final secs = DateTime.now().difference(start).inSeconds;
      if (secs > 0) {
        // Cap single interval at 120s to avoid counting idle background time
        widget.store.recordStudySeconds(
          math.min(secs, 120),
          source: StudyTimeSource.flashcard,
          sessionId: _sessionId,
          scopeKey: widget.sequentialScopeKey,
          meta: {'title': _sessionTitle},
        );
      }
      _studySegmentStart = restart ? DateTime.now() : null;
    } else if (restart) {
      _studySegmentStart = DateTime.now();
    }
  }

  void _resetCardMetrics() {
    _cardShownAt = DateTime.now();
    _cardFlipped = false;
    _cardFlipCount = 0;
    _cardTtsCount = 0;
    _forgotHintShown = false;
    _pendingForgotRecord = null;
  }

  bool _hasMnemonicHint(VocabEntry entry, WordProgress progress) =>
      entry.hasMnemonic || progress.note.isNotEmpty;

  void _handleForgotButtonTap({String inputMethod = 'button'}) {
    if (_isAnimatingOut || _completed) return;
    final entry = _currentEntry;
    if (entry == null) return;
    final progress = widget.store.progressFor(entry.wordKey);

    if (!_forgotHintShown && _hasMnemonicHint(entry, progress)) {
      final responseMs = DateTime.now()
          .difference(_cardShownAt)
          .inMilliseconds
          .clamp(0, 600000);
      final isRequeued = _seenWordKeysInSession.contains(entry.wordKey);
      HapticFeedback.mediumImpact();
      final record = widget.store.markForgot(
        entry.wordKey,
        entry: entry,
        sessionId: _sessionId,
        scopeKey: widget.sequentialScopeKey,
        order: _order,
        responseMs: responseMs,
        flipped: _cardFlipped,
        flipCount: _cardFlipCount,
        ttsCount: _cardTtsCount,
        inputMethod: inputMethod,
        reverseMode: _reverseMode,
        requeueEnabled: _requeueEnabled,
        isRequeued: isRequeued,
      );
      widget.store.logInteraction(
        type: 'mnemonic_hint',
        source: StudyTimeSource.flashcard.wireName,
        sessionId: _sessionId,
        scopeKey: widget.sequentialScopeKey,
        entry: entry,
        meta: {'flipped': _isFlipped},
      );
      setState(() {
        _forgotHintShown = true;
        _pendingForgotRecord = record;
      });
      _saveSequentialCursorForCurrent();
      if (_isFlipped &&
          entry.hasMnemonic &&
          _backScrollController.hasClients) {
        unawaited(
          _backScrollController.animateTo(
            _backScrollController.position.maxScrollExtent,
            duration: const Duration(milliseconds: 300),
            curve: const Cubic(0.22, 1.0, 0.36, 1.0),
          ),
        );
      }
      return;
    }

    unawaited(_commitDecision(forgot: true, inputMethod: inputMethod));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      if (!_completed) _startStudyTimer();
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.detached) {
      _flushStudyTime(restart: false);
    }
  }

  void _initQueue({
    required List<VocabEntry> entries,
    required StudyOrder order,
    int startIndex = 0,
    int known = 0,
    int forgot = 0,
    bool preserveOrder = false,
  }) {
    final list = List<VocabEntry>.from(entries);
    if (!preserveOrder) {
      switch (order) {
        case StudyOrder.original:
          break;
        case StudyOrder.shuffle:
          list.shuffle(math.Random());
        case StudyOrder.mostForgotten:
          list.sort((a, b) {
            final fa = widget.store.progressFor(a.wordKey).forgetCount;
            final fb = widget.store.progressFor(b.wordKey).forgetCount;
            final cmp = fb.compareTo(fa);
            if (cmp != 0) return cmp;
            return a.order.compareTo(b.order);
          });
      }
    }

    if (_sessionId != null) {
      widget.store.finishStudySession(_sessionId!, completed: _completed);
    }

    _animationEpoch++;
    _swipeController.stop();
    _isAnimatingOut = false;
    _queue = list;
    _currentIndex = list.isEmpty ? 0 : startIndex.clamp(0, list.length - 1);
    _knownInSession = known;
    _forgotInSession = forgot;
    _sessionForgottenIds.clear();
    _seenWordKeysInSession.clear();
    _seenEntryIdsInSession.clear();
    _undoStack.clear();
    _completed = _queue.isEmpty;
    _dragOffset = Offset.zero;
    _flipController.value = 0.0;
    _resetBackScroll();
    _resetCardMetrics();

    _sessionId = _completed
        ? null
        : widget.store.startStudySession(
            source: StudyTimeSource.flashcard,
            title: _sessionTitle,
            scopeKey: widget.sequentialScopeKey,
            order: order,
            reverseMode: _reverseMode,
            requeueEnabled: _requeueEnabled,
            plannedCount: _queue.length,
          );

    if (!_completed) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _saveSnapshot();
        _maybeAutoSpeak(isFront: true);
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _studyFlushTimer?.cancel();
    _flushStudyTime(restart: false);
    if (_sessionId != null) {
      widget.store.finishStudySession(_sessionId!, completed: _completed);
      _sessionId = null;
    }
    unawaited(widget.tts.stop());
    _focusNode.dispose();
    _backScrollController.dispose();
    _flipController.dispose();
    _swipeController.dispose();
    super.dispose();
  }

  void _resetBackScroll() {
    if (_backScrollController.hasClients) {
      _backScrollController.jumpTo(0.0);
    }
  }

  void _maybeAutoSpeak({required bool isFront}) {
    if (!_autoSpeak || _completed) return;
    final entry = _currentEntry;
    if (entry == null) return;
    if ((isFront && !_reverseMode) || (!isFront && _reverseMode)) {
      _speakCurrent(manual: false);
    }
  }

  void _speakCurrent({bool manual = true}) {
    final entry = _currentEntry;
    if (entry == null) return;
    _cardTtsCount++;
    final settings = widget.store.settings;
    if (manual) {
      widget.store.logInteraction(
        type: 'tts_play',
        source: StudyTimeSource.flashcard.wireName,
        sessionId: _sessionId,
        scopeKey: widget.sequentialScopeKey,
        entry: entry,
        meta: {
          'accent': settings.accent,
          'rate': settings.speechRate,
          'manual': true,
        },
      );
    }
    unawaited(
      widget.tts.speak(
        entry.word,
        accent: settings.accent,
        rate: settings.speechRate,
      ),
    );
  }

  void _speakExample(VocabEntry entry) {
    if (!entry.hasExample) return;
    _cardTtsCount++;
    final settings = widget.store.settings;
    widget.store.logInteraction(
      type: 'tts_play',
      source: StudyTimeSource.flashcard.wireName,
      sessionId: _sessionId,
      scopeKey: widget.sequentialScopeKey,
      entry: entry,
      meta: {
        'accent': settings.accent,
        'rate': settings.speechRate,
        'manual': true,
        'target': 'example',
      },
    );
    unawaited(
      widget.tts.speak(
        entry.example,
        accent: settings.accent,
        rate: settings.speechRate,
      ),
    );
  }

  void _toggleFlip() {
    if (_isAnimatingOut || _completed) return;
    HapticFeedback.selectionClick();
    _cardFlipped = true;
    _cardFlipCount++;
    if (_flipController.value < 0.5) {
      _resetBackScroll();
      _flipController.forward();
      if (_reverseMode && _autoSpeak) {
        _speakCurrent(manual: false);
      }
    } else {
      _flipController.reverse();
    }
  }

  Future<void> _commitDecision({
    required bool forgot,
    bool fromSwipe = false,
    String? inputMethod,
  }) async {
    if (_isAnimatingOut || _completed) return;
    final entry = _currentEntry;
    if (entry == null) return;

    final responseMs = DateTime.now()
        .difference(_cardShownAt)
        .inMilliseconds
        .clamp(0, 600000);
    final wasFlipped = _cardFlipped;
    final flipCount = _cardFlipCount;
    final ttsCount = _cardTtsCount;
    final isRequeued = _seenWordKeysInSession.contains(entry.wordKey);
    final effectiveMethod =
        inputMethod ?? (fromSwipe ? 'swipe' : 'button');

    if (forgot) {
      HapticFeedback.mediumImpact();
    } else {
      HapticFeedback.lightImpact();
    }

    final screenWidth = MediaQuery.sizeOf(context).width;
    final direction = forgot ? -1.0 : 1.0;

    final myEpoch = ++_animationEpoch;
    setState(() {
      _isAnimatingOut = true;
    });
    _swipeController.stop();
    _swipeStartOffset = _dragOffset;
    _swipeTargetOffset =
        Offset(direction * math.max(screenWidth * 0.85, 360), 18);
    try {
      await _swipeController.forward(from: 0.0).orCancel;
    } on TickerCanceled {
      if (mounted && _animationEpoch == myEpoch) {
        setState(() {
          _isAnimatingOut = false;
          _dragOffset = Offset.zero;
        });
      }
      return;
    }

    if (!mounted || _animationEpoch != myEpoch) {
      return;
    }

    final prevQueue = List<VocabEntry>.from(_queue);
    final prevIndex = _currentIndex;
    final prevKnown = _knownInSession;
    final prevForgot = _forgotInSession;
    final prevForgottenIds = Set<String>.from(_sessionForgottenIds);
    final prevSeenWordKeys = Set<String>.from(_seenWordKeysInSession);
    final prevSeenEntryIds = Set<String>.from(_seenEntryIdsInSession);

    final pendingForgot = _pendingForgotRecord;
    final effectiveForgot = forgot || pendingForgot != null;
    final UndoRecord record;
    if (pendingForgot != null) {
      // Already counted as forgot on the initial "不会" tap; never double-count
      // on "仍不会", and keep forgot semantics/requeue even if user then taps "认识".
      record = pendingForgot;
      if (!forgot) {
        widget.store.logInteraction(
          type: 'hint_assisted_know',
          source: StudyTimeSource.flashcard.wireName,
          sessionId: _sessionId,
          scopeKey: widget.sequentialScopeKey,
          entry: entry,
          meta: {
            'inputMethod': effectiveMethod,
            'responseMs': responseMs,
          },
          persistNow: true,
        );
      }
    } else {
      record = forgot
          ? widget.store.markForgot(
              entry.wordKey,
              entry: entry,
              sessionId: _sessionId,
              scopeKey: widget.sequentialScopeKey,
              order: _order,
              responseMs: responseMs,
              flipped: wasFlipped,
              flipCount: flipCount,
              ttsCount: ttsCount,
              inputMethod: effectiveMethod,
              reverseMode: _reverseMode,
              requeueEnabled: _requeueEnabled,
              isRequeued: isRequeued,
            )
          : widget.store.markKnown(
              entry.wordKey,
              entry: entry,
              sessionId: _sessionId,
              scopeKey: widget.sequentialScopeKey,
              order: _order,
              responseMs: responseMs,
              flipped: wasFlipped,
              flipCount: flipCount,
              ttsCount: ttsCount,
              inputMethod: effectiveMethod,
              reverseMode: _reverseMode,
              requeueEnabled: _requeueEnabled,
              isRequeued: isRequeued,
            );
    }
    _seenWordKeysInSession.add(entry.wordKey);
    _seenEntryIdsInSession.add(entry.id);

    _undoStack.add(
      _SessionUndoStep(
        storeRecord: record,
        previousIndex: prevIndex,
        previousQueue: prevQueue,
        previousKnown: prevKnown,
        previousForgot: prevForgot,
        previousForgottenIds: prevForgottenIds,
        previousSeenWordKeys: prevSeenWordKeys,
        previousSeenEntryIds: prevSeenEntryIds,
      ),
    );

    if (effectiveForgot) {
      _forgotInSession++;
      _sessionForgottenIds.add(entry.id);
      if (_requeueEnabled) {
        _requeueEntry(entry);
      }
    } else {
      _knownInSession++;
    }

    _currentIndex++;
    _dragOffset = Offset.zero;
    _flipController.value = 0.0;
    _resetBackScroll();
    _resetCardMetrics();
    _isAnimatingOut = false;

    if (_currentIndex >= _queue.length) {
      _completed = true;
      _flushStudyTime(restart: false);
      if (_sessionId != null) {
        widget.store.finishStudySession(_sessionId!, completed: true);
      }
      widget.store.clearSessionSnapshot();
      if (_order == StudyOrder.original && widget.sequentialScopeKey != null) {
        widget.store.saveSequentialCursor(widget.sequentialScopeKey!, 0);
      }
      if (widget.store.syncConfig.autoSyncOnSessionEnd &&
          widget.store.syncConfig.isConfigured) {
        unawaited(widget.store.syncNow(silent: true));
      }
    } else {
      _saveSequentialCursorForCurrent();
      _saveSnapshot();
      _maybeAutoSpeak(isFront: true);
    }

    setState(() {});
  }

  /// Computes the next uncompleted index in the original `widget.entries` list
  /// so requeued duplicates never inflate the saved sequential cursor and skip
  /// unseen words on re-entry.
  int _computeOriginalSequentialIndex() {
    if (widget.entries.isEmpty || _currentIndex >= _queue.length) return 0;
    // The first remaining card that has NOT been answered in this session is the
    // true next original word; requeued (already answered) duplicates must not
    // drag the cursor backwards, and the raw queue index must not push it forward.
    for (var i = _currentIndex; i < _queue.length; i++) {
      final candidate = _queue[i];
      if (_seenEntryIdsInSession.contains(candidate.id)) continue;
      final idx = widget.entries.indexWhere((e) => e.id == candidate.id);
      if (idx >= 0) return idx;
    }
    return 0;
  }

  void _saveSequentialCursorForCurrent() {
    if (_order == StudyOrder.original && widget.sequentialScopeKey != null) {
      widget.store.saveSequentialCursor(
        widget.sequentialScopeKey!,
        _computeOriginalSequentialIndex(),
      );
    }
  }

  void _requeueEntry(VocabEntry entry) {
    final lookaheadEnd = math.min(_queue.length, _currentIndex + 5);
    for (var i = _currentIndex + 1; i < lookaheadEnd; i++) {
      if (_queue[i].wordKey == entry.wordKey) {
        return;
      }
    }
    final offset = 3 + (_forgotInSession % 3); // 3..5 cards later
    final insertAt = math.min(_queue.length, _currentIndex + 1 + offset);
    _queue.insert(insertAt, entry);
  }

  void _undoLast() {
    // If a card is currently flying off-screen, cancel the outgoing animation
    // immediately instead of dropping the undo tap!
    if (_isAnimatingOut) {
      HapticFeedback.selectionClick();
      _animationEpoch++;
      _swipeController.stop();
      setState(() {
        _isAnimatingOut = false;
        _dragOffset = Offset.zero;
      });
      return;
    }
    if (_pendingForgotRecord != null) {
      HapticFeedback.selectionClick();
      final record = _pendingForgotRecord!;
      widget.store.undo(record);
      setState(() {
        _dragOffset = Offset.zero;
        _forgotHintShown = false;
        _pendingForgotRecord = null;
      });
      return;
    }
    if (_undoStack.isEmpty) {
      // Nothing recorded in this session yet (e.g. re-entered a deck mid-way):
      // step back to the previous card so the button is never a dead end.
      if (_currentIndex <= 0 || _completed) return;
      HapticFeedback.selectionClick();
      _animationEpoch++;
      _swipeController.stop();
      setState(() {
        _currentIndex--;
        _isAnimatingOut = false;
        _dragOffset = Offset.zero;
        _flipController.value = 0.0;
      });
      _resetBackScroll();
      _resetCardMetrics();
      _saveSnapshot();
      _saveSequentialCursorForCurrent();
      _maybeAutoSpeak(isFront: true);
      return;
    }
    HapticFeedback.selectionClick();
    final step = _undoStack.removeLast();
    widget.store.undo(step.storeRecord);
    _animationEpoch++;
    _swipeController.stop();
    setState(() {
      _queue = List<VocabEntry>.from(step.previousQueue);
      _currentIndex = step.previousIndex;
      _knownInSession = step.previousKnown;
      _forgotInSession = step.previousForgot;
      _sessionForgottenIds
        ..clear()
        ..addAll(step.previousForgottenIds);
      _seenWordKeysInSession
        ..clear()
        ..addAll(step.previousSeenWordKeys);
      _seenEntryIdsInSession
        ..clear()
        ..addAll(step.previousSeenEntryIds);
      _completed = false;
      _isAnimatingOut = false;
      _dragOffset = Offset.zero;
      _flipController.value = 0.0;
    });
    _resetBackScroll();
    _resetCardMetrics();
    _saveSnapshot();
    _saveSequentialCursorForCurrent();
    _maybeAutoSpeak(isFront: true);
  }

  void _saveSnapshot() {
    if (_completed || _queue.isEmpty || _currentIndex >= _queue.length) return;
    widget.store.saveSessionSnapshot(
      StudySessionSnapshot(
        title: _sessionTitle,
        queueIds: _queue.map((e) => e.id).toList(),
        currentIndex: _currentIndex,
        requeueEnabled: _requeueEnabled,
        reverseMode: _reverseMode,
        order: _order,
        knownInSession: _knownInSession,
        forgotInSession: _forgotInSession,
        updatedAt: DateTime.now().millisecondsSinceEpoch,
      ),
    );
  }

  Future<void> _openNoteDialog(VocabEntry entry) async {
    final currentNote = widget.store.progressFor(entry.wordKey).note;
    final controller = TextEditingController(text: currentNote);
    _isDialogOpen = true;
    final saved = await showDialog<String>(
      context: context,
      builder: (ctx) {
        return UiInspectTag(
          page: '抽卡页',
          label: '助记笔记弹窗',
          symbol: '_openNoteDialog',
          file: 'lib/pages/flashcard_page.dart',
          line: 415,
          child: AlertDialog(
            title: Text('助记笔记 · ${entry.word}'),
            content: TextField(
              controller: controller,
              autofocus: true,
              maxLines: 4,
              minLines: 2,
              decoration: const InputDecoration(
                hintText: '写下词根词缀、谐音联想或真题语境...',
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(ctx).pop(controller.text),
                child: const Text('保存'),
              ),
            ],
          ),
        );
      },
    );
    controller.dispose();
    _isDialogOpen = false;
    if (!mounted) return;
    _focusNode.requestFocus();
    if (saved != null) {
      widget.store.updateNote(
        entry.wordKey,
        saved,
        source: StudyTimeSource.flashcard.wireName,
        sessionId: _sessionId,
        entry: entry,
      );
    }
  }

  void _restartWithForgotten() {
    final ds = widget.store.dataset;
    final entries = <VocabEntry>[];
    final seen = <String>{};
    for (final id in _sessionForgottenIds) {
      final entry = ds?.entryById[id];
      if (entry != null && seen.add(entry.wordKey)) {
        entries.add(entry);
      }
    }
    if (entries.isEmpty) return;
    setState(() {
      _sessionTitle = '${widget.title} · 错词重刷';
      _initQueue(entries: entries, order: StudyOrder.shuffle);
    });
    _startStudyTimer();
  }

  KeyEventResult _handleKeyEvent(FocusNode node, KeyEvent event) {
    if (_isDialogOpen || event is! KeyDownEvent) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.escape) {
      Navigator.of(context).maybePop();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyZ ||
        key == LogicalKeyboardKey.backspace) {
      _undoLast();
      return KeyEventResult.handled;
    }
    if (_completed) return KeyEventResult.ignored;

    if (key == LogicalKeyboardKey.space || key == LogicalKeyboardKey.enter) {
      _toggleFlip();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowLeft ||
        key == LogicalKeyboardKey.keyA ||
        key == LogicalKeyboardKey.digit1 ||
        key == LogicalKeyboardKey.keyJ) {
      _handleForgotButtonTap(inputMethod: 'keyboard');
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowRight ||
        key == LogicalKeyboardKey.keyD ||
        key == LogicalKeyboardKey.digit2 ||
        key == LogicalKeyboardKey.keyK) {
      unawaited(_commitDecision(forgot: false, inputMethod: 'keyboard'));
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyS || key == LogicalKeyboardKey.keyF) {
      final entry = _currentEntry;
      if (entry != null) {
        HapticFeedback.selectionClick();
        widget.store.toggleStar(
          entry.wordKey,
          source: StudyTimeSource.flashcard.wireName,
          sessionId: _sessionId,
          entry: entry,
        );
      }
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyR || key == LogicalKeyboardKey.keyV) {
      _speakCurrent();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void _onDragStart(DragStartDetails details) {
    if (_isAnimatingOut || _completed) return;
    if (_swipeController.isAnimating) {
      _swipeController.stop();
    }
  }

  void _onDragUpdate(DragUpdateDetails details) {
    if (_isAnimatingOut || _completed) return;
    setState(() {
      _dragOffset = Offset(
        _dragOffset.dx + details.delta.dx,
        (_dragOffset.dy + details.delta.dy * 0.22).clamp(-36.0, 36.0),
      );
    });
  }

  void _snapBackCard() {
    if (_isAnimatingOut || _dragOffset == Offset.zero) return;
    _swipeStartOffset = _dragOffset;
    _swipeTargetOffset = Offset.zero;
    _swipeController.forward(from: 0.0);
  }

  void _onDragCancel() {
    _snapBackCard();
  }

  void _onDragEnd(DragEndDetails details) {
    if (_isAnimatingOut || _completed) return;
    final vx = details.velocity.pixelsPerSecond.dx;
    // Require matching direction & minimum displacement for fast-flick swipes so
    // pulling back to cancel a drag never accidentally commits the opposite decision.
    if (_dragOffset.dx < -105 || (_dragOffset.dx < -42 && vx < -780)) {
      unawaited(_commitDecision(forgot: true, fromSwipe: true));
      return;
    }
    if (_dragOffset.dx > 105 || (_dragOffset.dx > 42 && vx > 780)) {
      unawaited(_commitDecision(forgot: false, fromSwipe: true));
      return;
    }
    _snapBackCard();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.store,
      builder: (context, _) {
        final scheme = Theme.of(context).colorScheme;
        final screenW = MediaQuery.sizeOf(context).width;
        final isWide = screenW >= 720;
        final cardMaxW = screenW >= 1100 ? 860.0 : 680.0;

        return Focus(
          focusNode: _focusNode,
          autofocus: true,
          onKeyEvent: _handleKeyEvent,
          child: ExcludeFocus(
            // Prevent action buttons from stealing keyboard focus so Space/Enter
            // always flips the card and Z always undoes reliably.
            child: Scaffold(
            backgroundColor: scheme.surface,
            body: SafeArea(
              child: _completed
                  ? _buildCompletionView(context)
                  : Column(
                      children: [
                        Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 1120),
                            child: _buildTopBar(context),
                          ),
                        ),
                        Expanded(
                          child: Center(
                            child: ConstrainedBox(
                              constraints: BoxConstraints(maxWidth: cardMaxW),
                              child: Padding(
                                padding: EdgeInsets.fromLTRB(
                                  isWide ? 24 : 16,
                                  8,
                                  isWide ? 24 : 16,
                                  12,
                                ),
                                child: _buildInteractiveCard(context),
                              ),
                            ),
                          ),
                        ),
                        _buildBottomControls(context, isWide, cardMaxW),
                      ],
                    ),
            ),
          ),
          ),
        );
      },
    );
  }

  Widget _buildTopBar(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final total = _queue.length;
    final displayIdx = math.min(_currentIndex + 1, total);
    final progress = total == 0 ? 0.0 : _currentIndex / total;

    return UiInspectTag(
      page: '抽卡页',
      label: '抽卡顶部工具栏',
      symbol: '_buildTopBar',
      file: 'lib/pages/flashcard_page.dart',
      line: 601,
      layer: 10,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 6, 12, 6),
        child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              IconButton(
                tooltip: '返回',
                onPressed: () => Navigator.of(context).pop(),
                icon: const Icon(Icons.arrow_back_rounded),
              ),
              Expanded(
                child: Text(
                  _sessionTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  '$displayIdx / $total',
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    color: scheme.onSurface,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 4),
              IconButton(
                tooltip: _isAnimatingOut
                    ? '取消滑出 (Z)'
                    : (_pendingForgotRecord != null
                        ? '撤销不会记录 (Z)'
                        : (_undoStack.isEmpty ? '回到上一张 (Z)' : '撤销上一张 (Z)')),
                onPressed: (_undoStack.isEmpty &&
                        _pendingForgotRecord == null &&
                        !_isAnimatingOut &&
                        _currentIndex <= 0)
                    ? null
                    : _undoLast,
                icon: Badge(
                  isLabelVisible: _undoStack.isNotEmpty ||
                      _pendingForgotRecord != null ||
                      _isAnimatingOut,
                  label: Text(
                    '${_undoStack.length + (_pendingForgotRecord != null ? 1 : 0) + (_isAnimatingOut ? 1 : 0)}',
                  ),
                  backgroundColor: scheme.secondary,
                  textColor: scheme.onSecondary,
                  child: const Icon(Icons.undo_rounded),
                ),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: M3WavyLinearProgressIndicator(value: progress, height: 10),
          ),
          const SizedBox(height: 8),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: [
                _ModeTogglePill(
                  label: _reverseMode ? '中→英' : '英→中',
                  icon: Icons.swap_horiz_rounded,
                  active: _reverseMode,
                  onTap: () {
                    setState(() {
                      _reverseMode = !_reverseMode;
                      _flipController.value = 0.0;
                    });
                    _saveSnapshot();
                  },
                ),
                const SizedBox(width: 8),
                _ModeTogglePill(
                  label: _requeueEnabled ? '错词回炉：开' : '错词回炉：关',
                  icon: Icons.repeat_rounded,
                  active: _requeueEnabled,
                  onTap: () {
                    setState(() => _requeueEnabled = !_requeueEnabled);
                    _saveSnapshot();
                  },
                ),
                const SizedBox(width: 8),
                _ModeTogglePill(
                  label: _autoSpeak ? '自动朗读：开' : '自动朗读：关',
                  icon: Icons.volume_up_rounded,
                  active: _autoSpeak,
                  onTap: () {
                    setState(() => _autoSpeak = !_autoSpeak);
                    widget.store.updateSettings(
                      widget.store.settings.copyWith(autoSpeak: _autoSpeak),
                    );
                  },
                ),
                if (_currentIndex > 0 && _order == StudyOrder.original) ...[
                  const SizedBox(width: 8),
                  _ModeTogglePill(
                    label: '从头开始',
                    icon: Icons.first_page_rounded,
                    active: false,
                    onTap: () {
                      setState(() {
                        _initQueue(
                          entries: widget.entries,
                          order: StudyOrder.original,
                          startIndex: 0,
                        );
                      });
                      if (widget.sequentialScopeKey != null) {
                        widget.store.saveSequentialCursor(
                          widget.sequentialScopeKey!,
                          0,
                        );
                      }
                    },
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
      ),
    );
  }

  Widget _buildInteractiveCard(BuildContext context) {
    final entry = _currentEntry;
    if (entry == null) return const SizedBox.shrink();
    final progress = widget.store.progressFor(entry.wordKey);
    final scheme = Theme.of(context).colorScheme;

    final swipeRatio = (_dragOffset.dx / 120.0).clamp(-1.0, 1.0);
    final rotationZ = swipeRatio * 0.085;

    return UiInspectTag(
      page: '抽卡页',
      label: '3D 可翻转词卡容器',
      symbol: '_buildInteractiveCard',
      file: 'lib/pages/flashcard_page.dart',
      line: 733,
      child: GestureDetector(
        onTap: _toggleFlip,
        onHorizontalDragStart: _onDragStart,
        onHorizontalDragUpdate: _onDragUpdate,
        onHorizontalDragEnd: _onDragEnd,
        onHorizontalDragCancel: _onDragCancel,
        child: Transform.translate(
          offset: _dragOffset,
          child: Transform.rotate(
            angle: rotationZ,
            child: Stack(
              fit: StackFit.expand,
              children: [
                AnimatedBuilder(
                  animation: _flipController,
                  builder: (context, _) {
                    final angle = _flipController.value * math.pi;
                    final showBack = angle > math.pi / 2;
                    return Transform(
                      alignment: Alignment.center,
                      transform: Matrix4.identity()
                        ..setEntry(3, 2, 0.0011)
                        ..rotateY(angle),
                      child: showBack
                          ? Transform(
                              alignment: Alignment.center,
                              transform: Matrix4.rotationY(math.pi),
                              child: _buildBackFace(context, entry, progress),
                            )
                          : _buildFrontFace(context, entry, progress),
                    );
                  },
                ),
                if (swipeRatio < -0.15)
                  Positioned(
                    top: 26,
                    right: 24,
                    child: IgnorePointer(
                      child: Opacity(
                        opacity: ((-swipeRatio - 0.15) / 0.85).clamp(0.0, 1.0),
                        child: Transform.rotate(
                          angle: 0.14,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: scheme.errorContainer,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: scheme.error, width: 2),
                            ),
                            child: Text(
                              '不会 +1',
                              style: Theme.of(context)
                                  .textTheme
                                  .titleMedium
                                  ?.copyWith(
                                    color: scheme.error,
                                    fontWeight: FontWeight.w800,
                                  ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                if (swipeRatio > 0.15)
                  Positioned(
                    top: 26,
                    left: 24,
                    child: IgnorePointer(
                      child: Opacity(
                        opacity: ((swipeRatio - 0.15) / 0.85).clamp(0.0, 1.0),
                        child: Transform.rotate(
                          angle: -0.14,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: scheme.tertiaryContainer,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: scheme.tertiary,
                                width: 2,
                              ),
                            ),
                            child: Text(
                              '认识',
                              style: Theme.of(context)
                                  .textTheme
                                  .titleMedium
                                  ?.copyWith(
                                    color: scheme.tertiary,
                                    fontWeight: FontWeight.w800,
                                  ),
                            ),
                          ),
                        ),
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

  Widget _buildCardHeaderRow(
    BuildContext context,
    VocabEntry entry,
    WordProgress progress,
  ) {
    final scheme = Theme.of(context).colorScheme;
    return UiInspectTag(
      page: '抽卡页',
      label: '卡面公共顶栏',
      symbol: '_buildCardHeaderRow',
      file: 'lib/pages/flashcard_page.dart',
      line: 847,
      child: Row(
        children: [
          TonalPillBadge(
            label: entry.shortLocation,
            backgroundColor: scheme.secondaryContainer,
            foregroundColor: scheme.onSecondaryContainer,
          ),
          if (progress.forgetCount > 0) ...[
            const SizedBox(width: 8),
            TonalPillBadge(
              label: progress.mastered
                  ? '已攻克 · 曾不会 ×${progress.forgetCount}'
                  : '不会 ×${progress.forgetCount}',
              backgroundColor: progress.mastered
                  ? scheme.tertiaryContainer
                  : scheme.errorContainer,
              foregroundColor: progress.mastered
                  ? scheme.onTertiaryContainer
                  : scheme.onErrorContainer,
            ),
          ],
          const Spacer(),
          IconButton(
            tooltip: progress.starred ? '取消收藏 (S)' : '收藏词条 (S)',
            onPressed: () {
              HapticFeedback.selectionClick();
              widget.store.toggleStar(
                entry.wordKey,
                source: StudyTimeSource.flashcard.wireName,
                sessionId: _sessionId,
                entry: entry,
              );
            },
            icon: Icon(
              progress.starred ? Icons.star_rounded : Icons.star_border_rounded,
              color: progress.starred
                  ? const Color(0xFFE09F1F)
                  : scheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFrontFace(
    BuildContext context,
    VocabEntry entry,
    WordProgress progress,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return UiInspectTag(
      page: '抽卡页',
      label: '词卡正面',
      symbol: '_buildFrontFace',
      file: 'lib/pages/flashcard_page.dart',
      line: 892,
      child: Container(
        decoration: BoxDecoration(
          color: scheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(ExpressiveRadii.xl),
          border: Border.all(
            color: scheme.outlineVariant.withValues(alpha: 0.35),
          ),
        ),
      padding: const EdgeInsets.fromLTRB(22, 18, 22, 22),
      child: Column(
        children: [
          _buildCardHeaderRow(context, entry, progress),
          Expanded(
            child: Center(
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_reverseMode)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        child: MeaningFormattedText(
                          meaning: entry.meaning,
                          fontSize: 21,
                          centered: true,
                        ),
                      )
                    else ...[
                      Text(
                        entry.word,
                        textAlign: TextAlign.center,
                        style: textTheme.displaySmall?.copyWith(
                          color: scheme.onSurface,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.4,
                        ),
                      ),
                      const SizedBox(height: 18),
                      FilledButton.tonalIcon(
                        onPressed: _speakCurrent,
                        icon: const Icon(Icons.volume_up_rounded),
                        label: Text(
                          widget.store.settings.accent == 'en-GB'
                              ? '英式朗读'
                              : '美式朗读',
                        ),
                      ),
                    ],
                    if (_hasMnemonicHint(entry, progress))
                      ExpressiveAccordionReveal(
                        expanded: _forgotHintShown,
                        child: Container(
                          width: double.infinity,
                          margin: const EdgeInsets.only(top: 18),
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: scheme.primaryContainer
                                .withValues(alpha: 0.34),
                            borderRadius: BorderRadius.circular(
                              ExpressiveRadii.lg,
                            ),
                            border: Border.all(
                              color: scheme.primary.withValues(alpha: 0.22),
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Row(
                                children: [
                                  Icon(
                                    Icons.account_tree_rounded,
                                    size: 15,
                                    color: scheme.primary,
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    entry.hasMnemonic
                                        ? '词根 / 助记提示'
                                        : '个人笔记提示',
                                    style: textTheme.labelMedium?.copyWith(
                                      color: scheme.primary,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Text(
                                entry.hasMnemonic
                                    ? entry.mnemonic
                                    : progress.note,
                                style: textTheme.bodyMedium?.copyWith(
                                  color: scheme.onSurface,
                                  height: 1.5,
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
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                Icons.touch_app_rounded,
                size: 16,
                color: scheme.onSurfaceVariant.withValues(alpha: 0.8),
              ),
              const SizedBox(width: 6),
              Text(
                _reverseMode ? '点击卡面或按 Space 查看英文' : '点击卡面或按 Space 查看释义',
                style: textTheme.bodySmall?.copyWith(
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

  Widget _buildBackFace(
    BuildContext context,
    VocabEntry entry,
    WordProgress progress,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return UiInspectTag(
      page: '抽卡页',
      label: '词卡背面',
      symbol: '_buildBackFace',
      file: 'lib/pages/flashcard_page.dart',
      line: 973,
      child: Container(
        decoration: BoxDecoration(
          color: scheme.surfaceContainerLowest,
          borderRadius: BorderRadius.circular(ExpressiveRadii.xl),
          border: Border.all(
            color: scheme.primary.withValues(alpha: 0.25),
            width: 1.2,
          ),
        ),
      padding: const EdgeInsets.fromLTRB(22, 18, 22, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildCardHeaderRow(context, entry, progress),
          const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Text(
                  entry.word,
                  style: textTheme.headlineMedium?.copyWith(
                    color: scheme.primary,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              IconButton.filledTonal(
                tooltip: '朗读单词 (R)',
                onPressed: _speakCurrent,
                icon: const Icon(Icons.volume_up_rounded),
              ),
            ],
          ),
          const SizedBox(height: 14),
          const Divider(),
          const SizedBox(height: 16),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final viewportH = constraints.maxHeight;
                final hasMnemonic = entry.hasMnemonic;

                final primarySection = Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    MeaningFormattedText(meaning: entry.meaning, fontSize: 18),
                    if (entry.hasExample) ...[
                      const SizedBox(height: 16),
                      VocabExampleCard(
                        word: entry.word,
                        example: entry.example,
                        exampleZh: entry.exampleZh,
                        exampleSource: entry.exampleSource,
                        onSpeak: () => _speakExample(entry),
                      ),
                    ],
                    const SizedBox(height: 16),
                    UiInspectTag(
                      page: '抽卡页',
                      label: '个人笔记入口框',
                      symbol: '_buildBackFace (noteBox)',
                      file: 'lib/pages/flashcard_page.dart',
                      line: 1029,
                      child: Material(
                        color: scheme.surfaceContainerLow,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(ExpressiveRadii.md),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          customBorder: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(
                              ExpressiveRadii.md,
                            ),
                          ),
                          onTap: () => unawaited(_openNoteDialog(entry)),
                          child: Padding(
                            padding: const EdgeInsets.all(14),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Icon(
                                  Icons.edit_note_rounded,
                                  size: 20,
                                  color: scheme.primary,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    progress.note.isNotEmpty
                                        ? progress.note
                                        : '添加个人笔记',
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
                        ),
                      ),
                    ),
                    if (progress.forgetCount > 0) ...[
                      const SizedBox(height: 14),
                      UiInspectTag(
                        page: '抽卡页',
                        label: '已攻克状态芯片',
                        symbol: '_buildBackFace (masteredChip)',
                        file: 'lib/pages/flashcard_page.dart',
                        line: 1072,
                        child: ActionChip(
                          avatar: Icon(
                            progress.mastered
                                ? Icons.verified_rounded
                                : Icons.task_alt_rounded,
                            size: 18,
                            color: progress.mastered
                                ? scheme.onTertiaryContainer
                                : scheme.primary,
                          ),
                          backgroundColor: progress.mastered
                              ? scheme.tertiaryContainer
                              : scheme.surfaceContainerHigh,
                          side: BorderSide.none,
                          label: Text(
                            progress.mastered ? '已标记为攻克（点击取消）' : '标记为已攻克',
                            style: textTheme.labelMedium?.copyWith(
                              color: progress.mastered
                                  ? scheme.onTertiaryContainer
                                  : scheme.onSurface,
                            ),
                          ),
                          onPressed: () {
                            HapticFeedback.selectionClick();
                            widget.store.toggleMastered(
                              entry.wordKey,
                              source: StudyTimeSource.flashcard.wireName,
                              sessionId: _sessionId,
                              entry: entry,
                            );
                          },
                        ),
                      ),
                    ],
                  ],
                );

                return SingleChildScrollView(
                  controller: _backScrollController,
                  physics: const BouncingScrollPhysics(
                    parent: AlwaysScrollableScrollPhysics(),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (hasMnemonic)
                        ConstrainedBox(
                          constraints: BoxConstraints(minHeight: viewportH),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              primarySection,
                              Padding(
                                padding: const EdgeInsets.only(top: 18),
                                child: Center(
                                  child: UiInspectTag(
                                    page: '抽卡页',
                                    label: '下滑词根助记引导胶囊',
                                    symbol: '_buildBackFace (mnemonicHintPill)',
                                    file: 'lib/pages/flashcard_page.dart',
                                    line: 1122,
                                    child: Material(
                                      color: scheme.surfaceContainerHigh
                                          .withValues(alpha: 0.72),
                                      shape: const StadiumBorder(),
                                      clipBehavior: Clip.antiAlias,
                                      child: InkWell(
                                        customBorder: const StadiumBorder(),
                                        onTap: () {
                                          HapticFeedback.selectionClick();
                                          unawaited(
                                            _backScrollController.animateTo(
                                              viewportH,
                                              duration: const Duration(
                                                milliseconds: 280,
                                              ),
                                              curve: Curves.easeOutCubic,
                                            ),
                                          );
                                        },
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 14,
                                            vertical: 6,
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Icon(
                                                Icons.keyboard_arrow_down_rounded,
                                                size: 18,
                                                color: scheme.primary,
                                              ),
                                              const SizedBox(width: 4),
                                              Text(
                                                '下滑查看词根助记',
                                                style: textTheme.labelMedium
                                                    ?.copyWith(
                                                      color: scheme.primary,
                                                      fontWeight: FontWeight.w600,
                                                    ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        )
                      else
                        primarySection,
                      if (hasMnemonic) ...[
                        const SizedBox(height: 16),
                        ConstrainedBox(
                          constraints: BoxConstraints(
                            minHeight: math.max(170.0, viewportH * 0.72),
                          ),
                          child: UiInspectTag(
                            page: '抽卡页',
                            label: '词根 / 助记面板',
                            symbol: '_buildBackFace (mnemonicPanel)',
                            file: 'lib/pages/flashcard_page.dart',
                            line: 1181,
                            child: Container(
                              padding: const EdgeInsets.all(18),
                              decoration: BoxDecoration(
                                color: scheme.primaryContainer.withValues(
                                  alpha: 0.28,
                                ),
                                borderRadius: BorderRadius.circular(
                                  ExpressiveRadii.lg,
                                ),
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
                                      size: 18,
                                      color: scheme.primary,
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      '词根 / 助记',
                                      style: textTheme.labelLarge?.copyWith(
                                        color: scheme.primary,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    const Spacer(),
                                    InkWell(
                                      borderRadius: BorderRadius.circular(999),
                                      onTap: () {
                                        HapticFeedback.selectionClick();
                                        unawaited(
                                          _backScrollController.animateTo(
                                            0.0,
                                            duration: const Duration(
                                              milliseconds: 260,
                                            ),
                                            curve: Curves.easeOutCubic,
                                          ),
                                        );
                                      },
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 4,
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Icon(
                                              Icons.keyboard_arrow_up_rounded,
                                              size: 16,
                                              color: scheme.onSurfaceVariant,
                                            ),
                                            const SizedBox(width: 2),
                                            Text(
                                              '返回释义',
                                              style: textTheme.labelSmall
                                                  ?.copyWith(
                                                    color:
                                                        scheme.onSurfaceVariant,
                                                  ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 14),
                                Text(
                                  entry.mnemonic,
                                  style: textTheme.bodyLarge?.copyWith(
                                    color: scheme.onSurface,
                                    fontSize: 16.5,
                                    height: 1.65,
                                  ),
                                ),
                              ],
                            ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                      ],
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
      ),
    );
  }

  Widget _buildBottomControls(
    BuildContext context,
    bool isWide,
    double maxWidth,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return UiInspectTag(
      page: '抽卡页',
      label: '底部抽卡操作栏',
      symbol: '_buildBottomControls',
      file: 'lib/pages/flashcard_page.dart',
      line: 1281,
      layer: 10,
      child: Padding(
        padding: EdgeInsets.fromLTRB(isWide ? 24 : 16, 4, isWide ? 24 : 16, 14),
        child: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(
                    flex: 5,
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: _forgotHintShown
                            ? scheme.error
                            : scheme.errorContainer,
                        foregroundColor: _forgotHintShown
                            ? scheme.onError
                            : scheme.onErrorContainer,
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(
                            ExpressiveRadii.lg,
                          ),
                        ),
                      ),
                      onPressed: _handleForgotButtonTap,
                      icon: const Icon(Icons.close_rounded),
                      label: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 180),
                        child: Text(
                          _forgotHintShown ? '仍不会' : '不会',
                          key: ValueKey(_forgotHintShown),
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  IconButton.filledTonal(
                    tooltip: _isFlipped ? '翻回正面 (Space)' : '查看释义 (Space)',
                    style: IconButton.styleFrom(
                      padding: const EdgeInsets.all(16),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(ExpressiveRadii.md),
                      ),
                    ),
                    onPressed: _toggleFlip,
                    icon: const Icon(Icons.flip_rounded),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 5,
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: scheme.primary,
                        foregroundColor: scheme.onPrimary,
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(
                            ExpressiveRadii.lg,
                          ),
                        ),
                      ),
                      onPressed: () =>
                          unawaited(_commitDecision(forgot: false)),
                      icon: const Icon(Icons.check_rounded),
                      label: const Text(
                        '认识',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              if (isWide) ...[
                const SizedBox(height: 10),
                Text(
                  '快捷键：Space 翻面 · ←/A/1 不会 · →/D/2 认识 · S 收藏 · R 朗读 · Z 撤销',
                  style: textTheme.labelSmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      ),
    );
  }

  Widget _buildCompletionView(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final totalOps = _knownInSession + _forgotInSession;
    final accuracy = totalOps == 0 ? 1.0 : _knownInSession / totalOps;
    final accuracyPct = (accuracy * 100).round();
    final forgottenCount = _sessionForgottenIds.length;

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: UiInspectTag(
            page: '抽卡页',
            label: '抽卡完成结算页',
            symbol: '_buildCompletionView',
            file: 'lib/pages/flashcard_page.dart',
            line: 1380,
            child: ExpressiveCard(
              padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 68,
                  height: 68,
                  decoration: BoxDecoration(
                    color: scheme.tertiaryContainer,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.emoji_events_rounded,
                    size: 36,
                    color: scheme.onTertiaryContainer,
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  '本轮抽卡完成！',
                  style: textTheme.headlineSmall?.copyWith(
                    color: scheme.onSurface,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  _sessionTitle,
                  textAlign: TextAlign.center,
                  style: textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 22),
                Row(
                  children: [
                    Text('本轮准确率', style: textTheme.labelLarge),
                    const Spacer(),
                    Text(
                      '$accuracyPct%',
                      style: textTheme.titleLarge?.copyWith(
                        color: scheme.primary,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                M3WavyLinearProgressIndicator(value: accuracy, height: 12),
                const SizedBox(height: 20),
                Row(
                  children: [
                    Expanded(
                      child: _SummaryMetricTile(
                        label: '认识',
                        value: '$_knownInSession',
                        bg: scheme.tertiaryContainer.withValues(alpha: 0.65),
                        fg: scheme.onTertiaryContainer,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _SummaryMetricTile(
                        label: '不会次数',
                        value: '$_forgotInSession',
                        bg: scheme.errorContainer.withValues(alpha: 0.7),
                        fg: scheme.onErrorContainer,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _SummaryMetricTile(
                        label: '本轮错词',
                        value: '$forgottenCount',
                        bg: scheme.secondaryContainer,
                        fg: scheme.onSecondaryContainer,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 24),
                if (forgottenCount > 0) ...[
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: _restartWithForgotten,
                      icon: const Icon(Icons.replay_rounded),
                      label: Text('再刷本轮不会的 $forgottenCount 个词'),
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
                if (_undoStack.isNotEmpty) ...[
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.tonalIcon(
                      onPressed: _undoLast,
                      icon: const Icon(Icons.undo_rounded),
                      label: const Text('撤销最后一张 (Z)'),
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('返回词库'),
                  ),
                ),
              ],
            ),
          ),
          ),
        ),
      ),
    );
  }
}

class _ModeTogglePill extends StatelessWidget {
  const _ModeTogglePill({
    required this.label,
    required this.icon,
    required this.active,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final bg = active ? scheme.primaryContainer : scheme.surfaceContainerHigh;
    final fg = active ? scheme.onPrimaryContainer : scheme.onSurfaceVariant;

    return UiInspectTag(
      page: '抽卡页',
      label: '模式快捷开关胶囊 ($label)',
      symbol: '_ModeTogglePill',
      file: 'lib/pages/flashcard_page.dart',
      line: 1502,
      child: Material(
        color: bg,
        shape: const StadiumBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 15, color: fg),
                const SizedBox(width: 5),
                Text(
                  label,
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

class _SummaryMetricTile extends StatelessWidget {
  const _SummaryMetricTile({
    required this.label,
    required this.value,
    required this.bg,
    required this.fg,
  });

  final String label;
  final String value;
  final Color bg;
  final Color fg;

  @override
  Widget build(BuildContext context) {
    return UiInspectTag(
      page: '抽卡页',
      label: '结算指标小卡 ($label)',
      symbol: '_SummaryMetricTile',
      file: 'lib/pages/flashcard_page.dart',
      line: 1550,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 10),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(ExpressiveRadii.md),
        ),
        child: Column(
          children: [
            Text(
              value,
              style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                color: fg,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(color: fg),
            ),
          ],
        ),
      ),
    );
  }
}
