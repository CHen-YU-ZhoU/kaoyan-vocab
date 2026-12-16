import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

/// Enabled only when compiled with `--dart-define=INSPECT_UI=true`.
/// In normal Android/Web builds this is `false` so all inspector wrappers
/// compile down to zero-overhead pass-throughs.
const bool kUiInspectorEnabled = bool.fromEnvironment(
  'INSPECT_UI',
  defaultValue: false,
);

class UiInspectInfo {
  const UiInspectInfo({
    required this.page,
    required this.label,
    required this.symbol,
    required this.file,
    this.line,
    this.layer = 0,
  });

  /// Human-readable page or shell name, e.g. '课程页'.
  final String page;

  /// Human-readable UI region name, e.g. '课时操作药丸'.
  final String label;

  /// Dart method or widget class name, e.g. '_LessonActionPill' or '_buildHeroCard'.
  final String symbol;

  /// Relative source file path inside `kaoyan_vocab/`.
  final String file;

  /// Approximate starting line number in [file].
  final int? line;

  /// Higher layer wins over lower layer when visually overlapping (e.g. sticky
  /// header or FAB over scrolled list items).
  final int layer;

  String get fileLocation => line != null ? '$file:$line' : file;

  /// Full self-contained reference suitable for pasting directly into chat.
  String get fullReference => '$page > $label（$symbol · $fileLocation）';
}

class _UiInspectEntry {
  _UiInspectEntry({
    required this.context,
    required this.info,
    required this.depth,
    required this.effectiveLayer,
    required this.visible,
  });

  final BuildContext context;
  UiInspectInfo info;
  int depth;
  int effectiveLayer;
  bool visible;
}

class _UiInspectMatch {
  const _UiInspectMatch({
    required this.entry,
    required this.rect,
  });

  final _UiInspectEntry entry;
  final Rect rect;
}

class _UiInspectRegistry extends ChangeNotifier {
  final Set<_UiInspectEntry> _entries = {};

  void register(_UiInspectEntry entry) {
    _entries.add(entry);
  }

  void unregister(_UiInspectEntry entry) {
    _entries.remove(entry);
  }

  Rect? resolveVisibleRect(BuildContext ctx) {
    if (!ctx.mounted) return null;
    if (!TickerMode.valuesOf(ctx).enabled) return null;

    final route = ModalRoute.of(ctx);
    if (route != null && !route.isCurrent) return null;

    final ro = ctx.findRenderObject();
    if (ro is! RenderBox || !ro.attached || !ro.hasSize) return null;
    if (ro.size.width <= 1 || ro.size.height <= 1) return null;

    RenderObject child = ro;
    RenderObject? p = ro.parent;
    while (p != null) {
      if (p is RenderOffstage && p.offstage) return null;
      if (p is RenderOpacity && p.opacity <= 0.01) return null;
      if (p is RenderAnimatedOpacity && p.opacity.value <= 0.01) return null;
      if (p is RenderIndexedStack) {
        var idx = 0;
        RenderBox? c = p.firstChild;
        while (c != null && c != child) {
          c = p.childAfter(c);
          idx++;
        }
        if (c != child || p.index != idx) return null;
      }
      if (p is RenderBox && !p.hasSize) return null;
      child = p;
      p = p.parent;
    }

    try {
      final topLeft = ro.localToGlobal(Offset.zero);
      final bottomRight = ro.localToGlobal(ro.size.bottomRight(Offset.zero));
      final rect = Rect.fromPoints(topLeft, bottomRight);
      if (rect.width <= 1 || rect.height <= 1 || !rect.isFinite) return null;
      return rect;
    } catch (_) {
      return null;
    }
  }

  /// Returns all visible matching entries containing [globalPosition], sorted
  /// from outermost ancestor (index 0) to innermost winning target (last).
  List<_UiInspectMatch> hitTest(Offset globalPosition) {
    final matches = <_UiInspectMatch>[];
    for (final entry in _entries.toList()) {
      if (!entry.visible) continue;
      final rect = resolveVisibleRect(entry.context);
      if (rect == null) continue;
      if (rect.contains(globalPosition)) {
        matches.add(_UiInspectMatch(entry: entry, rect: rect));
      }
    }
    if (matches.isEmpty) return const [];

    // Primary sort: effectiveLayer asc, depth asc, area desc (so last is highest layer,
    // deepest child, smallest area).
    matches.sort((a, b) {
      final layerCmp = a.entry.effectiveLayer.compareTo(b.entry.effectiveLayer);
      if (layerCmp != 0) return layerCmp;
      final depthCmp = a.entry.depth.compareTo(b.entry.depth);
      if (depthCmp != 0) return depthCmp;
      final areaA = a.rect.width * a.rect.height;
      final areaB = b.rect.width * b.rect.height;
      return areaB.compareTo(areaA);
    });

    // Keep only matches belonging to the winning top layer so scrolled-under
    // items do not pollute the breadcrumb of a sticky header or FAB.
    final topLayer = matches.last.entry.effectiveLayer;
    final topMatches =
        matches.where((m) => m.entry.effectiveLayer == topLayer).toList();

    // Deduplicate identical symbols in case a wrapper and child share text.
    final deduped = <_UiInspectMatch>[];
    for (final m in topMatches) {
      if (deduped.isNotEmpty &&
          deduped.last.entry.info.symbol == m.entry.info.symbol &&
          deduped.last.entry.info.label == m.entry.info.label) {
        deduped[deduped.length - 1] = m;
      } else {
        deduped.add(m);
      }
    }
    return deduped;
  }
}

final _UiInspectRegistry _globalInspectRegistry = _UiInspectRegistry();

class _UiInspectDepth extends InheritedWidget {
  const _UiInspectDepth({
    required this.depth,
    required this.layer,
    required this.visible,
    required super.child,
  });

  final int depth;
  final int layer;
  final bool visible;

  static ({int depth, int layer, bool visible}) of(BuildContext context) {
    final w = context.dependOnInheritedWidgetOfExactType<_UiInspectDepth>();
    return (
      depth: w?.depth ?? 0,
      layer: w?.layer ?? 0,
      visible: w?.visible ?? true,
    );
  }

  @override
  bool updateShouldNotify(covariant _UiInspectDepth oldWidget) =>
      oldWidget.depth != depth ||
      oldWidget.layer != layer ||
      oldWidget.visible != visible;
}

/// Explicitly marks a subtree (such as an inactive tab in an IndexedStack) as
/// hidden from UI inspection.
class UiInspectVisibility extends StatelessWidget {
  const UiInspectVisibility({
    super.key,
    required this.visible,
    required this.child,
  });

  final bool visible;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!kUiInspectorEnabled) return child;
    final parent = _UiInspectDepth.of(context);
    return _UiInspectDepth(
      depth: parent.depth,
      layer: parent.layer,
      visible: parent.visible && visible,
      child: child,
    );
  }
}

/// Marks a widget subtree with its UI region metadata for the interactive
/// web component inspector. Has zero runtime overhead when [kUiInspectorEnabled]
/// is `false`.
class UiInspectTag extends StatelessWidget {
  const UiInspectTag({
    super.key,
    required this.page,
    required this.label,
    required this.symbol,
    required this.file,
    this.line,
    this.layer = 0,
    required this.child,
  });

  final String page;
  final String label;
  final String symbol;
  final String file;
  final int? line;
  final int layer;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!kUiInspectorEnabled) return child;
    return _UiInspectTagActive(
      info: UiInspectInfo(
        page: page,
        label: label,
        symbol: symbol,
        file: file,
        line: line,
        layer: layer,
      ),
      child: child,
    );
  }
}

class _UiInspectTagActive extends StatefulWidget {
  const _UiInspectTagActive({
    required this.info,
    required this.child,
  });

  final UiInspectInfo info;
  final Widget child;

  @override
  State<_UiInspectTagActive> createState() => _UiInspectTagActiveState();
}

class _UiInspectTagActiveState extends State<_UiInspectTagActive> {
  _UiInspectEntry? _entry;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final parent = _UiInspectDepth.of(context);
    final depth = parent.depth + 1;
    final effectiveLayer =
        widget.info.layer > parent.layer ? widget.info.layer : parent.layer;
    if (_entry == null) {
      _entry = _UiInspectEntry(
        context: context,
        info: widget.info,
        depth: depth,
        effectiveLayer: effectiveLayer,
        visible: parent.visible,
      );
      _globalInspectRegistry.register(_entry!);
    } else {
      _entry!
        ..info = widget.info
        ..depth = depth
        ..effectiveLayer = effectiveLayer
        ..visible = parent.visible;
    }
  }

  @override
  void didUpdateWidget(covariant _UiInspectTagActive oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_entry != null) {
      final parent = _UiInspectDepth.of(context);
      _entry!
        ..info = widget.info
        ..effectiveLayer =
            widget.info.layer > parent.layer ? widget.info.layer : parent.layer
        ..visible = parent.visible;
    }
  }

  @override
  void dispose() {
    if (_entry != null) {
      _globalInspectRegistry.unregister(_entry!);
      _entry = null;
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final parent = _UiInspectDepth.of(context);
    final depth = parent.depth + 1;
    final effectiveLayer =
        widget.info.layer > parent.layer ? widget.info.layer : parent.layer;
    return _UiInspectDepth(
      depth: depth,
      layer: effectiveLayer,
      visible: parent.visible,
      child: widget.child,
    );
  }
}

/// Global overlay placed inside `MaterialApp.builder`.
/// Provides live hover highlighting, floating component label, nested
/// breadcrumbs, click-to-copy pick mode, right-click / `C` quick copy,
/// and a collapsible dock.
class UiInspectorOverlay extends StatefulWidget {
  const UiInspectorOverlay({
    super.key,
    required this.child,
  });

  final Widget child;

  @override
  State<UiInspectorOverlay> createState() => _UiInspectorOverlayState();
}

class _UiInspectorOverlayState extends State<UiInspectorOverlay> {
  final GlobalKey _dockKey = GlobalKey();
  final GlobalKey _viewportKey = GlobalKey();
  bool _enabled = true;
  bool _pickToCopyMode = false;
  bool _locked = false;
  bool _dockAtTop = false;
  bool _collapsed = false;

  List<_UiInspectMatch> _chain = const [];
  int _selectedIdx = -1;
  Offset _lastPointer = Offset.zero;

  String? _toastMessage;
  Timer? _toastTimer;

  _UiInspectMatch? get _activeMatch {
    if (_chain.isEmpty || _selectedIdx < 0 || _selectedIdx >= _chain.length) {
      return null;
    }
    final candidate = _chain[_selectedIdx];
    if (!candidate.entry.visible) return null;
    final liveRect = _globalInspectRegistry.resolveVisibleRect(
      candidate.entry.context,
    );
    if (liveRect == null) return null;
    return _UiInspectMatch(entry: candidate.entry, rect: liveRect);
  }

  @override
  void initState() {
    super.initState();
    if (kUiInspectorEnabled) {
      HardwareKeyboard.instance.addHandler(_handleHardwareKey);
      if (kIsWeb) {
        unawaited(BrowserContextMenu.disableContextMenu());
      }
    }
  }

  @override
  void dispose() {
    _toastTimer?.cancel();
    if (kUiInspectorEnabled) {
      HardwareKeyboard.instance.removeHandler(_handleHardwareKey);
      if (kIsWeb) {
        unawaited(BrowserContextMenu.enableContextMenu());
      }
    }
    super.dispose();
  }

  bool _isEditableFocused() {
    final focus = FocusManager.instance.primaryFocus;
    final ctx = focus?.context;
    if (ctx == null) return false;
    return ctx.widget is EditableText ||
        ctx.findAncestorWidgetOfExactType<EditableText>() != null;
  }

  bool _handleHardwareKey(KeyEvent event) {
    if (!_enabled || event is! KeyDownEvent) return false;
    if (_isEditableFocused()) return false;

    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.keyC &&
        !HardwareKeyboard.instance.isControlPressed &&
        !HardwareKeyboard.instance.isMetaPressed) {
      final active = _activeMatch;
      if (active != null) {
        unawaited(_copyText(
          active.entry.info.symbol,
          toast: '已复制组件名：${active.entry.info.symbol}',
        ));
        return true;
      }
    } else if (key == LogicalKeyboardKey.keyX &&
        !HardwareKeyboard.instance.isControlPressed &&
        !HardwareKeyboard.instance.isMetaPressed) {
      final active = _activeMatch;
      if (active != null) {
        unawaited(_copyText(
          active.entry.info.fullReference,
          toast: '已复制完整定位：${active.entry.info.label}',
        ));
        return true;
      }
    } else if (key == LogicalKeyboardKey.keyL) {
      if (_chain.isNotEmpty) {
        setState(() => _locked = !_locked);
        _showToast(_locked ? '已锁定当前区域（按 L 解锁）' : '已解除锁定');
        return true;
      }
    } else if (key == LogicalKeyboardKey.bracketLeft && _chain.length > 1) {
      setState(() {
        _locked = true;
        _selectedIdx = (_selectedIdx - 1).clamp(0, _chain.length - 1);
      });
      return true;
    } else if (key == LogicalKeyboardKey.bracketRight && _chain.length > 1) {
      setState(() {
        _locked = true;
        _selectedIdx = (_selectedIdx + 1).clamp(0, _chain.length - 1);
      });
      return true;
    }
    return false;
  }

  bool _isPointInsideDock(Offset globalPos) {
    try {
      final ro = _dockKey.currentContext?.findRenderObject();
      if (ro is! RenderBox || !ro.attached || !ro.hasSize) return false;
      final rect = ro.localToGlobal(Offset.zero) & ro.size;
      return rect.inflate(4).contains(globalPos);
    } catch (_) {
      return false;
    }
  }

  void _updateHover(Offset globalPos, {bool force = false}) {
    _lastPointer = globalPos;
    if (!_enabled || (_locked && !force)) return;
    if (_isPointInsideDock(globalPos)) return;

    final hits = _globalInspectRegistry.hitTest(globalPos);
    final prevTarget = _activeMatch?.entry;
    final nextTarget = hits.isNotEmpty ? hits.last.entry : null;
    if (prevTarget == nextTarget && hits.length == _chain.length) {
      return;
    }
    setState(() {
      _chain = hits;
      _selectedIdx = hits.isEmpty ? -1 : hits.length - 1;
    });
  }

  Future<void> _copyText(String text, {required String toast}) async {
    await Clipboard.setData(ClipboardData(text: text));
    HapticFeedback.selectionClick();
    _showToast(toast);
  }

  void _showToast(String message) {
    _toastTimer?.cancel();
    if (!mounted) return;
    setState(() => _toastMessage = message);
    _toastTimer = Timer(const Duration(milliseconds: 2200), () {
      if (mounted) {
        setState(() => _toastMessage = null);
      }
    });
  }

  void _handlePointerDown(PointerDownEvent event) {
    if (!_enabled) return;
    if (_isPointInsideDock(event.position)) return;

    // Right-click: select, lock/copy immediately without triggering browser menu
    if (event.buttons == kSecondaryMouseButton) {
      final hits = _globalInspectRegistry.hitTest(event.position);
      if (hits.isNotEmpty) {
        final target = hits.last;
        setState(() {
          _chain = hits;
          _selectedIdx = hits.length - 1;
          _locked = true;
        });
        unawaited(_copyText(
          target.entry.info.fullReference,
          toast: '已锁定并复制：${target.entry.info.symbol}',
        ));
      }
      return;
    }

    // Alt + Left-click: quick copy symbol
    if (event.buttons == kPrimaryMouseButton &&
        HardwareKeyboard.instance.isAltPressed) {
      final hits = _globalInspectRegistry.hitTest(event.position);
      if (hits.isNotEmpty) {
        final target = hits.last;
        setState(() {
          _chain = hits;
          _selectedIdx = hits.length - 1;
        });
        unawaited(_copyText(
          target.entry.info.symbol,
          toast: '已复制组件名：${target.entry.info.symbol}',
        ));
      }
    }
  }

  Rect _toViewportLocal(Rect globalRect) {
    try {
      final ro = _viewportKey.currentContext?.findRenderObject();
      if (ro is RenderBox && ro.attached && ro.hasSize) {
        final tl = ro.globalToLocal(globalRect.topLeft);
        final br = ro.globalToLocal(globalRect.bottomRight);
        return Rect.fromPoints(tl, br);
      }
    } catch (_) {}
    return globalRect;
  }

  Size _viewportSize(Size fallback) {
    try {
      final ro = _viewportKey.currentContext?.findRenderObject();
      if (ro is RenderBox && ro.attached && ro.hasSize) {
        return ro.size;
      }
    } catch (_) {}
    return fallback;
  }

  @override
  Widget build(BuildContext context) {
    if (!kUiInspectorEnabled) return widget.child;

    final scheme = Theme.of(context).colorScheme;
    final active = _enabled ? _activeMatch : null;
    final screen = MediaQuery.sizeOf(context);
    final viewportSize = _viewportSize(screen);
    final localRect = active != null ? _toViewportLocal(active.rect) : null;

    final appViewport = Expanded(
      child: ClipRect(
        key: _viewportKey,
        child: Listener(
          behavior: HitTestBehavior.translucent,
          onPointerHover: (e) => _updateHover(e.position),
          onPointerMove: (e) => _updateHover(e.position),
          onPointerDown: _handlePointerDown,
          onPointerSignal: (_) {
            if (_enabled && _chain.isNotEmpty) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (!mounted) return;
                if (_locked) {
                  setState(() {});
                } else {
                  _updateHover(_lastPointer, force: true);
                }
              });
            }
          },
          child: Stack(
            fit: StackFit.expand,
            children: [
              widget.child,

              // Pick-to-copy shield: intercepts left-clicks so clicking ANY
              // highlighted region copies its component name without triggering
              // underlying app buttons.
              if (_enabled && _pickToCopyMode)
                Positioned.fill(
                  child: MouseRegion(
                    cursor: SystemMouseCursors.copy,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTapDown: (details) {
                        final hits = _globalInspectRegistry.hitTest(
                          details.globalPosition,
                        );
                        if (hits.isNotEmpty) {
                          final target = hits.last;
                          setState(() {
                            _chain = hits;
                            _selectedIdx = hits.length - 1;
                            _locked = true;
                          });
                          unawaited(_copyText(
                            target.entry.info.fullReference,
                            toast: '已复制：${target.entry.info.symbol}',
                          ));
                        }
                      },
                      child: const SizedBox.expand(),
                    ),
                  ),
                ),

              // Highlight box & attached floating label (in viewport-local coords)
              if (active != null && localRect != null) ...[
                Positioned.fromRect(
                  rect: localRect,
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: (_locked
                                ? const Color(0xFF008970)
                                : scheme.primary)
                            .withValues(alpha: 0.11),
                        border: Border.all(
                          color: _locked
                              ? const Color(0xFF008970)
                              : scheme.primary,
                          width: 2,
                        ),
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                  ),
                ),
                _buildFloatingTag(context, active.entry.info, localRect, viewportSize),
              ],
            ],
          ),
        ),
      ),
    );

    final dockBar = KeyedSubtree(
      key: _dockKey,
      child: _buildInspectorDock(context, active),
    );

    return ColoredBox(
      color: const Color(0xFF10161E),
      child: Column(
        children: _dockAtTop
            ? [dockBar, appViewport]
            : [appViewport, dockBar],
      ),
    );
  }

  Widget _buildFloatingTag(
    BuildContext context,
    UiInspectInfo info,
    Rect localRect,
    Size viewport,
  ) {
    final accent = _locked
        ? const Color(0xFF008970)
        : Theme.of(context).colorScheme.primary;
    final placeAbove = localRect.top >= 40;
    final top = placeAbove
        ? (localRect.top - 32).clamp(6.0, (viewport.height - 38).clamp(6.0, viewport.height))
        : (localRect.bottom + 6).clamp(6.0, (viewport.height - 38).clamp(6.0, viewport.height));
    final alignRight = localRect.center.dx > viewport.width * 0.55;
    final maxTagW = (viewport.width - 16).clamp(160.0, 520.0);
    final maxEdge = (viewport.width - 168).clamp(8.0, viewport.width);

    return Positioned(
      left: alignRight ? null : localRect.left.clamp(8.0, maxEdge),
      right: alignRight
          ? (viewport.width - localRect.right).clamp(8.0, maxEdge)
          : null,
      top: top,
      child: IgnorePointer(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxTagW),
          child: Material(
            color: const Color(0xFF141B24).withValues(alpha: 0.94),
            elevation: 6,
            shadowColor: Colors.black45,
            borderRadius: BorderRadius.circular(9),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(9),
                border: Border.all(
                  color: accent.withValues(alpha: 0.85),
                  width: 1.2,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 7,
                    height: 7,
                    decoration: BoxDecoration(
                      color: accent,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 7),
                  Flexible(
                    child: Text(
                      info.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        decoration: TextDecoration.none,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 1.5,
                      ),
                      decoration: BoxDecoration(
                        color: accent.withValues(alpha: 0.25),
                        borderRadius: BorderRadius.circular(5),
                      ),
                      child: Text(
                        info.symbol,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Color(0xFF8FCEFF),
                          fontSize: 11.5,
                          fontFamily: 'monospace',
                          fontWeight: FontWeight.w700,
                          decoration: TextDecoration.none,
                        ),
                      ),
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

  Widget _buildInspectorDock(BuildContext context, _UiInspectMatch? active) {
    final scheme = Theme.of(context).colorScheme;
    final info = active?.entry.info;

    final borderSide = BorderSide(
      color: (_locked ? const Color(0xFF5ADBBF) : scheme.primary)
          .withValues(alpha: 0.45),
      width: 1,
    );

    if (_collapsed) {
      return Material(
        color: const Color(0xFF141B24),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          decoration: BoxDecoration(
            border: Border(
              top: _dockAtTop ? BorderSide.none : borderSide,
              bottom: _dockAtTop ? borderSide : BorderSide.none,
            ),
          ),
          child: Row(
            children: [
              Icon(
                Icons.troubleshoot_rounded,
                size: 15,
                color: _enabled ? const Color(0xFF5ADBBF) : Colors.white54,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  info != null
                      ? '组件审查：${info.page} · ${info.label} (${info.symbol})'
                      : '组件审查面板（已收起）',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white70,
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              if (info != null) ...[
                _DockCopyButton(
                  label: '复制 (C)',
                  primary: false,
                  onTap: () => unawaited(_copyText(
                    info.symbol,
                    toast: '已复制：${info.symbol}',
                  )),
                ),
                const SizedBox(width: 6),
              ],
              _DockCompactTextBtn(
                icon: _dockAtTop
                    ? Icons.keyboard_arrow_down_rounded
                    : Icons.keyboard_arrow_up_rounded,
                label: '展开',
                onTap: () => setState(() => _collapsed = false),
              ),
            ],
          ),
        ),
      );
    }

    return Material(
      color: const Color(0xFF141B24),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(14, 8, 14, 9),
        decoration: BoxDecoration(
          border: Border(
            top: _dockAtTop ? BorderSide.none : borderSide,
            bottom: _dockAtTop ? borderSide : BorderSide.none,
          ),
        ),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1360),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Top row: mode switches + toast + dock position/collapse controls
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  alignment: WrapAlignment.spaceBetween,
                  children: [
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        _DockPillButton(
                          icon: _enabled
                              ? Icons.visibility_rounded
                              : Icons.visibility_off_rounded,
                          label: _enabled ? '审查：开' : '审查：关',
                          active: _enabled,
                          activeColor: const Color(0xFF008970),
                          onTap: () {
                            setState(() {
                              _enabled = !_enabled;
                              if (!_enabled) {
                                _locked = false;
                                _pickToCopyMode = false;
                              }
                            });
                          },
                        ),
                        _DockPillButton(
                          icon: Icons.touch_app_rounded,
                          label: _pickToCopyMode ? '点选即复制：开' : '点选即复制',
                          active: _pickToCopyMode,
                          activeColor: const Color(0xFF006494),
                          onTap: !_enabled
                              ? null
                              : () => setState(
                                    () => _pickToCopyMode = !_pickToCopyMode,
                                  ),
                        ),
                        _DockPillButton(
                          icon: _locked
                              ? Icons.lock_rounded
                              : Icons.lock_open_rounded,
                          label: _locked ? '已锁定' : '锁定 (L)',
                          active: _locked,
                          activeColor: const Color(0xFFD68D0B),
                          onTap: (!_enabled || _chain.isEmpty)
                              ? null
                              : () => setState(() => _locked = !_locked),
                        ),
                      ],
                    ),
                    if (_toastMessage != null)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFF008970).withValues(alpha: 0.28),
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: const Color(0xFF5ADBBF).withValues(alpha: 0.7),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.check_circle_rounded,
                              size: 14,
                              color: Color(0xFF5ADBBF),
                            ),
                            const SizedBox(width: 5),
                            Text(
                              _toastMessage!,
                              style: const TextStyle(
                                color: Color(0xFFB5FFEE),
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _DockCompactTextBtn(
                          icon: _dockAtTop
                              ? Icons.vertical_align_bottom_rounded
                              : Icons.vertical_align_top_rounded,
                          label: _dockAtTop ? '置底' : '置顶',
                          onTap: () => setState(() => _dockAtTop = !_dockAtTop),
                        ),
                        const SizedBox(width: 6),
                        _DockCompactTextBtn(
                          icon: _dockAtTop
                              ? Icons.keyboard_arrow_up_rounded
                              : Icons.keyboard_arrow_down_rounded,
                          label: '收起',
                          onTap: () => setState(() => _collapsed = true),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 7),

                // Main info + Copy buttons
                if (info == null)
                  const Text(
                    '将鼠标悬停在页面任意区域即可查看对应方法 / 组件类 · 右键或按 C 键一键复制 · 开启「点选即复制」可左键直接复制',
                    style: TextStyle(color: Colors.white70, fontSize: 12),
                  )
                else ...[
                  if (_chain.length > 1) ...[
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (var i = 0; i < _chain.length; i++) ...[
                            if (i > 0)
                              const Padding(
                                padding: EdgeInsets.symmetric(horizontal: 4),
                                child: Icon(
                                  Icons.chevron_right_rounded,
                                  size: 14,
                                  color: Colors.white38,
                                ),
                              ),
                            InkWell(
                              borderRadius: BorderRadius.circular(6),
                              onTap: () {
                                setState(() {
                                  _locked = true;
                                  _selectedIdx = i;
                                });
                              },
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 2.5,
                                ),
                                decoration: BoxDecoration(
                                  color: i == _selectedIdx
                                      ? const Color(0xFF006494)
                                      : Colors.white.withValues(alpha: 0.08),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  '${_chain[i].entry.info.label} (${_chain[i].entry.info.symbol})',
                                  style: TextStyle(
                                    color: i == _selectedIdx
                                        ? Colors.white
                                        : Colors.white70,
                                    fontSize: 11.5,
                                    fontWeight: i == _selectedIdx
                                        ? FontWeight.w600
                                        : FontWeight.w400,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 6),
                  ],
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    alignment: WrapAlignment.spaceBetween,
                    children: [
                      Wrap(
                        spacing: 7,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              info.page,
                              style: const TextStyle(
                                color: Colors.white70,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          Text(
                            info.label,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2.5,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFF004B70),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              info.symbol,
                              style: const TextStyle(
                                color: Color(0xFF9BE0FF),
                                fontFamily: 'monospace',
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          Text(
                            info.fileLocation,
                            style: const TextStyle(
                              color: Colors.white54,
                              fontFamily: 'monospace',
                              fontSize: 11.5,
                            ),
                          ),
                        ],
                      ),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _DockCopyButton(
                            label: '复制组件名 (C)',
                            primary: false,
                            onTap: () => unawaited(_copyText(
                              info.symbol,
                              toast: '已复制：${info.symbol}',
                            )),
                          ),
                          const SizedBox(width: 6),
                          _DockCopyButton(
                            label: '复制完整定位',
                            primary: true,
                            onTap: () => unawaited(_copyText(
                              info.fullReference,
                              toast: '已复制完整定位：${info.label}',
                            )),
                          ),
                        ],
                      ),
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

class _DockPillButton extends StatelessWidget {
  const _DockPillButton({
    required this.icon,
    required this.label,
    required this.active,
    required this.activeColor,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool active;
  final Color activeColor;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final bg = active
        ? activeColor
        : Colors.white.withValues(alpha: onTap == null ? 0.05 : 0.10);
    final fg = active
        ? Colors.white
        : (onTap == null ? Colors.white30 : Colors.white70);

    return Material(
      color: bg,
      shape: const StadiumBorder(),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 14, color: fg),
              const SizedBox(width: 5),
              Text(
                label,
                style: TextStyle(
                  color: fg,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DockCopyButton extends StatelessWidget {
  const _DockCopyButton({
    required this.label,
    required this.primary,
    required this.onTap,
  });

  final String label;
  final bool primary;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: primary
          ? const Color(0xFF29B6F6)
          : Colors.white.withValues(alpha: 0.14),
      shape: const StadiumBorder(),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.copy_rounded,
                size: 13.5,
                color: primary ? const Color(0xFF001E30) : Colors.white,
              ),
              const SizedBox(width: 5),
              Text(
                label,
                style: TextStyle(
                  color: primary ? const Color(0xFF001E30) : Colors.white,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DockCompactTextBtn extends StatelessWidget {
  const _DockCompactTextBtn({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white.withValues(alpha: 0.10),
      shape: const StadiumBorder(),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 14, color: Colors.white70),
              const SizedBox(width: 4),
              Text(
                label,
                style: const TextStyle(
                  color: Colors.white70,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
