import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/vocab_models.dart';
import 'sync_service.dart';

class VocabStore extends ChangeNotifier {
  VocabStore({SyncService? syncService})
    : _syncService = syncService ?? SyncService();

  static const String _keyDeviceId = 'kv_device_id_v1';
  static const String _keyProgress = 'kv_progress_v1';
  static const String _keyDailyStats = 'kv_daily_stats_v1';
  static const String _keySettings = 'kv_settings_v1';
  static const String _keySyncConfig = 'kv_sync_config_v1';
  static const String _keyActiveSession = 'kv_active_session_v1';
  static const String _keySeqCursors = 'kv_seq_cursors_v1';

  final SyncService _syncService;

  SharedPreferences? _prefs;
  VocabDataset? _dataset;
  bool _initialized = false;
  bool _isSyncing = false;
  String? _loadError;
  String _deviceId = '';

  final Map<String, WordProgress> _progressMap = {};
  final Map<String, DailyStudyStat> _dailyStats = {};
  final Map<String, ({int index, int updatedAt})> _seqCursors = {};
  AppSettings _settings = const AppSettings();
  SyncConfig _syncConfig = const SyncConfig();
  StudySessionSnapshot? _activeSession;

  Timer? _realtimeSyncTimer;
  bool _hasPendingRealtimeSync = false;

  VocabDataset? get dataset => _dataset;
  bool get initialized => _initialized;
  bool get isSyncing => _isSyncing;
  String? get loadError => _loadError;
  String get deviceId => _deviceId;
  AppSettings get settings => _settings;
  SyncConfig get syncConfig => _syncConfig;
  StudySessionSnapshot? get activeSession => _activeSession;

  Map<String, WordProgress> get progressMap =>
      Map<String, WordProgress>.unmodifiable(_progressMap);
  Map<String, DailyStudyStat> get dailyStats =>
      Map<String, DailyStudyStat>.unmodifiable(_dailyStats);

  @override
  void dispose() {
    _realtimeSyncTimer?.cancel();
    _syncService.dispose();
    super.dispose();
  }

  /// Schedules a debounced real-time cloud sync after any study mutation.
  void _scheduleRealtimeSync() {
    if (!_initialized ||
        !_syncConfig.isConfigured ||
        !_syncConfig.autoSyncRealtime) {
      return;
    }
    _hasPendingRealtimeSync = true;
    _realtimeSyncTimer?.cancel();
    _realtimeSyncTimer = Timer(const Duration(milliseconds: 2500), () {
      if (_isSyncing) return;
      _hasPendingRealtimeSync = false;
      unawaited(syncNow(silent: true));
    });
  }

  /// Flushes pending real-time sync immediately (e.g. when app goes to background).
  void flushRealtimeSync() {
    if (!_hasPendingRealtimeSync ||
        _isSyncing ||
        !_syncConfig.isConfigured ||
        !_syncConfig.autoSyncRealtime) {
      return;
    }
    _realtimeSyncTimer?.cancel();
    _hasPendingRealtimeSync = false;
    unawaited(syncNow(silent: true));
  }

  Future<void> initialize() async {
    if (_initialized) return;
    try {
      final rawJson = await rootBundle.loadString('assets/vocab_compact.json');
      final decoded = jsonDecode(rawJson) as Map<String, dynamic>;
      _dataset = VocabDataset.fromJson(decoded);

      final prefs = await SharedPreferences.getInstance();
      _prefs = prefs;

      var storedDeviceId = prefs.getString(_keyDeviceId) ?? '';
      if (storedDeviceId.length < 8) {
        storedDeviceId = _generateDeviceId();
        await prefs.setString(_keyDeviceId, storedDeviceId);
      }
      _deviceId = storedDeviceId;

      _restoreProgress(prefs.getString(_keyProgress));
      _restoreDailyStats(prefs.getString(_keyDailyStats));
      _restoreSettings(prefs.getString(_keySettings));
      _restoreSyncConfig(prefs.getString(_keySyncConfig));
      _restoreActiveSession(prefs.getString(_keyActiveSession));
      _restoreSeqCursors(prefs.getString(_keySeqCursors));

      _initialized = true;
      _loadError = null;
      notifyListeners();

      if (_syncConfig.autoSyncOnLaunch && _syncConfig.isConfigured) {
        unawaited(syncNow(silent: true));
      }
    } catch (e) {
      _loadError = '加载词库失败：$e';
      _initialized = true;
      notifyListeners();
    }
  }

  // ---------------------------------------------------------------------------
  // Learning Actions
  // ---------------------------------------------------------------------------

  WordProgress progressFor(String wordKey) {
    return _progressMap[wordKey] ?? WordProgress.empty(wordKey);
  }

  UndoRecord markForgot(String wordKey) {
    final now = DateTime.now().millisecondsSinceEpoch;
    final today = formatDateKey(DateTime.now());
    final prevProgress = _progressMap[wordKey];
    final prevDaily = _dailyStats[today];

    final current = prevProgress ?? WordProgress.empty(wordKey);
    final updatedForget = Map<String, int>.from(current.forgetByDevice);
    updatedForget[_deviceId] = (updatedForget[_deviceId] ?? 0) + 1;
    final forgotAt = math.max(now, current.lastKnownAt + 1);

    _progressMap[wordKey] = current.copyWith(
      forgetByDevice: updatedForget,
      mastered: false,
      masteredAt: now,
      lastForgotAt: forgotAt,
      lastReviewedAt: now,
    );

    final daily = prevDaily ?? DailyStudyStat(dateKey: today);
    final updatedRev = Map<String, int>.from(daily.reviewedByDevice);
    final updatedFor = Map<String, int>.from(daily.forgotByDevice);
    updatedRev[_deviceId] = (updatedRev[_deviceId] ?? 0) + 1;
    updatedFor[_deviceId] = (updatedFor[_deviceId] ?? 0) + 1;
    _dailyStats[today] = daily.copyWith(
      reviewedByDevice: updatedRev,
      forgotByDevice: updatedFor,
    );

    _persistProgressAndStats();
    notifyListeners();
    _scheduleRealtimeSync();

    return UndoRecord(
      wordKey: wordKey,
      previousProgress: prevProgress,
      dateKey: today,
      previousDailyStat: prevDaily,
    );
  }

  UndoRecord markKnown(String wordKey) {
    final now = DateTime.now().millisecondsSinceEpoch;
    final today = formatDateKey(DateTime.now());
    final prevProgress = _progressMap[wordKey];
    final prevDaily = _dailyStats[today];

    final current = prevProgress ?? WordProgress.empty(wordKey);
    final updatedKnow = Map<String, int>.from(current.knowByDevice);
    updatedKnow[_deviceId] = (updatedKnow[_deviceId] ?? 0) + 1;
    final knownAt = math.max(now, current.lastForgotAt + 1);

    _progressMap[wordKey] = current.copyWith(
      knowByDevice: updatedKnow,
      lastKnownAt: knownAt,
      lastReviewedAt: now,
    );

    final daily = prevDaily ?? DailyStudyStat(dateKey: today);
    final updatedRev = Map<String, int>.from(daily.reviewedByDevice);
    updatedRev[_deviceId] = (updatedRev[_deviceId] ?? 0) + 1;
    _dailyStats[today] = daily.copyWith(reviewedByDevice: updatedRev);

    _persistProgressAndStats();
    notifyListeners();
    _scheduleRealtimeSync();

    return UndoRecord(
      wordKey: wordKey,
      previousProgress: prevProgress,
      dateKey: today,
      previousDailyStat: prevDaily,
    );
  }

  void undo(UndoRecord record) {
    if (record.previousProgress == null) {
      _progressMap.remove(record.wordKey);
    } else {
      _progressMap[record.wordKey] = record.previousProgress!;
    }

    if (record.previousDailyStat == null) {
      _dailyStats.remove(record.dateKey);
    } else {
      _dailyStats[record.dateKey] = record.previousDailyStat!;
    }

    _persistProgressAndStats();
    notifyListeners();
    _scheduleRealtimeSync();
  }

  void toggleStar(String wordKey) {
    final now = DateTime.now().millisecondsSinceEpoch;
    final current = progressFor(wordKey);
    final updated = current.copyWith(
      starred: !current.starred,
      starredAt: now,
    );
    _storeProgress(wordKey, updated);
  }

  void toggleMastered(String wordKey) {
    final now = DateTime.now().millisecondsSinceEpoch;
    final current = progressFor(wordKey);
    final updated = current.copyWith(
      mastered: !current.mastered,
      masteredAt: now,
    );
    _storeProgress(wordKey, updated);
  }

  void resetWordForgetCount(String wordKey) {
    final now = DateTime.now().millisecondsSinceEpoch;
    final current = progressFor(wordKey);
    final updated = current.copyWith(
      forgetByDevice: const {},
      resetEpochMs: now,
      mastered: false,
      masteredAt: now,
      lastForgotAt: 0,
    );
    _storeProgress(wordKey, updated);
  }

  void updateNote(String wordKey, String note) {
    final now = DateTime.now().millisecondsSinceEpoch;
    final current = progressFor(wordKey);
    final updated = current.copyWith(
      note: note.trim(),
      noteUpdatedAt: now,
    );
    _storeProgress(wordKey, updated);
  }

  void recordStudySeconds(int deltaSeconds) {
    if (deltaSeconds <= 0) return;
    final today = formatDateKey(DateTime.now());
    final daily = _dailyStats[today] ?? DailyStudyStat(dateKey: today);
    final updatedSec = Map<String, int>.from(daily.studySecondsByDevice);
    updatedSec[_deviceId] = (updatedSec[_deviceId] ?? 0) + deltaSeconds;
    _dailyStats[today] = daily.copyWith(studySecondsByDevice: updatedSec);
    _persistProgressAndStats();
    notifyListeners();
    _scheduleRealtimeSync();
  }

  void updateSettings(AppSettings next) {
    _settings = next;
    _prefs?.setString(_keySettings, jsonEncode(_settings.toJson()));
    notifyListeners();
  }

  void updateSyncConfig(SyncConfig next) {
    _syncConfig = next;
    _prefs?.setString(_keySyncConfig, jsonEncode(_syncConfig.toJson()));
    notifyListeners();
  }

  void saveSessionSnapshot(StudySessionSnapshot snapshot) {
    _activeSession = snapshot;
    _prefs?.setString(_keyActiveSession, jsonEncode(snapshot.toJson()));
    notifyListeners();
  }

  void clearSessionSnapshot() {
    if (_activeSession == null) return;
    _activeSession = null;
    _prefs?.remove(_keyActiveSession);
    notifyListeners();
  }

  /// Returns the auto-resume index for sequential study (e.g. after studying 4..7, returns index for 8).
  int nextSequentialIndex(String scopeKey, List<VocabEntry> entries) {
    if (entries.isEmpty) return 0;
    final stored = _seqCursors[scopeKey];
    if (stored != null && stored.index > 0 && stored.index < entries.length) {
      return stored.index;
    }
    // Fallback: locate the last reviewed entry in this ordered sequence and continue right after it.
    var lastReviewedIdx = -1;
    for (var i = 0; i < entries.length; i++) {
      if (progressFor(entries[i].wordKey).hasReviewed) {
        lastReviewedIdx = i;
      }
    }
    if (lastReviewedIdx >= 0 && lastReviewedIdx + 1 < entries.length) {
      return lastReviewedIdx + 1;
    }
    return 0;
  }

  void saveSequentialCursor(String scopeKey, int nextIndex) {
    final normalized = math.max(0, nextIndex);
    _seqCursors[scopeKey] = (
      index: normalized,
      updatedAt: DateTime.now().millisecondsSinceEpoch,
    );
    _persistSeqCursors();
    notifyListeners();
    _scheduleRealtimeSync();
  }

  // ---------------------------------------------------------------------------
  // Statistics Queries
  // ---------------------------------------------------------------------------

  int get totalUniqueWords => _dataset?.uniqueWordKeys.length ?? 0;

  int get totalEntries => _dataset?.entries.length ?? 0;

  int get reviewedUniqueCount =>
      _progressMap.values.where((p) => p.hasReviewed).length;

  int get activeErrorCount =>
      _progressMap.values.where((p) => p.isActiveError).length;

  int get latestErrorCount =>
      _progressMap.values.where((p) => p.isLatestError).length;

  int get totalForgottenUniqueCount =>
      _progressMap.values.where((p) => p.forgetCount > 0).length;

  int get starredCount => _progressMap.values.where((p) => p.starred).length;

  int get masteredCount =>
      _progressMap.values.where((p) => p.forgetCount > 0 && p.mastered).length;

  int get todayReviewedCount {
    final today = formatDateKey(DateTime.now());
    return _dailyStats[today]?.totalReviewed ?? 0;
  }

  int get todayForgotCount {
    final today = formatDateKey(DateTime.now());
    return _dailyStats[today]?.totalForgot ?? 0;
  }

  int get todayStudySeconds {
    final today = formatDateKey(DateTime.now());
    return _dailyStats[today]?.totalStudySeconds ?? 0;
  }

  int get totalStudySeconds =>
      _dailyStats.values.fold(0, (sum, s) => sum + s.totalStudySeconds);

  int get totalReviewedOps =>
      _dailyStats.values.fold(0, (sum, s) => sum + s.totalReviewed);

  int get activeStudyDays => _dailyStats.values
      .where((s) => s.totalReviewed > 0 || s.totalStudySeconds > 0)
      .length;

  int get averageDailyStudySeconds {
    final days = activeStudyDays;
    if (days == 0) return 0;
    return (totalStudySeconds / days).round();
  }

  int get streakDays {
    final now = DateTime.now();
    var cursor = DateTime(now.year, now.month, now.day);
    final todayKey = formatDateKey(cursor);
    if ((_dailyStats[todayKey]?.totalReviewed ?? 0) == 0) {
      cursor = cursor.subtract(const Duration(days: 1));
    }
    var streak = 0;
    while (true) {
      final key = formatDateKey(cursor);
      if ((_dailyStats[key]?.totalReviewed ?? 0) > 0) {
        streak++;
        cursor = cursor.subtract(const Duration(days: 1));
      } else {
        break;
      }
    }
    return streak;
  }

  ScopeProgressSummary unitProgress(int unit) {
    final entries = _dataset?.entriesByUnit[unit] ?? const [];
    return _summarizeScope(entries);
  }

  ScopeProgressSummary lessonProgress(int lesson) {
    final entries = _dataset?.entriesByLesson[lesson] ?? const [];
    return _summarizeScope(entries);
  }

  ScopeProgressSummary _summarizeScope(List<VocabEntry> entries) {
    final uniqueKeys = <String>{};
    var reviewed = 0;
    var activeError = 0;
    var latestError = 0;
    var starred = 0;
    var mastered = 0;

    for (final entry in entries) {
      if (!uniqueKeys.add(entry.wordKey)) continue;
      final p = _progressMap[entry.wordKey];
      if (p == null) continue;
      if (p.hasReviewed) reviewed++;
      if (p.isActiveError) activeError++;
      if (p.isLatestError) latestError++;
      if (p.starred) starred++;
      if (p.forgetCount > 0 && p.mastered) mastered++;
    }

    return ScopeProgressSummary(
      totalEntries: entries.length,
      totalUnique: uniqueKeys.length,
      reviewedUnique: reviewed,
      activeErrorUnique: activeError,
      latestErrorUnique: latestError,
      starredUnique: starred,
      masteredUnique: mastered,
    );
  }

  List<VocabEntry> topStubbornEntries(int limit) {
    final ds = _dataset;
    if (ds == null || limit <= 0) return const [];

    final scored = <({VocabEntry entry, WordProgress progress})>[];
    for (final key in ds.uniqueWordKeys) {
      final p = _progressMap[key];
      if (p == null || p.forgetCount <= 0) continue;
      final list = ds.entriesByWordKey[key];
      if (list == null || list.isEmpty) continue;
      scored.add((entry: list.first, progress: p));
    }

    scored.sort((a, b) {
      // Active errors before mastered, then higher forgetCount, then recency.
      if (a.progress.isActiveError != b.progress.isActiveError) {
        return a.progress.isActiveError ? -1 : 1;
      }
      final fc = b.progress.forgetCount.compareTo(a.progress.forgetCount);
      if (fc != 0) return fc;
      return b.progress.lastForgotAt.compareTo(a.progress.lastForgotAt);
    });

    return scored.take(limit).map((e) => e.entry).toList();
  }

  List<VocabEntry> activeErrorEntries({int? unit, int? lesson}) {
    final ds = _dataset;
    if (ds == null) return const [];

    final List<VocabEntry> source;
    if (lesson != null) {
      source = ds.entriesByLesson[lesson] ?? const [];
    } else if (unit != null) {
      source = ds.entriesByUnit[unit] ?? const [];
    } else {
      source = ds.entries;
    }

    final seen = <String>{};
    final result = <VocabEntry>[];
    for (final entry in source) {
      if (!seen.add(entry.wordKey)) continue;
      final p = _progressMap[entry.wordKey];
      if (p != null && p.isActiveError) {
        result.add(entry);
      }
    }
    return result;
  }

  /// Overwrite-logic errors for CoursesPage (latest decision == forgot).
  List<VocabEntry> latestErrorEntries({int? unit, int? lesson}) {
    final ds = _dataset;
    if (ds == null) return const [];

    final List<VocabEntry> source;
    if (lesson != null) {
      source = ds.entriesByLesson[lesson] ?? const [];
    } else if (unit != null) {
      source = ds.entriesByUnit[unit] ?? const [];
    } else {
      source = ds.entries;
    }

    final seen = <String>{};
    final result = <VocabEntry>[];
    for (final entry in source) {
      if (!seen.add(entry.wordKey)) continue;
      final p = _progressMap[entry.wordKey];
      if (p != null && p.isLatestError) {
        result.add(entry);
      }
    }
    return result;
  }

  List<VocabEntry> randomSampleEntries(int count) {
    final ds = _dataset;
    if (ds == null || ds.entries.isEmpty) return const [];
    final pool = List<VocabEntry>.from(ds.entries);
    pool.shuffle(math.Random());
    return pool.take(math.min(count, pool.length)).toList();
  }

  List<VocabEntry> entriesForLessons(Set<int> lessons) {
    final ds = _dataset;
    if (ds == null || lessons.isEmpty) return const [];
    final sortedLessons = lessons.toList()..sort();
    final result = <VocabEntry>[];
    for (final lesson in sortedLessons) {
      result.addAll(ds.entriesByLesson[lesson] ?? const []);
    }
    return result;
  }

  List<VocabEntry> resolveSessionEntries(StudySessionSnapshot snapshot) {
    final ds = _dataset;
    if (ds == null) return const [];
    final resolved = <VocabEntry>[];
    for (final id in snapshot.queueIds) {
      final entry = ds.entryById[id];
      if (entry != null) {
        resolved.add(entry);
      }
    }
    return resolved;
  }

  // ---------------------------------------------------------------------------
  // Sync & Backup
  // ---------------------------------------------------------------------------

  Map<String, dynamic> buildSyncPayload() {
    final progressJson = <String, dynamic>{};
    _progressMap.forEach((key, value) {
      if (value.isMeaningful) {
        progressJson[key] = value.toJson();
      }
    });

    final statsJson = <String, dynamic>{};
    _dailyStats.forEach((key, value) {
      if (value.totalReviewed > 0 ||
          value.totalForgot > 0 ||
          value.totalStudySeconds > 0) {
        statsJson[key] = value.toJson();
      }
    });

    final cursorsJson = <String, dynamic>{};
    _seqCursors.forEach((key, value) {
      cursorsJson[key] = {'index': value.index, 'updatedAt': value.updatedAt};
    });

    return {
      'schemaVersion': 1,
      'updatedAt': DateTime.now().millisecondsSinceEpoch,
      'deviceId': _deviceId,
      'progress': progressJson,
      'dailyStats': statsJson,
      'seqCursors': cursorsJson,
    };
  }

  void _mergeRemotePayload(Map<String, dynamic> remote) {
    final rawProgress = remote['progress'];
    if (rawProgress is Map) {
      rawProgress.forEach((key, value) {
        if (value is Map) {
          final parsed = WordProgress.fromJson(
            value.map((k, v) => MapEntry(k.toString(), v)),
          );
          final effectiveKey =
              parsed.wordKey.isNotEmpty ? parsed.wordKey : key.toString();
          final normalized = parsed.wordKey.isNotEmpty
              ? parsed
              : WordProgress(
                  wordKey: effectiveKey,
                  forgetByDevice: parsed.forgetByDevice,
                  knowByDevice: parsed.knowByDevice,
                  resetEpochMs: parsed.resetEpochMs,
                  starred: parsed.starred,
                  starredAt: parsed.starredAt,
                  mastered: parsed.mastered,
                  masteredAt: parsed.masteredAt,
                  note: parsed.note,
                  noteUpdatedAt: parsed.noteUpdatedAt,
                  lastForgotAt: parsed.lastForgotAt,
                  lastKnownAt: parsed.lastKnownAt,
                  lastReviewedAt: parsed.lastReviewedAt,
                );
          final local = _progressMap[effectiveKey];
          _progressMap[effectiveKey] = local == null
              ? normalized
              : WordProgress.merge(local, normalized);
        }
      });
    }

    final rawStats = remote['dailyStats'];
    if (rawStats is Map) {
      rawStats.forEach((key, value) {
        if (value is Map) {
          final parsed = DailyStudyStat.fromJson(
            value.map((k, v) => MapEntry(k.toString(), v)),
          );
          final effectiveDate =
              parsed.dateKey.isNotEmpty ? parsed.dateKey : key.toString();
          final normalized = parsed.dateKey.isNotEmpty
              ? parsed
              : DailyStudyStat(
                  dateKey: effectiveDate,
                  reviewedByDevice: parsed.reviewedByDevice,
                  forgotByDevice: parsed.forgotByDevice,
                  studySecondsByDevice: parsed.studySecondsByDevice,
                );
          final local = _dailyStats[effectiveDate];
          _dailyStats[effectiveDate] = local == null
              ? normalized
              : DailyStudyStat.merge(local, normalized);
        }
      });
    }

    final rawCursors = remote['seqCursors'];
    if (rawCursors is Map) {
      rawCursors.forEach((key, value) {
        if (value is Map) {
          final idx = (value['index'] as num?)?.toInt() ?? 0;
          final ts = (value['updatedAt'] as num?)?.toInt() ?? 0;
          final k = key.toString();
          final local = _seqCursors[k];
          if (local == null || ts > local.updatedAt) {
            _seqCursors[k] = (index: math.max(0, idx), updatedAt: ts);
          }
        }
      });
      _persistSeqCursors();
    }
  }

  Future<SyncResult> testSyncConnection() async {
    final result = await _syncService.testConnection(_syncConfig);
    if (result.ok &&
        result.updatedGistId != null &&
        result.updatedGistId!.isNotEmpty &&
        result.updatedGistId != _syncConfig.githubGistId) {
      updateSyncConfig(_syncConfig.copyWith(githubGistId: result.updatedGistId));
    }
    return result;
  }

  Future<SyncResult> syncNow({bool silent = false}) async {
    if (_isSyncing) {
      return const SyncResult(ok: false, message: '正在同步中，请稍候');
    }
    if (!_syncConfig.isConfigured) {
      return const SyncResult(ok: false, message: '尚未配置云同步');
    }

    _isSyncing = true;
    notifyListeners();

    try {
      final result = await _syncService.syncWithRemote(
        _syncConfig,
        buildSyncPayload(),
        (remote) async {
          _mergeRemotePayload(remote);
          _persistProgressAndStats();
          return buildSyncPayload();
        },
      );

      final nextConfig = _syncConfig.copyWith(
        githubGistId: result.updatedGistId ?? _syncConfig.githubGistId,
        lastSyncAt: result.ok
            ? (result.syncedAt ?? DateTime.now().millisecondsSinceEpoch)
            : _syncConfig.lastSyncAt,
        lastSyncStatus: result.message,
      );
      _syncConfig = nextConfig;
      _prefs?.setString(_keySyncConfig, jsonEncode(_syncConfig.toJson()));
      return result;
    } finally {
      _isSyncing = false;
      notifyListeners();
      if (_hasPendingRealtimeSync &&
          _syncConfig.isConfigured &&
          _syncConfig.autoSyncRealtime) {
        _scheduleRealtimeSync();
      }
    }
  }

  String exportBackupJson() {
    final payload = buildSyncPayload();
    payload['settings'] = _settings.toJson();
    return const JsonEncoder.withIndent('  ').convert(payload);
  }

  Future<String> importBackupJson(String raw, {bool replace = false}) async {
    final decoded = jsonDecode(raw);
    if (decoded is! Map) {
      throw const FormatException('备份文件不是有效的 JSON 对象');
    }
    final map = decoded.map((k, v) => MapEntry(k.toString(), v));
    if (!map.containsKey('progress') && !map.containsKey('dailyStats')) {
      throw const FormatException('备份文件缺少 progress / dailyStats 字段');
    }

    if (replace) {
      _progressMap.clear();
      _dailyStats.clear();
    }
    _mergeRemotePayload(map);

    if (map['settings'] is Map) {
      final settingsMap = (map['settings'] as Map)
          .map((k, v) => MapEntry(k.toString(), v));
      _settings = AppSettings.fromJson(settingsMap);
      await _prefs?.setString(_keySettings, jsonEncode(_settings.toJson()));
    }

    _persistProgressAndStats();
    notifyListeners();

    return replace
        ? '已覆盖恢复 ${_progressMap.length} 条词条记录'
        : '已合并导入，当前共 ${_progressMap.length} 条学习记录';
  }

  Future<bool> applyPairingCode(String raw) async {
    final decoded = SyncService.decodePairingCode(raw);
    if (decoded == null) return false;
    updateSyncConfig(
      decoded.copyWith(
        autoSyncOnLaunch: _syncConfig.autoSyncOnLaunch,
        autoSyncOnSessionEnd: _syncConfig.autoSyncOnSessionEnd,
        autoSyncRealtime: _syncConfig.autoSyncRealtime,
      ),
    );
    return true;
  }

  // ---------------------------------------------------------------------------
  // Internal Persistence Helpers
  // ---------------------------------------------------------------------------

  void _storeProgress(String wordKey, WordProgress updated) {
    if (updated.isMeaningful) {
      _progressMap[wordKey] = updated;
    } else {
      _progressMap.remove(wordKey);
    }
    _persistProgressAndStats();
    notifyListeners();
    _scheduleRealtimeSync();
  }

  void _persistProgressAndStats() {
    final prefs = _prefs;
    if (prefs == null) return;
    final pJson = <String, dynamic>{};
    _progressMap.forEach((k, v) {
      if (v.isMeaningful) {
        pJson[k] = v.toJson();
      }
    });
    final sJson = <String, dynamic>{};
    _dailyStats.forEach((k, v) {
      sJson[k] = v.toJson();
    });
    prefs.setString(_keyProgress, jsonEncode(pJson));
    prefs.setString(_keyDailyStats, jsonEncode(sJson));
  }

  void _restoreProgress(String? raw) {
    if (raw == null || raw.isEmpty) return;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        decoded.forEach((k, v) {
          if (v is Map) {
            final item = WordProgress.fromJson(
              v.map((ek, ev) => MapEntry(ek.toString(), ev)),
            );
            final key = item.wordKey.isNotEmpty ? item.wordKey : k.toString();
            _progressMap[key] = item;
          }
        });
      }
    } catch (_) {
      // Ignore corrupted local cache safely.
    }
  }

  void _restoreDailyStats(String? raw) {
    if (raw == null || raw.isEmpty) return;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        decoded.forEach((k, v) {
          if (v is Map) {
            final item = DailyStudyStat.fromJson(
              v.map((ek, ev) => MapEntry(ek.toString(), ev)),
            );
            final key = item.dateKey.isNotEmpty ? item.dateKey : k.toString();
            _dailyStats[key] = item;
          }
        });
      }
    } catch (_) {
      // Ignore corrupted local cache safely.
    }
  }

  void _restoreSettings(String? raw) {
    if (raw == null || raw.isEmpty) return;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        _settings = AppSettings.fromJson(
          decoded.map((k, v) => MapEntry(k.toString(), v)),
        );
      }
    } catch (_) {
      _settings = const AppSettings();
    }
  }

  void _restoreSyncConfig(String? raw) {
    if (raw == null || raw.isEmpty) return;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        _syncConfig = SyncConfig.fromJson(
          decoded.map((k, v) => MapEntry(k.toString(), v)),
        );
      }
    } catch (_) {
      _syncConfig = const SyncConfig();
    }
  }

  void _restoreActiveSession(String? raw) {
    if (raw == null || raw.isEmpty) return;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        final snapshot = StudySessionSnapshot.fromJson(
          decoded.map((k, v) => MapEntry(k.toString(), v)),
        );
        if (snapshot.isValid) {
          _activeSession = snapshot;
        }
      }
    } catch (_) {
      _activeSession = null;
    }
  }

  void _persistSeqCursors() {
    final prefs = _prefs;
    if (prefs == null) return;
    final map = <String, dynamic>{};
    _seqCursors.forEach((k, v) {
      map[k] = {'index': v.index, 'updatedAt': v.updatedAt};
    });
    prefs.setString(_keySeqCursors, jsonEncode(map));
  }

  void _restoreSeqCursors(String? raw) {
    if (raw == null || raw.isEmpty) return;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        decoded.forEach((k, v) {
          if (v is Map) {
            final idx = (v['index'] as num?)?.toInt() ?? 0;
            final ts = (v['updatedAt'] as num?)?.toInt() ?? 0;
            _seqCursors[k.toString()] = (index: math.max(0, idx), updatedAt: ts);
          }
        });
      }
    } catch (_) {
      // Ignore corrupted local cache safely.
    }
  }

  static String formatDateKey(DateTime dt) {
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  static String _generateDeviceId() {
    const chars = 'abcdefghijklmnopqrstuvwxyz0123456789';
    math.Random rng;
    try {
      rng = math.Random.secure();
    } catch (_) {
      rng = math.Random();
    }
    return List.generate(12, (_) => chars[rng.nextInt(chars.length)]).join();
  }
}
