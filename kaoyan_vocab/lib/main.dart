import 'dart:async';

import 'package:dynamic_color/dynamic_color.dart';
import 'package:flutter/material.dart';

import 'pages/courses_page.dart';
import 'pages/review_hub_page.dart';
import 'pages/settings_sync_page.dart';
import 'pages/stats_page.dart';
import 'services/sync_service.dart';
import 'services/tts_service.dart';
import 'services/vocab_store.dart';
import 'theme/expressive_theme.dart';
import 'widgets/expressive_components.dart';
import 'widgets/ui_inspector.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const KaoyanVocabApp());
}

class KaoyanVocabApp extends StatefulWidget {
  const KaoyanVocabApp({super.key, this.store, this.tts});

  final VocabStore? store;
  final TtsService? tts;

  @override
  State<KaoyanVocabApp> createState() => _KaoyanVocabAppState();
}

class _KaoyanVocabAppState extends State<KaoyanVocabApp>
    with WidgetsBindingObserver {
  late final VocabStore _store;
  late final TtsService _tts;
  late final bool _ownsStore;
  late final bool _ownsTts;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _ownsStore = widget.store == null;
    _ownsTts = widget.tts == null;
    _store = widget.store ?? VocabStore();
    _tts = widget.tts ?? TtsService();
    unawaited(_store.initialize());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.detached) {
      _store.flushRealtimeSync();
    } else if (state == AppLifecycleState.resumed) {
      if (_store.initialized &&
          _store.syncConfig.isConfigured &&
          _store.syncConfig.autoSyncRealtime &&
          !_store.isSyncing) {
        unawaited(_store.syncNow(silent: true));
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (_ownsStore) {
      _store.dispose();
    }
    if (_ownsTts) {
      unawaited(_tts.dispose());
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return DynamicColorBuilder(
      builder: (lightDynamic, darkDynamic) {
        return ListenableBuilder(
          listenable: _store,
          builder: (context, _) {
            final settings = _store.settings;
            return MaterialApp(
              title: '考研词卡',
              debugShowCheckedModeBanner: false,
              themeMode: settings.themeMode,
              theme: ExpressiveTheme.buildTheme(
                palette: settings.palette,
                brightness: Brightness.light,
                dynamicScheme: lightDynamic,
                useDynamicColor: settings.useDynamicColor,
              ),
              darkTheme: ExpressiveTheme.buildTheme(
                palette: settings.palette,
                brightness: Brightness.dark,
                dynamicScheme: darkDynamic,
                useDynamicColor: settings.useDynamicColor,
              ),
              builder: (context, child) {
                final mq = MediaQuery.of(context);
                final w = mq.size.width;
                final double desktopFactor;
                if (w >= 1600) {
                  desktopFactor = 1.18;
                } else if (w >= 1200) {
                  desktopFactor = 1.12;
                } else if (w >= 840) {
                  desktopFactor = 1.06;
                } else {
                  desktopFactor = 1.0;
                }
                if (child == null) {
                  return const SizedBox.shrink();
                }
                final Widget scaled = desktopFactor == 1.0
                    ? child
                    : MediaQuery(
                        data: mq.copyWith(
                          textScaler: TextScaler.linear(
                            mq.textScaler.scale(1.0) * desktopFactor,
                          ),
                        ),
                        child: child,
                      );
                return UiInspectorOverlay(child: scaled);
              },
              home: _HomeShell(store: _store, tts: _tts),
            );
          },
        );
      },
    );
  }
}

class _HomeShell extends StatefulWidget {
  const _HomeShell({required this.store, required this.tts});

  final VocabStore store;
  final TtsService tts;

  @override
  State<_HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<_HomeShell> {
  int _tabIndex = 0;
  bool _checkedPairingFragment = false;

  @override
  void initState() {
    super.initState();
    widget.store.addListener(_onStoreChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) => _checkPairingLink());
  }

  @override
  void dispose() {
    widget.store.removeListener(_onStoreChanged);
    super.dispose();
  }

  void _onStoreChanged() {
    if (widget.store.initialized && !_checkedPairingFragment) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _checkPairingLink());
    }
  }

  Future<void> _checkPairingLink() async {
    if (!mounted || _checkedPairingFragment || !widget.store.initialized) {
      return;
    }
    _checkedPairingFragment = true;

    final fragment = Uri.base.fragment;
    if (!fragment.contains('pair=')) return;

    final decoded = SyncService.decodePairingCode(fragment);
    if (decoded == null) return;

    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        return UiInspectTag(
          page: '全局弹窗',
          label: '配对链接导入确认弹窗',
          symbol: '_HomeShellState._checkPairingLink',
          file: 'lib/main.dart',
          line: 167,
          child: AlertDialog(
            title: const Text('导入同步配置'),
            content: Text('检测到「${decoded.provider.label}」配对链接，立即导入并同步？'),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(ctx).pop(true),
                child: const Text('导入'),
              ),
            ],
          ),
        );
      },
    );

    if (confirm != true || !mounted) return;
    final applied = await widget.store.applyPairingCode(fragment);
    if (!mounted) return;
    if (applied) {
      final result = await widget.store.syncNow();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(result.message)),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.store,
      builder: (context, _) {
        final destinations = [
          const ExpressiveNavDestination(
            kind: ExpressiveNavTabKind.courses,
            label: '课程',
          ),
          const ExpressiveNavDestination(
            kind: ExpressiveNavTabKind.review,
            label: '词本',
          ),
          const ExpressiveNavDestination(
            kind: ExpressiveNavTabKind.stats,
            label: '统计',
          ),
          const ExpressiveNavDestination(
            kind: ExpressiveNavTabKind.sync,
            label: '同步',
          ),
        ];

        final pages = [
          CoursesPage(store: widget.store, tts: widget.tts),
          ReviewHubPage(
            store: widget.store,
            tts: widget.tts,
            isActive: _tabIndex == 1,
          ),
          StatsPage(store: widget.store, tts: widget.tts),
          SettingsSyncPage(store: widget.store, tts: widget.tts),
        ];

        return ExpressiveNavShell(
          destinations: destinations,
          currentIndex: _tabIndex,
          onDestinationSelected: (i) {
            if (i == _tabIndex) return;
            final prev = _tabIndex;
            setState(() => _tabIndex = i);
            widget.store.logInteraction(
              type: 'tab_switch',
              source: destinations[i].kind.name,
              meta: {
                'from': destinations[prev].kind.name,
                'to': destinations[i].kind.name,
              },
            );
          },
          pages: pages,
        );
      },
    );
  }
}
