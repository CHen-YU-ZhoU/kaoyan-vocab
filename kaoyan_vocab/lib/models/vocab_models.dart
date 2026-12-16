import 'dart:math' as math;

import 'package:flutter/material.dart' show Color, ThemeMode;

/// Single vocabulary entry from assets/vocab_compact.json.
class VocabEntry {
  const VocabEntry({
    required this.id,
    required this.wordKey,
    required this.word,
    required this.meaning,
    required this.unit,
    required this.lesson,
    required this.order,
    this.mnemonic = '',
  });

  final String id;
  final String wordKey;
  final String word;
  final String meaning;
  final int unit;
  final int lesson;
  final int order;
  final String mnemonic;

  String get shortLocation => 'U$unit·L$lesson';

  bool get hasMnemonic => mnemonic.isNotEmpty;

  factory VocabEntry.fromJson(Map<String, dynamic> json) {
    final rawWord = (json['word'] as String? ?? '').trim();
    final rawKey = (json['wordKey'] as String? ?? rawWord.toLowerCase()).trim();
    return VocabEntry(
      id: json['id'] as String? ?? '',
      wordKey: rawKey,
      word: rawWord,
      meaning: (json['meaning'] as String? ?? '').trim(),
      unit: (json['unit'] as num?)?.toInt() ?? 0,
      lesson: (json['lesson'] as num?)?.toInt() ?? 0,
      order: (json['order'] as num?)?.toInt() ?? 0,
      mnemonic: (json['mnemonic'] as String? ?? '').trim(),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'wordKey': wordKey,
    'word': word,
    'meaning': meaning,
    'unit': unit,
    'lesson': lesson,
    'order': order,
    if (mnemonic.isNotEmpty) 'mnemonic': mnemonic,
  };
}

class LessonMeta {
  const LessonMeta({
    required this.lesson,
    required this.title,
    required this.count,
  });

  final int lesson;
  final String title;
  final int count;

  factory LessonMeta.fromJson(Map<String, dynamic> json) {
    final lesson = (json['lesson'] as num?)?.toInt() ?? 0;
    return LessonMeta(
      lesson: lesson,
      title: json['title'] as String? ?? 'Lesson $lesson',
      count: (json['count'] as num?)?.toInt() ?? 0,
    );
  }
}

class UnitMeta {
  const UnitMeta({
    required this.unit,
    required this.title,
    required this.count,
    required this.lessons,
  });

  final int unit;
  final String title;
  final int count;
  final List<LessonMeta> lessons;

  factory UnitMeta.fromJson(Map<String, dynamic> json) {
    final unit = (json['unit'] as num?)?.toInt() ?? 0;
    final rawLessons = json['lessons'] as List<dynamic>? ?? const [];
    return UnitMeta(
      unit: unit,
      title: json['title'] as String? ?? 'Unit $unit',
      count: (json['count'] as num?)?.toInt() ?? 0,
      lessons: List<LessonMeta>.unmodifiable(
        rawLessons
            .whereType<Map<String, dynamic>>()
            .map(LessonMeta.fromJson),
      ),
    );
  }
}

class VocabDataset {
  VocabDataset({
    required this.version,
    required this.source,
    required this.totalEntries,
    required this.uniqueWords,
    required List<UnitMeta> units,
    required List<VocabEntry> entries,
  }) : units = List<UnitMeta>.unmodifiable(units),
       entries = List<VocabEntry>.unmodifiable(entries) {
    final byId = <String, VocabEntry>{};
    final byUnit = <int, List<VocabEntry>>{};
    final byLesson = <int, List<VocabEntry>>{};
    final byWordKey = <String, List<VocabEntry>>{};
    final seenWordKeys = <String>{};
    final orderedWordKeys = <String>[];

    for (final entry in this.entries) {
      byId[entry.id] = entry;
      (byUnit[entry.unit] ??= <VocabEntry>[]).add(entry);
      (byLesson[entry.lesson] ??= <VocabEntry>[]).add(entry);
      (byWordKey[entry.wordKey] ??= <VocabEntry>[]).add(entry);
      if (seenWordKeys.add(entry.wordKey)) {
        orderedWordKeys.add(entry.wordKey);
      }
    }

    entryById = Map<String, VocabEntry>.unmodifiable(byId);
    entriesByUnit = Map<int, List<VocabEntry>>.unmodifiable({
      for (final e in byUnit.entries)
        e.key: List<VocabEntry>.unmodifiable(e.value),
    });
    entriesByLesson = Map<int, List<VocabEntry>>.unmodifiable({
      for (final e in byLesson.entries)
        e.key: List<VocabEntry>.unmodifiable(e.value),
    });
    entriesByWordKey = Map<String, List<VocabEntry>>.unmodifiable({
      for (final e in byWordKey.entries)
        e.key: List<VocabEntry>.unmodifiable(e.value),
    });
    uniqueWordKeys = List<String>.unmodifiable(orderedWordKeys);

    final unitMap = <int, UnitMeta>{};
    final lessonMap = <int, LessonMeta>{};
    final lessonToUnit = <int, int>{};
    for (final u in this.units) {
      unitMap[u.unit] = u;
      for (final l in u.lessons) {
        lessonMap[l.lesson] = l;
        lessonToUnit[l.lesson] = u.unit;
      }
    }
    unitById = Map<int, UnitMeta>.unmodifiable(unitMap);
    lessonById = Map<int, LessonMeta>.unmodifiable(lessonMap);
    unitForLesson = Map<int, int>.unmodifiable(lessonToUnit);
  }

  final int version;
  final String source;
  final int totalEntries;
  final int uniqueWords;
  final List<UnitMeta> units;
  final List<VocabEntry> entries;

  late final Map<String, VocabEntry> entryById;
  late final Map<int, List<VocabEntry>> entriesByUnit;
  late final Map<int, List<VocabEntry>> entriesByLesson;
  late final Map<String, List<VocabEntry>> entriesByWordKey;
  late final List<String> uniqueWordKeys;
  late final Map<int, UnitMeta> unitById;
  late final Map<int, LessonMeta> lessonById;
  late final Map<int, int> unitForLesson;

  factory VocabDataset.fromJson(Map<String, dynamic> json) {
    final rawUnits = json['units'] as List<dynamic>? ?? const [];
    final rawEntries = json['entries'] as List<dynamic>? ?? const [];
    final units = rawUnits
        .whereType<Map<String, dynamic>>()
        .map(UnitMeta.fromJson)
        .toList();
    final entries = rawEntries
        .whereType<Map<String, dynamic>>()
        .map(VocabEntry.fromJson)
        .toList();
    return VocabDataset(
      version: (json['version'] as num?)?.toInt() ?? 1,
      source: json['source'] as String? ?? '',
      totalEntries: (json['totalEntries'] as num?)?.toInt() ?? entries.length,
      uniqueWords: (json['uniqueWords'] as num?)?.toInt() ?? entries.length,
      units: units,
      entries: entries,
    );
  }
}

/// Per-word CRDT + LWW progress linked by wordKey across repeated lessons.
class WordProgress {
  WordProgress({
    required this.wordKey,
    Map<String, int> forgetByDevice = const {},
    Map<String, int> knowByDevice = const {},
    this.resetEpochMs = 0,
    this.starred = false,
    this.starredAt = 0,
    this.mastered = false,
    this.masteredAt = 0,
    this.note = '',
    this.noteUpdatedAt = 0,
    this.lastForgotAt = 0,
    this.lastKnownAt = 0,
    this.lastReviewedAt = 0,
  }) : forgetByDevice = Map<String, int>.unmodifiable(forgetByDevice),
       knowByDevice = Map<String, int>.unmodifiable(knowByDevice);

  factory WordProgress.empty(String wordKey) => WordProgress(wordKey: wordKey);

  final String wordKey;
  final Map<String, int> forgetByDevice;
  final Map<String, int> knowByDevice;
  final int resetEpochMs;
  final bool starred;
  final int starredAt;
  final bool mastered;
  final int masteredAt;
  final String note;
  final int noteUpdatedAt;
  final int lastForgotAt;
  final int lastKnownAt;
  final int lastReviewedAt;

  int get forgetCount => forgetByDevice.values.fold(0, (sum, v) => sum + v);

  int get knowCount => knowByDevice.values.fold(0, (sum, v) => sum + v);

  bool get hasReviewed => forgetCount > 0 || knowCount > 0;

  /// Cumulative error state (used by ReviewHub "词本 · 错词"):
  /// once forgotten, remains in the error book until manually marked mastered or reset.
  bool get isActiveError => forgetCount > 0 && !mastered;

  /// Latest-outcome overwrite error state (used by CoursesPage "课程"):
  /// cleared immediately when later marked known; overwritten back to error if forgotten again.
  bool get isLatestError {
    if (forgetCount <= 0 || mastered) return false;
    if (lastForgotAt > 0 || lastKnownAt > 0) {
      return lastForgotAt > lastKnownAt;
    }
    return true;
  }

  bool get isMeaningful =>
      hasReviewed ||
      starred ||
      mastered ||
      note.isNotEmpty ||
      resetEpochMs > 0;

  WordProgress copyWith({
    Map<String, int>? forgetByDevice,
    Map<String, int>? knowByDevice,
    int? resetEpochMs,
    bool? starred,
    int? starredAt,
    bool? mastered,
    int? masteredAt,
    String? note,
    int? noteUpdatedAt,
    int? lastForgotAt,
    int? lastKnownAt,
    int? lastReviewedAt,
  }) {
    return WordProgress(
      wordKey: wordKey,
      forgetByDevice: forgetByDevice ?? this.forgetByDevice,
      knowByDevice: knowByDevice ?? this.knowByDevice,
      resetEpochMs: resetEpochMs ?? this.resetEpochMs,
      starred: starred ?? this.starred,
      starredAt: starredAt ?? this.starredAt,
      mastered: mastered ?? this.mastered,
      masteredAt: masteredAt ?? this.masteredAt,
      note: note ?? this.note,
      noteUpdatedAt: noteUpdatedAt ?? this.noteUpdatedAt,
      lastForgotAt: lastForgotAt ?? this.lastForgotAt,
      lastKnownAt: lastKnownAt ?? this.lastKnownAt,
      lastReviewedAt: lastReviewedAt ?? this.lastReviewedAt,
    );
  }

  factory WordProgress.fromJson(Map<String, dynamic> json) {
    return WordProgress(
      wordKey: json['wordKey'] as String? ?? '',
      forgetByDevice: _parseIntMap(json['forgetByDevice']),
      knowByDevice: _parseIntMap(json['knowByDevice']),
      resetEpochMs: (json['resetEpochMs'] as num?)?.toInt() ?? 0,
      starred: json['starred'] as bool? ?? false,
      starredAt: (json['starredAt'] as num?)?.toInt() ?? 0,
      mastered: json['mastered'] as bool? ?? false,
      masteredAt: (json['masteredAt'] as num?)?.toInt() ?? 0,
      note: json['note'] as String? ?? '',
      noteUpdatedAt: (json['noteUpdatedAt'] as num?)?.toInt() ?? 0,
      lastForgotAt: (json['lastForgotAt'] as num?)?.toInt() ?? 0,
      lastKnownAt: (json['lastKnownAt'] as num?)?.toInt() ?? 0,
      lastReviewedAt: (json['lastReviewedAt'] as num?)?.toInt() ?? 0,
    );
  }

  Map<String, dynamic> toJson() => {
    'wordKey': wordKey,
    'forgetByDevice': forgetByDevice,
    'knowByDevice': knowByDevice,
    'resetEpochMs': resetEpochMs,
    'starred': starred,
    'starredAt': starredAt,
    'mastered': mastered,
    'masteredAt': masteredAt,
    'note': note,
    'noteUpdatedAt': noteUpdatedAt,
    'lastForgotAt': lastForgotAt,
    'lastKnownAt': lastKnownAt,
    'lastReviewedAt': lastReviewedAt,
  };

  /// CRDT counter merge + LWW field merge for conflict-free multi-device sync.
  static WordProgress merge(WordProgress a, WordProgress b) {
    final Map<String, int> mergedForget;
    final Map<String, int> mergedKnow;
    final int mergedResetEpoch;

    if (a.resetEpochMs > b.resetEpochMs) {
      mergedForget = a.forgetByDevice;
      mergedKnow = a.knowByDevice;
      mergedResetEpoch = a.resetEpochMs;
    } else if (b.resetEpochMs > a.resetEpochMs) {
      mergedForget = b.forgetByDevice;
      mergedKnow = b.knowByDevice;
      mergedResetEpoch = b.resetEpochMs;
    } else {
      mergedForget = _mergeMaxIntMaps(a.forgetByDevice, b.forgetByDevice);
      mergedKnow = _mergeMaxIntMaps(a.knowByDevice, b.knowByDevice);
      mergedResetEpoch = a.resetEpochMs;
    }

    final bool mergedStarred;
    final int mergedStarredAt;
    if (a.starredAt > b.starredAt) {
      mergedStarred = a.starred;
      mergedStarredAt = a.starredAt;
    } else if (b.starredAt > a.starredAt) {
      mergedStarred = b.starred;
      mergedStarredAt = b.starredAt;
    } else {
      mergedStarred = a.starred || b.starred;
      mergedStarredAt = a.starredAt;
    }

    final bool mergedMastered;
    final int mergedMasteredAt;
    if (a.masteredAt > b.masteredAt) {
      mergedMastered = a.mastered;
      mergedMasteredAt = a.masteredAt;
    } else if (b.masteredAt > a.masteredAt) {
      mergedMastered = b.mastered;
      mergedMasteredAt = b.masteredAt;
    } else {
      mergedMastered = a.mastered || b.mastered;
      mergedMasteredAt = a.masteredAt;
    }

    final String mergedNote;
    final int mergedNoteUpdatedAt;
    if (a.noteUpdatedAt >= b.noteUpdatedAt) {
      mergedNote = a.note;
      mergedNoteUpdatedAt = a.noteUpdatedAt;
    } else {
      mergedNote = b.note;
      mergedNoteUpdatedAt = b.noteUpdatedAt;
    }

    return WordProgress(
      wordKey: a.wordKey.isNotEmpty ? a.wordKey : b.wordKey,
      forgetByDevice: mergedForget,
      knowByDevice: mergedKnow,
      resetEpochMs: mergedResetEpoch,
      starred: mergedStarred,
      starredAt: mergedStarredAt,
      mastered: mergedMastered,
      masteredAt: mergedMasteredAt,
      note: mergedNote,
      noteUpdatedAt: mergedNoteUpdatedAt,
      lastForgotAt: math.max(a.lastForgotAt, b.lastForgotAt),
      lastKnownAt: math.max(a.lastKnownAt, b.lastKnownAt),
      lastReviewedAt: math.max(a.lastReviewedAt, b.lastReviewedAt),
    );
  }
}

class DailyStudyStat {
  DailyStudyStat({
    required this.dateKey,
    Map<String, int> reviewedByDevice = const {},
    Map<String, int> forgotByDevice = const {},
    Map<String, int> studySecondsByDevice = const {},
  }) : reviewedByDevice = Map<String, int>.unmodifiable(reviewedByDevice),
       forgotByDevice = Map<String, int>.unmodifiable(forgotByDevice),
       studySecondsByDevice = Map<String, int>.unmodifiable(
         studySecondsByDevice,
       );

  final String dateKey;
  final Map<String, int> reviewedByDevice;
  final Map<String, int> forgotByDevice;
  final Map<String, int> studySecondsByDevice;

  int get totalReviewed => reviewedByDevice.values.fold(0, (sum, v) => sum + v);

  int get totalForgot => forgotByDevice.values.fold(0, (sum, v) => sum + v);

  int get totalStudySeconds =>
      studySecondsByDevice.values.fold(0, (sum, v) => sum + v);

  DailyStudyStat copyWith({
    Map<String, int>? reviewedByDevice,
    Map<String, int>? forgotByDevice,
    Map<String, int>? studySecondsByDevice,
  }) {
    return DailyStudyStat(
      dateKey: dateKey,
      reviewedByDevice: reviewedByDevice ?? this.reviewedByDevice,
      forgotByDevice: forgotByDevice ?? this.forgotByDevice,
      studySecondsByDevice: studySecondsByDevice ?? this.studySecondsByDevice,
    );
  }

  factory DailyStudyStat.fromJson(Map<String, dynamic> json) {
    return DailyStudyStat(
      dateKey: json['dateKey'] as String? ?? '',
      reviewedByDevice: _parseIntMap(json['reviewedByDevice']),
      forgotByDevice: _parseIntMap(json['forgotByDevice']),
      studySecondsByDevice: _parseIntMap(json['studySecondsByDevice']),
    );
  }

  Map<String, dynamic> toJson() => {
    'dateKey': dateKey,
    'reviewedByDevice': reviewedByDevice,
    'forgotByDevice': forgotByDevice,
    'studySecondsByDevice': studySecondsByDevice,
  };

  static DailyStudyStat merge(DailyStudyStat a, DailyStudyStat b) {
    return DailyStudyStat(
      dateKey: a.dateKey.isNotEmpty ? a.dateKey : b.dateKey,
      reviewedByDevice: _mergeMaxIntMaps(
        a.reviewedByDevice,
        b.reviewedByDevice,
      ),
      forgotByDevice: _mergeMaxIntMaps(a.forgotByDevice, b.forgotByDevice),
      studySecondsByDevice: _mergeMaxIntMaps(
        a.studySecondsByDevice,
        b.studySecondsByDevice,
      ),
    );
  }
}

enum StudyOrder {
  original('顺序'),
  shuffle('乱序'),
  mostForgotten('错词优先');

  const StudyOrder(this.label);
  final String label;

  static StudyOrder fromName(String? raw) {
    return StudyOrder.values.firstWhere(
      (e) => e.name == raw,
      orElse: () => StudyOrder.original,
    );
  }
}

class StudySessionSnapshot {
  StudySessionSnapshot({
    required this.title,
    required List<String> queueIds,
    required this.currentIndex,
    required this.requeueEnabled,
    required this.reverseMode,
    required this.order,
    required this.knownInSession,
    required this.forgotInSession,
    required this.updatedAt,
  }) : queueIds = List<String>.unmodifiable(queueIds);

  final String title;
  final List<String> queueIds;
  final int currentIndex;
  final bool requeueEnabled;
  final bool reverseMode;
  final StudyOrder order;
  final int knownInSession;
  final int forgotInSession;
  final int updatedAt;

  bool get isValid => queueIds.isNotEmpty && currentIndex < queueIds.length;

  StudySessionSnapshot copyWith({
    String? title,
    List<String>? queueIds,
    int? currentIndex,
    bool? requeueEnabled,
    bool? reverseMode,
    StudyOrder? order,
    int? knownInSession,
    int? forgotInSession,
    int? updatedAt,
  }) {
    return StudySessionSnapshot(
      title: title ?? this.title,
      queueIds: queueIds ?? this.queueIds,
      currentIndex: currentIndex ?? this.currentIndex,
      requeueEnabled: requeueEnabled ?? this.requeueEnabled,
      reverseMode: reverseMode ?? this.reverseMode,
      order: order ?? this.order,
      knownInSession: knownInSession ?? this.knownInSession,
      forgotInSession: forgotInSession ?? this.forgotInSession,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  factory StudySessionSnapshot.fromJson(Map<String, dynamic> json) {
    final rawIds = json['queueIds'] as List<dynamic>? ?? const [];
    return StudySessionSnapshot(
      title: json['title'] as String? ?? '学习进度',
      queueIds: rawIds.map((e) => e.toString()).toList(),
      currentIndex: (json['currentIndex'] as num?)?.toInt() ?? 0,
      requeueEnabled: json['requeueEnabled'] as bool? ?? true,
      reverseMode: json['reverseMode'] as bool? ?? false,
      order: StudyOrder.fromName(json['order'] as String?),
      knownInSession: (json['knownInSession'] as num?)?.toInt() ?? 0,
      forgotInSession: (json['forgotInSession'] as num?)?.toInt() ?? 0,
      updatedAt: (json['updatedAt'] as num?)?.toInt() ?? 0,
    );
  }

  Map<String, dynamic> toJson() => {
    'title': title,
    'queueIds': queueIds,
    'currentIndex': currentIndex,
    'requeueEnabled': requeueEnabled,
    'reverseMode': reverseMode,
    'order': order.name,
    'knownInSession': knownInSession,
    'forgotInSession': forgotInSession,
    'updatedAt': updatedAt,
  };
}

enum SyncProviderType {
  none('未开启'),
  googleAppsScript('Google Drive (Apps Script)'),
  githubGist('GitHub Secret Gist');

  const SyncProviderType(this.label);
  final String label;

  static SyncProviderType fromName(String? raw) {
    return SyncProviderType.values.firstWhere(
      (e) => e.name == raw,
      orElse: () => SyncProviderType.none,
    );
  }
}

class SyncConfig {
  const SyncConfig({
    this.provider = SyncProviderType.none,
    this.gasUrl = '',
    this.gasToken = '',
    this.githubToken = '',
    this.githubGistId = '',
    this.autoSyncOnLaunch = true,
    this.autoSyncOnSessionEnd = true,
    this.autoSyncRealtime = true,
    this.lastSyncAt = 0,
    this.lastSyncStatus = '',
  });

  final SyncProviderType provider;
  final String gasUrl;
  final String gasToken;
  final String githubToken;
  final String githubGistId;
  final bool autoSyncOnLaunch;
  final bool autoSyncOnSessionEnd;
  final bool autoSyncRealtime;
  final int lastSyncAt;
  final String lastSyncStatus;

  bool get isConfigured {
    switch (provider) {
      case SyncProviderType.none:
        return false;
      case SyncProviderType.googleAppsScript:
        return gasUrl.trim().isNotEmpty && gasToken.trim().isNotEmpty;
      case SyncProviderType.githubGist:
        return githubToken.trim().isNotEmpty;
    }
  }

  SyncConfig copyWith({
    SyncProviderType? provider,
    String? gasUrl,
    String? gasToken,
    String? githubToken,
    String? githubGistId,
    bool? autoSyncOnLaunch,
    bool? autoSyncOnSessionEnd,
    bool? autoSyncRealtime,
    int? lastSyncAt,
    String? lastSyncStatus,
  }) {
    return SyncConfig(
      provider: provider ?? this.provider,
      gasUrl: gasUrl ?? this.gasUrl,
      gasToken: gasToken ?? this.gasToken,
      githubToken: githubToken ?? this.githubToken,
      githubGistId: githubGistId ?? this.githubGistId,
      autoSyncOnLaunch: autoSyncOnLaunch ?? this.autoSyncOnLaunch,
      autoSyncOnSessionEnd: autoSyncOnSessionEnd ?? this.autoSyncOnSessionEnd,
      autoSyncRealtime: autoSyncRealtime ?? this.autoSyncRealtime,
      lastSyncAt: lastSyncAt ?? this.lastSyncAt,
      lastSyncStatus: lastSyncStatus ?? this.lastSyncStatus,
    );
  }

  factory SyncConfig.fromJson(Map<String, dynamic> json) {
    return SyncConfig(
      provider: SyncProviderType.fromName(json['provider'] as String?),
      gasUrl: json['gasUrl'] as String? ?? '',
      gasToken: json['gasToken'] as String? ?? '',
      githubToken: json['githubToken'] as String? ?? '',
      githubGistId: json['githubGistId'] as String? ?? '',
      autoSyncOnLaunch: json['autoSyncOnLaunch'] as bool? ?? true,
      autoSyncOnSessionEnd: json['autoSyncOnSessionEnd'] as bool? ?? true,
      autoSyncRealtime: json['autoSyncRealtime'] as bool? ?? true,
      lastSyncAt: (json['lastSyncAt'] as num?)?.toInt() ?? 0,
      lastSyncStatus: json['lastSyncStatus'] as String? ?? '',
    );
  }

  Map<String, dynamic> toJson() => {
    'provider': provider.name,
    'gasUrl': gasUrl,
    'gasToken': gasToken,
    'githubToken': githubToken,
    'githubGistId': githubGistId,
    'autoSyncOnLaunch': autoSyncOnLaunch,
    'autoSyncOnSessionEnd': autoSyncOnSessionEnd,
    'autoSyncRealtime': autoSyncRealtime,
    'lastSyncAt': lastSyncAt,
    'lastSyncStatus': lastSyncStatus,
  };
}

enum AppPalette {
  ocean('蔚海蓝', Color(0xFF006494)),
  emerald('松石绿', Color(0xFF006B58)),
  indigo('鸢尾靛', Color(0xFF4355B9)),
  terracotta('陶土暖', Color(0xFFA24B2D));

  const AppPalette(this.label, this.seedColor);
  final String label;
  final Color seedColor;

  static AppPalette fromName(String? raw) {
    return AppPalette.values.firstWhere(
      (e) => e.name == raw,
      orElse: () => AppPalette.ocean,
    );
  }
}

class AppSettings {
  const AppSettings({
    this.themeMode = ThemeMode.system,
    this.useDynamicColor = false,
    this.palette = AppPalette.ocean,
    this.autoSpeak = true,
    this.speechRate = 1.0,
    this.accent = 'en-US',
    this.requeueForgotten = true,
    this.defaultShuffle = false,
    this.reverseMode = false,
  });

  final ThemeMode themeMode;
  final bool useDynamicColor;
  final AppPalette palette;
  final bool autoSpeak;
  /// User-facing playback speed multiplier where 1.0 is normal speed (0.5x .. 1.5x).
  final double speechRate;
  final String accent;
  final bool requeueForgotten;
  final bool defaultShuffle;
  final bool reverseMode;

  AppSettings copyWith({
    ThemeMode? themeMode,
    bool? useDynamicColor,
    AppPalette? palette,
    bool? autoSpeak,
    double? speechRate,
    String? accent,
    bool? requeueForgotten,
    bool? defaultShuffle,
    bool? reverseMode,
  }) {
    return AppSettings(
      themeMode: themeMode ?? this.themeMode,
      useDynamicColor: useDynamicColor ?? this.useDynamicColor,
      palette: palette ?? this.palette,
      autoSpeak: autoSpeak ?? this.autoSpeak,
      speechRate: speechRate ?? this.speechRate,
      accent: accent ?? this.accent,
      requeueForgotten: requeueForgotten ?? this.requeueForgotten,
      defaultShuffle: defaultShuffle ?? this.defaultShuffle,
      reverseMode: reverseMode ?? this.reverseMode,
    );
  }

  factory AppSettings.fromJson(Map<String, dynamic> json) {
    final rawTheme = json['themeMode'] as String?;
    final themeMode = ThemeMode.values.firstWhere(
      (e) => e.name == rawTheme,
      orElse: () => ThemeMode.system,
    );
    final rawRate = (json['speechRate'] as num?)?.toDouble();
    final isV2Scale = json['speechRateScale'] == 'v2';
    final double normalizedRate;
    if (rawRate == null) {
      normalizedRate = 1.0;
    } else if (isV2Scale) {
      normalizedRate = rawRate.clamp(0.5, 1.5);
    } else {
      // Migrate legacy flutter_tts scale (0.48 == 1.0x) to human-readable 1.0x scale.
      normalizedRate = ((rawRate / 0.48) * 10).round() / 10.0;
    }
    return AppSettings(
      themeMode: themeMode,
      useDynamicColor: json['useDynamicColor'] as bool? ?? false,
      palette: AppPalette.fromName(json['palette'] as String?),
      autoSpeak: json['autoSpeak'] as bool? ?? true,
      speechRate: normalizedRate.clamp(0.5, 1.5),
      accent: json['accent'] == 'en-GB' ? 'en-GB' : 'en-US',
      requeueForgotten: json['requeueForgotten'] as bool? ?? true,
      defaultShuffle: json['defaultShuffle'] as bool? ?? false,
      reverseMode: json['reverseMode'] as bool? ?? false,
    );
  }

  Map<String, dynamic> toJson() => {
    'themeMode': themeMode.name,
    'useDynamicColor': useDynamicColor,
    'palette': palette.name,
    'autoSpeak': autoSpeak,
    'speechRate': speechRate,
    'speechRateScale': 'v2',
    'accent': accent,
    'requeueForgotten': requeueForgotten,
    'defaultShuffle': defaultShuffle,
    'reverseMode': reverseMode,
  };
}

/// Snapshot captured before a single markForgot/markKnown for exact rollback.
class UndoRecord {
  const UndoRecord({
    required this.wordKey,
    required this.previousProgress,
    required this.dateKey,
    required this.previousDailyStat,
  });

  final String wordKey;
  final WordProgress? previousProgress;
  final String dateKey;
  final DailyStudyStat? previousDailyStat;
}

class ScopeProgressSummary {
  const ScopeProgressSummary({
    required this.totalEntries,
    required this.totalUnique,
    required this.reviewedUnique,
    required this.activeErrorUnique,
    required this.latestErrorUnique,
    required this.starredUnique,
    required this.masteredUnique,
  });

  final int totalEntries;
  final int totalUnique;
  final int reviewedUnique;
  /// Cumulative errors (ReviewHub).
  final int activeErrorUnique;
  /// Latest-outcome overwrite errors (CoursesPage).
  final int latestErrorUnique;
  final int starredUnique;
  final int masteredUnique;

  double get reviewedRatio =>
      totalUnique == 0 ? 0.0 : (reviewedUnique / totalUnique).clamp(0.0, 1.0);

  int get cleanKnownUnique =>
      math.max(0, reviewedUnique - activeErrorUnique);

  int get cleanLatestKnownUnique =>
      math.max(0, reviewedUnique - latestErrorUnique);

  double get latestMasteryRatio => totalUnique == 0
      ? 0.0
      : (cleanLatestKnownUnique / totalUnique).clamp(0.0, 1.0);

  double get masteryRatio =>
      totalUnique == 0 ? 0.0 : (cleanKnownUnique / totalUnique).clamp(0.0, 1.0);
}

Map<String, int> _parseIntMap(dynamic raw) {
  if (raw is! Map) return const {};
  final result = <String, int>{};
  raw.forEach((key, value) {
    final k = key.toString();
    final v = (value as num?)?.toInt() ?? 0;
    if (k.isNotEmpty && v > 0) {
      result[k] = v;
    }
  });
  return result;
}

Map<String, int> _mergeMaxIntMaps(Map<String, int> a, Map<String, int> b) {
  final result = Map<String, int>.from(a);
  b.forEach((key, value) {
    final existing = result[key] ?? 0;
    if (value > existing) {
      result[key] = value;
    }
  });
  return result;
}
