import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/vocab_models.dart';

class SyncResult {
  const SyncResult({
    required this.ok,
    required this.message,
    this.syncedAt,
    this.updatedGistId,
  });

  final bool ok;
  final String message;
  final int? syncedAt;
  final String? updatedGistId;
}

class SyncService {
  SyncService({http.Client? client}) : _client = client ?? http.Client();

  static const String gistFileName = 'kaoyan_vocab_sync.json';
  static const String pairingPrefix = 'KVSYNC1:';
  static const Duration _timeout = Duration(seconds: 25);

  final http.Client _client;

  void dispose() {
    _client.close();
  }

  Future<SyncResult> testConnection(SyncConfig config) async {
    if (!config.isConfigured) {
      return const SyncResult(ok: false, message: '请先填写完整的同步配置');
    }
    switch (config.provider) {
      case SyncProviderType.none:
        return const SyncResult(ok: false, message: '未选择同步引擎');
      case SyncProviderType.googleAppsScript:
        return _testGas(config);
      case SyncProviderType.githubGist:
        return _testGithubGist(config);
    }
  }

  /// Bidirectional sync: pull remote -> CRDT merge via [onMerge] -> push merged.
  Future<SyncResult> syncWithRemote(
    SyncConfig config,
    Map<String, dynamic> localPayload,
    Future<Map<String, dynamic>> Function(Map<String, dynamic> remote) onMerge,
  ) async {
    if (!config.isConfigured) {
      return const SyncResult(ok: false, message: '尚未配置云同步');
    }

    switch (config.provider) {
      case SyncProviderType.none:
        return const SyncResult(ok: false, message: '未选择同步引擎');
      case SyncProviderType.googleAppsScript:
        return _syncGas(config, localPayload, onMerge);
      case SyncProviderType.githubGist:
        return _syncGithubGist(config, localPayload, onMerge);
    }
  }

  // ---------------------------------------------------------------------------
  // Google Apps Script (Google Drive) Engine
  // ---------------------------------------------------------------------------

  Future<SyncResult> _testGas(SyncConfig config) async {
    try {
      final data = await _postGas(
        config.gasUrl.trim(),
        {'token': config.gasToken.trim(), 'action': 'ping'},
      );
      if (data['ok'] == true) {
        return SyncResult(
          ok: true,
          message: 'Google Drive 连接正常',
          syncedAt: DateTime.now().millisecondsSinceEpoch,
        );
      }
      return SyncResult(
        ok: false,
        message: '验证失败：${data['error'] ?? data['message'] ?? '未知响应'}',
      );
    } catch (e) {
      return SyncResult(ok: false, message: '连接失败：$e');
    }
  }

  Future<SyncResult> _syncGas(
    SyncConfig config,
    Map<String, dynamic> localPayload,
    Future<Map<String, dynamic>> Function(Map<String, dynamic> remote) onMerge,
  ) async {
    final url = config.gasUrl.trim();
    final token = config.gasToken.trim();
    try {
      // 1. Pull remote
      final pullResp = await _postGas(url, {
        'token': token,
        'action': 'pull',
      });
      if (pullResp['ok'] != true) {
        return SyncResult(
          ok: false,
          message: '拉取失败：${pullResp['error'] ?? pullResp['message'] ?? '校验未通过'}',
        );
      }

      Map<String, dynamic> mergedPayload = localPayload;
      final remoteRaw = pullResp['payload'];
      final remoteMap = _coerceMap(remoteRaw);
      if (remoteMap != null && remoteMap.isNotEmpty) {
        mergedPayload = await onMerge(remoteMap);
      }

      // 2. Push merged payload back
      final pushResp = await _postGas(url, {
        'token': token,
        'action': 'push',
        'payload': mergedPayload,
      });
      if (pushResp['ok'] != true) {
        return SyncResult(
          ok: false,
          message: '推送失败：${pushResp['error'] ?? pushResp['message'] ?? '写入失败'}',
        );
      }

      return SyncResult(
        ok: true,
        message: 'Google Drive 同步成功',
        syncedAt: DateTime.now().millisecondsSinceEpoch,
      );
    } catch (e) {
      return SyncResult(ok: false, message: '同步异常：$e');
    }
  }

  Future<Map<String, dynamic>> _postGas(
    String rawUrl,
    Map<String, dynamic> body,
  ) async {
    final uri = Uri.tryParse(rawUrl);
    if (uri == null || !uri.hasScheme || !uri.hasAuthority) {
      throw const FormatException('Apps Script URL 格式无效');
    }

    // Use text/plain;charset=utf-8 to avoid Web CORS preflight OPTIONS.
    var response = await _client
        .post(
          uri,
          headers: const {'Content-Type': 'text/plain;charset=utf-8'},
          body: jsonEncode(body),
        )
        .timeout(_timeout);

    // Explicitly follow 301/302/303/307/308 redirects with GET on native clients.
    var redirectCount = 0;
    var currentUri = uri;
    while (_isRedirectStatus(response.statusCode) && redirectCount < 5) {
      final location =
          response.headers['location'] ?? response.headers['Location'];
      if (location == null || location.isEmpty) {
        break;
      }
      currentUri = currentUri.resolve(location);
      response = await _client.get(currentUri).timeout(_timeout);
      redirectCount++;
    }

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('HTTP ${response.statusCode}');
    }

    final text = utf8.decode(response.bodyBytes).trim();
    if (text.isEmpty) {
      throw const FormatException('服务端返回空响应');
    }
    try {
      final decoded = jsonDecode(text);
      if (decoded is Map<String, dynamic>) {
        return decoded;
      }
      throw const FormatException('服务端返回非 JSON 对象');
    } on FormatException {
      throw const FormatException('返回内容不是有效 JSON（请检查 Web App 访问权限是否设为“所有人”）');
    }
  }

  bool _isRedirectStatus(int statusCode) {
    return statusCode == 301 ||
        statusCode == 302 ||
        statusCode == 303 ||
        statusCode == 307 ||
        statusCode == 308;
  }

  // ---------------------------------------------------------------------------
  // GitHub Secret Gist Engine
  // ---------------------------------------------------------------------------

  Map<String, String> _githubHeaders(String token) => {
    'Authorization': 'Bearer ${token.trim()}',
    'Accept': 'application/vnd.github+json',
    'X-GitHub-Api-Version': '2022-11-28',
    'Content-Type': 'application/json; charset=utf-8',
  };

  Future<SyncResult> _testGithubGist(SyncConfig config) async {
    final token = config.githubToken.trim();
    try {
      final userResp = await _client
          .get(
            Uri.parse('https://api.github.com/user'),
            headers: _githubHeaders(token),
          )
          .timeout(_timeout);
      if (userResp.statusCode != 200) {
        return SyncResult(
          ok: false,
          message: 'GitHub Token 校验失败（HTTP ${userResp.statusCode}）',
        );
      }
      final userMap = jsonDecode(utf8.decode(userResp.bodyBytes));
      final login = userMap is Map ? (userMap['login'] ?? '') : '';

      var gistId = config.githubGistId.trim();
      if (gistId.isEmpty) {
        gistId = await _findExistingGistId(token) ?? '';
      } else {
        final gistResp = await _client
            .get(
              Uri.parse('https://api.github.com/gists/$gistId'),
              headers: _githubHeaders(token),
            )
            .timeout(_timeout);
        if (gistResp.statusCode == 404) {
          return const SyncResult(
            ok: false,
            message: '指定的 Gist ID 不存在或无权限访问',
          );
        }
      }

      return SyncResult(
        ok: true,
        message: login.toString().isNotEmpty
            ? '已连接 GitHub (@$login)'
            : 'GitHub 连接正常',
        syncedAt: DateTime.now().millisecondsSinceEpoch,
        updatedGistId: gistId.isNotEmpty ? gistId : null,
      );
    } catch (e) {
      return SyncResult(ok: false, message: 'GitHub 连接失败：$e');
    }
  }

  Future<SyncResult> _syncGithubGist(
    SyncConfig config,
    Map<String, dynamic> localPayload,
    Future<Map<String, dynamic>> Function(Map<String, dynamic> remote) onMerge,
  ) async {
    final token = config.githubToken.trim();
    try {
      var gistId = config.githubGistId.trim();
      if (gistId.isEmpty) {
        gistId = await _findExistingGistId(token) ?? '';
      }

      Map<String, dynamic> mergedPayload = localPayload;

      if (gistId.isNotEmpty) {
        final remoteMap = await _pullGithubGist(token, gistId);
        if (remoteMap != null && remoteMap.isNotEmpty) {
          mergedPayload = await onMerge(remoteMap);
        }
      }

      final resultingGistId = await _pushGithubGist(
        token,
        gistId.isEmpty ? null : gistId,
        mergedPayload,
      );

      return SyncResult(
        ok: true,
        message: 'GitHub Gist 同步成功',
        syncedAt: DateTime.now().millisecondsSinceEpoch,
        updatedGistId: resultingGistId,
      );
    } catch (e) {
      return SyncResult(ok: false, message: 'GitHub 同步失败：$e');
    }
  }

  Future<String?> _findExistingGistId(String token) async {
    final resp = await _client
        .get(
          Uri.parse('https://api.github.com/gists?per_page=100'),
          headers: _githubHeaders(token),
        )
        .timeout(_timeout);
    if (resp.statusCode != 200) {
      throw Exception('查询 Gist 列表失败（HTTP ${resp.statusCode}）');
    }
    final list = jsonDecode(utf8.decode(resp.bodyBytes));
    if (list is! List) return null;
    for (final item in list) {
      if (item is Map<String, dynamic>) {
        final files = item['files'];
        if (files is Map && files.containsKey(gistFileName)) {
          final id = item['id'] as String?;
          if (id != null && id.isNotEmpty) return id;
        }
      }
    }
    return null;
  }

  Future<Map<String, dynamic>?> _pullGithubGist(
    String token,
    String gistId,
  ) async {
    final resp = await _client
        .get(
          Uri.parse('https://api.github.com/gists/$gistId'),
          headers: _githubHeaders(token),
        )
        .timeout(_timeout);
    if (resp.statusCode == 404) {
      return null;
    }
    if (resp.statusCode != 200) {
      throw Exception('拉取 Gist 失败（HTTP ${resp.statusCode}）');
    }

    final decoded = jsonDecode(utf8.decode(resp.bodyBytes));
    if (decoded is! Map<String, dynamic>) return null;
    final files = decoded['files'];
    if (files is! Map) return null;
    final fileEntry = files[gistFileName];
    if (fileEntry is! Map) return null;

    String? content = fileEntry['content'] as String?;
    final truncated = fileEntry['truncated'] as bool? ?? false;
    final rawUrl = fileEntry['raw_url'] as String?;
    if ((truncated || content == null || content.trim().isEmpty) &&
        rawUrl != null &&
        rawUrl.isNotEmpty) {
      final rawResp = await _client.get(Uri.parse(rawUrl)).timeout(_timeout);
      if (rawResp.statusCode == 200) {
        content = utf8.decode(rawResp.bodyBytes);
      }
    }

    return _coerceMap(content);
  }

  Future<String> _pushGithubGist(
    String token,
    String? gistId,
    Map<String, dynamic> payload,
  ) async {
    final content = jsonEncode(payload);
    final headers = _githubHeaders(token);

    if (gistId != null && gistId.isNotEmpty) {
      final resp = await _client
          .patch(
            Uri.parse('https://api.github.com/gists/$gistId'),
            headers: headers,
            body: jsonEncode({
              'files': {
                gistFileName: {'content': content},
              },
            }),
          )
          .timeout(_timeout);
      if (resp.statusCode >= 200 && resp.statusCode < 300) {
        return gistId;
      }
      throw Exception('更新 Gist 失败（HTTP ${resp.statusCode}）');
    }

    final resp = await _client
        .post(
          Uri.parse('https://api.github.com/gists'),
          headers: headers,
          body: jsonEncode({
            'description': '考研词卡同步数据 (Kaoyan Vocab Sync)',
            'public': false,
            'files': {
              gistFileName: {'content': content},
            },
          }),
        )
        .timeout(_timeout);
    if (resp.statusCode >= 200 && resp.statusCode < 300) {
      final decoded = jsonDecode(utf8.decode(resp.bodyBytes));
      if (decoded is Map<String, dynamic> && decoded['id'] is String) {
        return decoded['id'] as String;
      }
      throw Exception('创建 Gist 成功但未返回 ID');
    }
    throw Exception('创建 Secret Gist 失败（HTTP ${resp.statusCode}）');
  }

  // ---------------------------------------------------------------------------
  // Pairing Code Codec
  // ---------------------------------------------------------------------------

  static String encodePairingCode(SyncConfig config) {
    final map = <String, dynamic>{'v': 1};
    switch (config.provider) {
      case SyncProviderType.googleAppsScript:
        map['p'] = 'gas';
        map['u'] = config.gasUrl.trim();
        map['t'] = config.gasToken.trim();
      case SyncProviderType.githubGist:
        map['p'] = 'gist';
        map['t'] = config.githubToken.trim();
        if (config.githubGistId.trim().isNotEmpty) {
          map['g'] = config.githubGistId.trim();
        }
      case SyncProviderType.none:
        map['p'] = 'none';
    }
    final encoded = base64UrlEncode(utf8.encode(jsonEncode(map)))
        .replaceAll('=', '');
    return '$pairingPrefix$encoded';
  }

  static SyncConfig? decodePairingCode(String raw) {
    var input = raw.trim();
    if (input.isEmpty) return null;

    // Extract from URL fragment or query like #pair=KVSYNC1:...
    final pairMatch = RegExp(r'pair=([^&\s#]+)', caseSensitive: false)
        .firstMatch(input);
    if (pairMatch != null) {
      final extracted = pairMatch.group(1) ?? '';
      try {
        input = Uri.decodeComponent(extracted).trim();
      } catch (_) {
        input = extracted.trim();
      }
    }

    final prefixIdx = input.toUpperCase().indexOf(pairingPrefix);
    if (prefixIdx == -1) return null;

    final encoded = input
        .substring(prefixIdx + pairingPrefix.length)
        .replaceAll(RegExp(r'\s+'), '');
    if (encoded.isEmpty) return null;

    try {
      final normalized = base64Url.normalize(encoded);
      final jsonStr = utf8.decode(base64Url.decode(normalized));
      final decoded = jsonDecode(jsonStr);
      if (decoded is! Map<String, dynamic>) return null;

      final p = (decoded['p'] as String? ?? '').toLowerCase();
      if (p == 'gas') {
        final url = (decoded['u'] as String? ?? '').trim();
        final token = (decoded['t'] as String? ?? '').trim();
        if (url.isEmpty || token.isEmpty) return null;
        return SyncConfig(
          provider: SyncProviderType.googleAppsScript,
          gasUrl: url,
          gasToken: token,
          autoSyncOnLaunch: true,
          autoSyncOnSessionEnd: true,
        );
      } else if (p == 'gist') {
        final token = (decoded['t'] as String? ?? '').trim();
        final gistId = (decoded['g'] as String? ?? '').trim();
        if (token.isEmpty) return null;
        return SyncConfig(
          provider: SyncProviderType.githubGist,
          githubToken: token,
          githubGistId: gistId,
          autoSyncOnLaunch: true,
          autoSyncOnSessionEnd: true,
        );
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  static String buildPairingShareUrl(SyncConfig config) {
    final code = encodePairingCode(config);
    final base = Uri.base;
    if (base.scheme == 'http' || base.scheme == 'https') {
      final clean = base.replace(fragment: 'pair=$code');
      return clean.toString();
    }
    return code;
  }

  Map<String, dynamic>? _coerceMap(dynamic raw) {
    if (raw == null) return null;
    if (raw is Map<String, dynamic>) return raw;
    if (raw is Map) {
      return raw.map((k, v) => MapEntry(k.toString(), v));
    }
    if (raw is String && raw.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map<String, dynamic>) return decoded;
        if (decoded is Map) {
          return decoded.map((k, v) => MapEntry(k.toString(), v));
        }
      } catch (_) {
        return null;
      }
    }
    return null;
  }
}
