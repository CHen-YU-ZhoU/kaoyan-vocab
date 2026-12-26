import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../models/vocab_models.dart';
import '../services/sync_service.dart';
import '../services/tts_service.dart';
import '../services/vocab_store.dart';
import '../widgets/expressive_components.dart';
import '../widgets/ui_inspector.dart';

class SettingsSyncPage extends StatefulWidget {
  const SettingsSyncPage({
    super.key,
    required this.store,
    required this.tts,
  });

  final VocabStore store;
  final TtsService tts;

  @override
  State<SettingsSyncPage> createState() => _SettingsSyncPageState();
}

class _SettingsSyncPageState extends State<SettingsSyncPage> {
  late final TextEditingController _gasUrlCtrl;
  late final TextEditingController _gasTokenCtrl;
  late final TextEditingController _ghTokenCtrl;
  late final TextEditingController _ghGistIdCtrl;

  bool _obscureGasToken = true;
  bool _obscureGhToken = true;
  bool _testingConnection = false;

  @override
  void initState() {
    super.initState();
    final cfg = widget.store.syncConfig;
    _gasUrlCtrl = TextEditingController(text: cfg.gasUrl);
    _gasTokenCtrl = TextEditingController(text: cfg.gasToken);
    _ghTokenCtrl = TextEditingController(text: cfg.githubToken);
    _ghGistIdCtrl = TextEditingController(text: cfg.githubGistId);
    widget.store.addListener(_syncControllersFromStore);
  }

  @override
  void dispose() {
    widget.store.removeListener(_syncControllersFromStore);
    _gasUrlCtrl.dispose();
    _gasTokenCtrl.dispose();
    _ghTokenCtrl.dispose();
    _ghGistIdCtrl.dispose();
    super.dispose();
  }

  void _syncControllersFromStore() {
    final cfg = widget.store.syncConfig;
    if (_gasUrlCtrl.text != cfg.gasUrl && cfg.gasUrl.isNotEmpty) {
      _gasUrlCtrl.text = cfg.gasUrl;
    }
    if (_gasTokenCtrl.text != cfg.gasToken && cfg.gasToken.isNotEmpty) {
      _gasTokenCtrl.text = cfg.gasToken;
    }
    if (_ghTokenCtrl.text != cfg.githubToken && cfg.githubToken.isNotEmpty) {
      _ghTokenCtrl.text = cfg.githubToken;
    }
    if (_ghGistIdCtrl.text != cfg.githubGistId &&
        cfg.githubGistId.isNotEmpty) {
      _ghGistIdCtrl.text = cfg.githubGistId;
    }
  }

  void _saveConfigFields({SyncProviderType? provider}) {
    final cur = widget.store.syncConfig;
    widget.store.updateSyncConfig(
      cur.copyWith(
        provider: provider ?? cur.provider,
        gasUrl: _gasUrlCtrl.text.trim(),
        gasToken: _gasTokenCtrl.text.trim(),
        githubToken: _ghTokenCtrl.text.trim(),
        githubGistId: _ghGistIdCtrl.text.trim(),
      ),
    );
  }

  Future<void> _handleTestConnection() async {
    _saveConfigFields();
    setState(() => _testingConnection = true);
    try {
      final res = await widget.store.testSyncConnection();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(res.message)),
      );
    } finally {
      if (mounted) {
        setState(() => _testingConnection = false);
      }
    }
  }

  Future<void> _handleSyncNow() async {
    _saveConfigFields();
    final res = await widget.store.syncNow();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(res.message)),
    );
  }

  Future<void> _showPairingQrDialog() async {
    _saveConfigFields();
    final cfg = widget.store.syncConfig;
    if (!cfg.isConfigured) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请先填写同步配置')),
      );
      return;
    }

    final code = SyncService.encodePairingCode(cfg);
    final shareUrl = SyncService.buildPairingShareUrl(cfg);
    final isWebUrl =
        shareUrl.startsWith('http://') || shareUrl.startsWith('https://');

    await showDialog<void>(
      context: context,
      builder: (ctx) {
        final scheme = Theme.of(ctx).colorScheme;
        final textTheme = Theme.of(ctx).textTheme;
        return UiInspectTag(
          page: '同步与设置页',
          label: '配对二维码弹窗',
          symbol: '_showPairingQrDialog',
          file: 'lib/pages/settings_sync_page.dart',
          line: 114,
          child: AlertDialog(
            title: const Text('配对二维码'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: QrImageView(
                    data: isWebUrl ? shareUrl : code,
                    size: 200,
                    backgroundColor: Colors.white,
                    eyeStyle: const QrEyeStyle(
                      eyeShape: QrEyeShape.circle,
                      color: Color(0xFF001E30),
                    ),
                    dataModuleStyle: const QrDataModuleStyle(
                      dataModuleShape: QrDataModuleShape.circle,
                      color: Color(0xFF001E30),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerLowest,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: SelectableText(
                    code,
                    maxLines: 3,
                    style: textTheme.labelSmall?.copyWith(
                      fontFamily: 'monospace',
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            if (isWebUrl)
              TextButton(
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: shareUrl));
                  if (!ctx.mounted) return;
                  ScaffoldMessenger.of(ctx).showSnackBar(
                    const SnackBar(content: Text('已复制直连链接')),
                  );
                },
                child: const Text('复制链接'),
              ),
            FilledButton.tonal(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: code));
                if (!ctx.mounted) return;
                ScaffoldMessenger.of(ctx).showSnackBar(
                  const SnackBar(content: Text('已复制配对码')),
                );
              },
              child: const Text('复制配对码'),
            ),
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('关闭'),
            ),
          ],
        ),
        );
      },
    );
  }

  Future<void> _showImportPairingDialog() async {
    final ctrl = TextEditingController();
    final clipData = await Clipboard.getData(Clipboard.kTextPlain);
    final clipText = clipData?.text?.trim() ?? '';
    if (SyncService.decodePairingCode(clipText) != null) {
      ctrl.text = clipText;
    }

    if (!mounted) {
      ctrl.dispose();
      return;
    }

    final raw = await showDialog<String>(
      context: context,
      builder: (ctx) => UiInspectTag(
        page: '同步与设置页',
        label: '导入配对码弹窗',
        symbol: '_showImportPairingDialog',
        file: 'lib/pages/settings_sync_page.dart',
        line: 212,
        child: AlertDialog(
          title: const Text('导入配对码'),
          content: TextField(
            controller: ctrl,
            maxLines: 3,
            minLines: 2,
            decoration: const InputDecoration(
              hintText: 'KVSYNC1:... 或配对链接',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () async {
                final data = await Clipboard.getData(Clipboard.kTextPlain);
                if (data?.text != null) {
                  ctrl.text = data!.text!.trim();
                }
              },
              child: const Text('粘贴'),
            ),
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
              child: const Text('导入'),
            ),
          ],
        ),
      ),
    );
    ctrl.dispose();

    if (raw == null || raw.isEmpty || !mounted) return;
    final ok = await widget.store.applyPairingCode(raw);
    if (!mounted) return;
    if (!ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('配对码格式无效')),
      );
      return;
    }
    final res = await widget.store.syncNow();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(res.message)),
    );
  }

  Future<void> _showExportJsonDialog() async {
    final jsonStr = widget.store.exportBackupJson();
    await showDialog<void>(
      context: context,
      builder: (ctx) => UiInspectTag(
        page: '同步与设置页',
        label: '导出 JSON 弹窗',
        symbol: '_showExportJsonDialog',
        file: 'lib/pages/settings_sync_page.dart',
        line: 276,
        child: AlertDialog(
          title: const Text('导出 JSON'),
        content: SizedBox(
          width: 460,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 260),
            child: Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Theme.of(ctx).colorScheme.surfaceContainerLowest,
                borderRadius: BorderRadius.circular(14),
              ),
              child: SingleChildScrollView(
                child: SelectableText(
                  jsonStr,
                  style: Theme.of(ctx).textTheme.bodySmall?.copyWith(
                    fontFamily: 'monospace',
                    fontSize: 11.5,
                  ),
                ),
              ),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('关闭'),
          ),
          FilledButton(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: jsonStr));
              if (!ctx.mounted) return;
              ScaffoldMessenger.of(ctx).showSnackBar(
                const SnackBar(content: Text('已复制 JSON 备份')),
              );
              Navigator.of(ctx).pop();
            },
            child: const Text('复制'),
          ),
        ],
      ),
      ),
    );
  }

  Future<void> _showImportJsonDialog() async {
    final ctrl = TextEditingController();
    var replaceMode = false;

    final result = await showDialog<(String, bool)>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => UiInspectTag(
          page: '同步与设置页',
          label: '导入 JSON 弹窗',
          symbol: '_showImportJsonDialog',
          file: 'lib/pages/settings_sync_page.dart',
          line: 325,
          child: AlertDialog(
            title: const Text('导入 JSON'),
          content: SizedBox(
            width: 460,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: ctrl,
                  maxLines: 6,
                  minLines: 4,
                  decoration: const InputDecoration(hintText: '粘贴备份 JSON'),
                ),
                const SizedBox(height: 8),
                ExpressiveSwitchRow(
                  title: '覆盖本地进度',
                  value: replaceMode,
                  onChanged: (v) => setDialogState(() => replaceMode = v),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () async {
                final data = await Clipboard.getData(Clipboard.kTextPlain);
                if (data?.text != null) {
                  ctrl.text = data!.text!.trim();
                }
              },
              child: const Text('粘贴'),
            ),
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () =>
                  Navigator.of(ctx).pop((ctrl.text.trim(), replaceMode)),
              child: const Text('导入'),
            ),
          ],
        ),
        ),
      ),
    );
    ctrl.dispose();

    if (result == null || result.$1.isEmpty || !mounted) return;
    try {
      final msg = await widget.store.importBackupJson(
        result.$1,
        replace: result.$2,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('导入失败：$e')),
      );
    }
  }

  String _formatTimestamp(int epochMs) {
    if (epochMs <= 0) return '未同步';
    final dt = DateTime.fromMillisecondsSinceEpoch(epochMs);
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(dt.month)}-${two(dt.day)} ${two(dt.hour)}:${two(dt.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.store,
      builder: (context, _) {
        final store = widget.store;
        final cfg = store.syncConfig;
        final settings = store.settings;

        final screenW = MediaQuery.sizeOf(context).width;
        final isWide = screenW >= 900;
        final twoCols = screenW >= 960;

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
                    child: twoCols
                        ? Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    _buildSyncCard(context, store, cfg),
                                    const SizedBox(height: 14),
                                    _buildPairingBackupCard(context, cfg),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    _buildAppearanceCard(context, settings),
                                    const SizedBox(height: 14),
                                    _buildStudyPrefsCard(context, settings),
                                  ],
                                ),
                              ),
                            ],
                          )
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              _buildSyncCard(context, store, cfg),
                              const SizedBox(height: 12),
                              _buildPairingBackupCard(context, cfg),
                              const SizedBox(height: 12),
                              _buildAppearanceCard(context, settings),
                              const SizedBox(height: 12),
                              _buildStudyPrefsCard(context, settings),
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
              child: StickyBlurredPageHeader(title: '同步与设置'),
            ),
          ],
        );
      },
    );
  }

  Widget _buildSyncCard(
    BuildContext context,
    VocabStore store,
    SyncConfig cfg,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return UiInspectTag(
      page: '同步与设置页',
      label: '云同步卡片',
      symbol: '_buildSyncCard',
      file: 'lib/pages/settings_sync_page.dart',
      line: 486,
      child: ExpressiveCard(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text('云同步', style: textTheme.titleMedium),
              const Spacer(),
              TonalPillBadge(
                label: _formatTimestamp(cfg.lastSyncAt),
                compact: true,
                backgroundColor: scheme.surfaceContainerHigh,
                foregroundColor: scheme.onSurfaceVariant,
              ),
            ],
          ),
          const SizedBox(height: 12),
          ExpressiveConnectedGroup<SyncProviderType>(
            compact: true,
            items: const [
              ExpressiveSegmentItem(
                value: SyncProviderType.none,
                label: '仅本地',
              ),
              ExpressiveSegmentItem(
                value: SyncProviderType.googleAppsScript,
                label: 'Drive',
              ),
              ExpressiveSegmentItem(
                value: SyncProviderType.githubGist,
                label: 'Gist',
              ),
            ],
            selectedValue: cfg.provider,
            onChanged: (next) => _saveConfigFields(provider: next),
          ),
          if (cfg.provider == SyncProviderType.googleAppsScript) ...[
            const SizedBox(height: 14),
            TextField(
              controller: _gasUrlCtrl,
              onChanged: (_) => _saveConfigFields(),
              decoration: const InputDecoration(
                labelText: 'Apps Script URL',
                hintText: 'https://script.google.com/.../exec',
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _gasTokenCtrl,
              obscureText: _obscureGasToken,
              onChanged: (_) => _saveConfigFields(),
              decoration: InputDecoration(
                labelText: 'Sync Token',
                suffixIcon: IconButton(
                  onPressed: () =>
                      setState(() => _obscureGasToken = !_obscureGasToken),
                  icon: Icon(
                    _obscureGasToken
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined,
                    size: 20,
                  ),
                ),
              ),
            ),
          ],
          if (cfg.provider == SyncProviderType.githubGist) ...[
            const SizedBox(height: 14),
            TextField(
              controller: _ghTokenCtrl,
              obscureText: _obscureGhToken,
              onChanged: (_) => _saveConfigFields(),
              decoration: InputDecoration(
                labelText: 'GitHub Token (gist)',
                suffixIcon: IconButton(
                  onPressed: () =>
                      setState(() => _obscureGhToken = !_obscureGhToken),
                  icon: Icon(
                    _obscureGhToken
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined,
                    size: 20,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _ghGistIdCtrl,
              onChanged: (_) => _saveConfigFields(),
              decoration: const InputDecoration(
                labelText: 'Gist ID（可选）',
              ),
            ),
          ],
          if (cfg.provider != SyncProviderType.none) ...[
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: (_testingConnection || store.isSyncing)
                        ? null
                        : () => unawaited(_handleTestConnection()),
                    child: Text(_testingConnection ? '测试中...' : '测试连接'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton(
                    onPressed: (store.isSyncing || !cfg.isConfigured)
                        ? null
                        : () => unawaited(_handleSyncNow()),
                    child: Text(store.isSyncing ? '同步中...' : '立即同步'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            ExpressiveSwitchRow(
              title: '实时自动同步',
              value: cfg.autoSyncRealtime,
              onChanged: (v) {
                widget.store.updateSyncConfig(
                  cfg.copyWith(autoSyncRealtime: v),
                );
              },
            ),
            const Divider(),
            ExpressiveSwitchRow(
              title: '启动自动同步',
              value: cfg.autoSyncOnLaunch,
              onChanged: (v) {
                widget.store.updateSyncConfig(
                  cfg.copyWith(autoSyncOnLaunch: v),
                );
              },
            ),
            const Divider(),
            ExpressiveSwitchRow(
              title: '抽卡后自动同步',
              value: cfg.autoSyncOnSessionEnd,
              onChanged: (v) {
                widget.store.updateSyncConfig(
                  cfg.copyWith(autoSyncOnSessionEnd: v),
                );
              },
            ),
          ],
        ],
      ),
      ),
    );
  }

  Widget _buildPairingBackupCard(BuildContext context, SyncConfig cfg) {
    final textTheme = Theme.of(context).textTheme;

    return UiInspectTag(
      page: '同步与设置页',
      label: '配对与备份卡片',
      symbol: '_buildPairingBackupCard',
      file: 'lib/pages/settings_sync_page.dart',
      line: 649,
      child: ExpressiveCard(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('配对与备份', style: textTheme.titleMedium),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: FilledButton.tonalIcon(
                  onPressed: cfg.isConfigured
                      ? () => unawaited(_showPairingQrDialog())
                      : null,
                  icon: const Icon(Icons.qr_code_rounded, size: 18),
                  label: const Text('配对码'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => unawaited(_showImportPairingDialog()),
                  icon: const Icon(Icons.download_rounded, size: 18),
                  label: const Text('导入配对'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => unawaited(_showExportJsonDialog()),
                  icon: const Icon(Icons.upload_file_rounded, size: 18),
                  label: const Text('导出 JSON'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => unawaited(_showImportJsonDialog()),
                  icon: const Icon(Icons.restore_rounded, size: 18),
                  label: const Text('导入 JSON'),
                ),
              ),
            ],
          ),
        ],
      ),
      ),
    );
  }

  Widget _buildAppearanceCard(BuildContext context, AppSettings settings) {
    final textTheme = Theme.of(context).textTheme;

    return UiInspectTag(
      page: '同步与设置页',
      label: '外观设置卡片',
      symbol: '_buildAppearanceCard',
      file: 'lib/pages/settings_sync_page.dart',
      line: 705,
      child: ExpressiveCard(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('外观', style: textTheme.titleMedium),
          const SizedBox(height: 12),
          ExpressiveConnectedGroup<ThemeMode>(
            compact: true,
            items: const [
              ExpressiveSegmentItem(value: ThemeMode.system, label: '系统'),
              ExpressiveSegmentItem(value: ThemeMode.light, label: '浅色'),
              ExpressiveSegmentItem(value: ThemeMode.dark, label: '深色'),
            ],
            selectedValue: settings.themeMode,
            onChanged: (mode) {
              widget.store.updateSettings(settings.copyWith(themeMode: mode));
            },
          ),
          if (!kIsWeb) ...[
            const SizedBox(height: 6),
            ExpressiveSwitchRow(
              title: '壁纸动态取色',
              value: settings.useDynamicColor,
              onChanged: (v) {
                widget.store.updateSettings(
                  settings.copyWith(useDynamicColor: v),
                );
              },
            ),
          ],
          const SizedBox(height: 10),
          // 4 equal columns in 1 crisp row — never wraps!
          Row(
            children: [
              for (var i = 0; i < AppPalette.values.length; i++) ...[
                if (i > 0) const SizedBox(width: 6),
                Expanded(
                  child: _PaletteTile(
                    palette: AppPalette.values[i],
                    selected: settings.palette == AppPalette.values[i] &&
                        !settings.useDynamicColor,
                    onTap: () {
                      HapticFeedback.selectionClick();
                      widget.store.updateSettings(
                        settings.copyWith(
                          palette: AppPalette.values[i],
                          useDynamicColor: false,
                        ),
                      );
                    },
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
      ),
    );
  }

  Widget _buildStudyPrefsCard(BuildContext context, AppSettings settings) {
    final textTheme = Theme.of(context).textTheme;

    return UiInspectTag(
      page: '同步与设置页',
      label: '抽卡与朗读卡片',
      symbol: '_buildStudyPrefsCard',
      file: 'lib/pages/settings_sync_page.dart',
      line: 769,
      child: ExpressiveCard(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('抽卡与朗读', style: textTheme.titleMedium),
          const SizedBox(height: 12),
          ExpressiveConnectedGroup<String>(
            compact: true,
            items: const [
              ExpressiveSegmentItem(value: 'en-US', label: '美音'),
              ExpressiveSegmentItem(value: 'en-GB', label: '英音'),
            ],
            selectedValue: settings.accent,
            onChanged: (accent) {
              widget.store.updateSettings(settings.copyWith(accent: accent));
            },
          ),
          const SizedBox(height: 14),
          ExpressiveSliderBlock(
            label: '朗读语速',
            valueBadge: '${settings.speechRate.toStringAsFixed(1)}×',
            value: settings.speechRate.clamp(0.5, 1.5),
            min: 0.5,
            max: 1.5,
            divisions: 10,
            floatingLabelBuilder: (v) => '${v.toStringAsFixed(1)}×',
            trailingAction: Material(
              color: Theme.of(context).colorScheme.primaryContainer,
              shape: const StadiumBorder(),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                customBorder: const StadiumBorder(),
                onTap: () {
                  unawaited(
                    widget.tts.speak(
                      'ambition',
                      accent: settings.accent,
                      rate: settings.speechRate,
                    ),
                  );
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.volume_up_rounded,
                        size: 14,
                        color: Theme.of(context).colorScheme.onPrimaryContainer,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        '试听',
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color:
                              Theme.of(context).colorScheme.onPrimaryContainer,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            onChanged: (v) {
              widget.store.updateSettings(settings.copyWith(speechRate: v));
            },
          ),
          const SizedBox(height: 12),
          ExpressiveSliderBlock(
            label: '听词速度',
            valueBadge: '${settings.listenRate.toStringAsFixed(1)}×',
            value: settings.listenRate.clamp(0.5, 2.0),
            min: 0.5,
            max: 2.0,
            divisions: 15,
            floatingLabelBuilder: (v) => '${v.toStringAsFixed(1)}×',
            trailingAction: Material(
              color: Theme.of(context).colorScheme.primaryContainer,
              shape: const StadiumBorder(),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                customBorder: const StadiumBorder(),
                onTap: () {
                  unawaited(
                    widget.tts.speakWordAndMeaning(
                      'ambition',
                      'n. 野心，抱负，理想',
                      accent: settings.accent,
                      rate: settings.listenRate,
                    ),
                  );
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.headphones_rounded,
                        size: 14,
                        color: Theme.of(context).colorScheme.onPrimaryContainer,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        '试听',
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color:
                              Theme.of(context).colorScheme.onPrimaryContainer,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            onChanged: (v) {
              widget.store.updateSettings(settings.copyWith(listenRate: v));
            },
          ),
          const SizedBox(height: 10),
          ExpressiveSwitchRow(
            title: '自动朗读',
            value: settings.autoSpeak,
            onChanged: (v) {
              widget.store.updateSettings(settings.copyWith(autoSpeak: v));
            },
          ),
          const Divider(),
          ExpressiveSwitchRow(
            title: '默认错词回炉',
            value: settings.requeueForgotten,
            onChanged: (v) {
              widget.store.updateSettings(
                settings.copyWith(requeueForgotten: v),
              );
            },
          ),
          const Divider(),
          ExpressiveSwitchRow(
            title: '默认乱序',
            value: settings.defaultShuffle,
            onChanged: (v) {
              widget.store.updateSettings(
                settings.copyWith(defaultShuffle: v),
              );
            },
          ),
          const Divider(),
          ExpressiveSwitchRow(
            title: '默认反向（中→英）',
            value: settings.reverseMode,
            onChanged: (v) {
              widget.store.updateSettings(settings.copyWith(reverseMode: v));
            },
          ),
        ],
      ),
      ),
    );
  }
}

class _PaletteTile extends StatelessWidget {
  const _PaletteTile({
    required this.palette,
    required this.selected,
    required this.onTap,
  });

  final AppPalette palette;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(14),
    );

    return UiInspectTag(
      page: '同步与设置页',
      label: '主题色板选择卡 (${palette.label})',
      symbol: '_PaletteTile',
      file: 'lib/pages/settings_sync_page.dart',
      line: 887,
      child: Material(
        color: selected
            ? scheme.primaryContainer
            : scheme.surfaceContainerLowest,
        shape: shape,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          customBorder: shape,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 20,
                  height: 20,
                  decoration: BoxDecoration(
                    color: palette.seedColor,
                    shape: BoxShape.circle,
                  ),
                  child: selected
                      ? const Icon(
                          Icons.check_rounded,
                          size: 13,
                          color: Colors.white,
                        )
                      : null,
                ),
                const SizedBox(height: 5),
                Text(
                  palette.label,
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: selected
                        ? scheme.onPrimaryContainer
                        : scheme.onSurfaceVariant,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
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
