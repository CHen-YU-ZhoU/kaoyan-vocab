import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:kaoyan_vocab/main.dart';
import 'package:kaoyan_vocab/models/vocab_models.dart';
import 'package:kaoyan_vocab/pages/flashcard_page.dart';
import 'package:kaoyan_vocab/services/sync_service.dart';
import 'package:kaoyan_vocab/services/tts_service.dart';
import 'package:kaoyan_vocab/services/vocab_store.dart';
import 'package:kaoyan_vocab/widgets/expressive_components.dart';
import 'package:kaoyan_vocab/widgets/ui_inspector.dart';

void main() {
  test('WordProgress CRDT counter merge and LWW semantics', () {
    final a = WordProgress(
      wordKey: 'ambition',
      forgetByDevice: const {'devA': 2, 'devB': 1},
      knowByDevice: const {'devA': 3},
      starred: true,
      starredAt: 200,
      mastered: false,
      masteredAt: 100,
      note: 'old note',
      noteUpdatedAt: 100,
      lastForgotAt: 500,
      lastReviewedAt: 600,
    );
    final b = WordProgress(
      wordKey: 'ambition',
      forgetByDevice: const {'devA': 1, 'devB': 4},
      knowByDevice: const {'devB': 2},
      starred: false,
      starredAt: 100,
      mastered: true,
      masteredAt: 300,
      note: 'new note',
      noteUpdatedAt: 300,
      lastForgotAt: 400,
      lastReviewedAt: 700,
    );

    final merged = WordProgress.merge(a, b);
    expect(merged.forgetCount, 6); // max(2,1) + max(1,4)
    expect(merged.knowCount, 5); // 3 + 2
    expect(merged.starred, isTrue);
    expect(merged.mastered, isTrue);
    expect(merged.note, 'new note');
    expect(merged.lastForgotAt, 500);
    expect(merged.lastReviewedAt, 700);
  });

  test('WordProgress resetEpochMs wins over stale device counters', () {
    final stale = WordProgress(
      wordKey: 'scarce',
      forgetByDevice: const {'devA': 5, 'devB': 3},
      resetEpochMs: 100,
    );
    final reset = WordProgress(
      wordKey: 'scarce',
      forgetByDevice: const {'devA': 1},
      resetEpochMs: 500,
    );

    final merged = WordProgress.merge(stale, reset);
    expect(merged.resetEpochMs, 500);
    expect(merged.forgetCount, 1);
  });

  test('DailyStudyStat merges per-device reviewed, forgot, and duration', () {
    final a = DailyStudyStat(
      dateKey: '2026-12-15',
      reviewedByDevice: const {'pc': 40, 'phone': 10},
      forgotByDevice: const {'pc': 8},
      studySecondsByDevice: const {'pc': 420, 'phone': 60},
    );
    final b = DailyStudyStat(
      dateKey: '2026-12-15',
      reviewedByDevice: const {'pc': 35, 'phone': 25},
      forgotByDevice: const {'phone': 5},
      studySecondsByDevice: const {'pc': 300, 'phone': 240},
    );

    final merged = DailyStudyStat.merge(a, b);
    expect(merged.totalReviewed, 65);
    expect(merged.totalForgot, 13);
    expect(merged.totalStudySeconds, 660);
  });

  test('SyncService pairing code round-trip for GAS and GitHub Gist', () {
    const gasConfig = SyncConfig(
      provider: SyncProviderType.googleAppsScript,
      gasUrl: 'https://script.google.com/macros/s/demo/exec',
      gasToken: 'demo-secret-key',
    );
    final gasCode = SyncService.encodePairingCode(gasConfig);
    expect(gasCode.startsWith('KVSYNC1:'), isTrue);

    final decodedGas = SyncService.decodePairingCode(
      'https://example.com/app/#pair=$gasCode',
    );
    expect(decodedGas, isNotNull);
    expect(decodedGas!.provider, SyncProviderType.googleAppsScript);
    expect(decodedGas.gasUrl, gasConfig.gasUrl);
    expect(decodedGas.gasToken, gasConfig.gasToken);

    const gistConfig = SyncConfig(
      provider: SyncProviderType.githubGist,
      githubToken: 'ghp_example123',
      githubGistId: 'abc123gist',
    );
    final gistCode = SyncService.encodePairingCode(gistConfig);
    final decodedGist = SyncService.decodePairingCode(gistCode);
    expect(decodedGist, isNotNull);
    expect(decodedGist!.provider, SyncProviderType.githubGist);
    expect(decodedGist.githubToken, gistConfig.githubToken);
    expect(decodedGist.githubGistId, gistConfig.githubGistId);
  });

  test('VocabDataset builds unit, lesson, and unique word indexes', () {
    final ds = VocabDataset.fromJson({
      'version': 1,
      'source': 'test',
      'totalEntries': 2,
      'uniqueWords': 1,
      'units': [
        {
          'unit': 4,
          'title': 'Unit 4',
          'count': 1,
          'lessons': [
            {'lesson': 15, 'title': 'Lesson 15', 'count': 1},
          ],
        },
        {
          'unit': 6,
          'title': 'Unit 6',
          'count': 1,
          'lessons': [
            {'lesson': 21, 'title': 'Lesson 21', 'count': 1},
          ],
        },
      ],
      'entries': [
        {
          'id': 'u4_l15_001',
          'wordKey': 'scared',
          'word': 'scared',
          'meaning': 'adj. 害怕的',
          'unit': 4,
          'lesson': 15,
          'order': 1,
          'mnemonic': 'scare + -ed',
        },
        {
          'id': 'u6_l21_001',
          'wordKey': 'scared',
          'word': 'scared',
          'meaning': 'adj. 害怕的',
          'unit': 6,
          'lesson': 21,
          'order': 2,
        },
      ],
    });

    expect(ds.entries.length, 2);
    expect(ds.uniqueWordKeys, ['scared']);
    expect(ds.entriesByWordKey['scared']?.length, 2);
    expect(ds.entriesByLesson[15]?.first.id, 'u4_l15_001');
    expect(ds.entriesByLesson[15]?.first.hasMnemonic, isTrue);
    expect(ds.entriesByLesson[15]?.first.mnemonic, 'scare + -ed');
    expect(ds.entriesByUnit[6]?.first.id, 'u6_l21_001');
    expect(ds.entriesByUnit[6]?.first.hasMnemonic, isFalse);
  });

  test('AppSettings migrates legacy speechRate (0.48) to 1.0x scale', () {
    final legacy = AppSettings.fromJson({'speechRate': 0.48});
    expect(legacy.speechRate, 1.0);

    final v2 = AppSettings.fromJson({
      'speechRate': 1.2,
      'speechRateScale': 'v2',
    });
    expect(v2.speechRate, 1.2);
  });

  test('Dual error logic: recent-2 window for Courses vs cumulative for ReviewHub', () {
    // 1. Forgotten once -> both Courses (recent-2) and ReviewHub (cumulative) are error
    final p1 = WordProgress(
      wordKey: 'ambition',
      forgetByDevice: const {'devA': 1},
      recentOutcomes: const [
        WordReviewOutcome(ts: 1000, forgot: true, deviceId: 'devA'),
      ],
      lastForgotAt: 1000,
      lastKnownAt: 0,
    );
    expect(p1.isLatestError, isTrue);
    expect(p1.isActiveError, isTrue);

    // 2. Marked known ONCE -> looking back 2 attempts ([forgot, know]) still contains error!
    final p2 = p1.copyWith(
      knowByDevice: const {'devA': 1},
      recentOutcomes: const [
        WordReviewOutcome(ts: 1000, forgot: true, deviceId: 'devA'),
        WordReviewOutcome(ts: 2000, forgot: false, deviceId: 'devA'),
      ],
      lastKnownAt: 2000,
    );
    expect(p2.isLatestError, isTrue);
    expect(p2.isActiveError, isTrue);
    expect(p2.forgetCount, 1);

    // 3. Marked known a SECOND consecutive time -> last 2 attempts ([know, know]) have no error
    final p3 = p2.copyWith(
      knowByDevice: const {'devA': 2},
      recentOutcomes: const [
        WordReviewOutcome(ts: 1000, forgot: true, deviceId: 'devA'),
        WordReviewOutcome(ts: 2000, forgot: false, deviceId: 'devA'),
        WordReviewOutcome(ts: 3000, forgot: false, deviceId: 'devA'),
      ],
      lastKnownAt: 3000,
    );
    expect(p3.isLatestError, isFalse);
    expect(p3.isActiveError, isTrue);

    // 4. Forgotten again later -> back in Courses error window immediately
    final p4 = p3.copyWith(
      forgetByDevice: const {'devA': 2},
      recentOutcomes: const [
        WordReviewOutcome(ts: 1000, forgot: true, deviceId: 'devA'),
        WordReviewOutcome(ts: 2000, forgot: false, deviceId: 'devA'),
        WordReviewOutcome(ts: 3000, forgot: false, deviceId: 'devA'),
        WordReviewOutcome(ts: 4000, forgot: true, deviceId: 'devA'),
      ],
      lastForgotAt: 4000,
    );
    expect(p4.isLatestError, isTrue);
    expect(p4.isActiveError, isTrue);
    expect(p4.forgetCount, 2);

    // 5. Multi-device merge preserves chronological recentOutcomes
    final merged = WordProgress.merge(p3, p4);
    expect(merged.lastForgotAt, 4000);
    expect(merged.lastKnownAt, 3000);
    expect(merged.recentOutcomes.length, 4);
    expect(merged.isLatestError, isTrue);
  });

  test('VocabStore records ReviewHub dwell time and detailed real-time telemetry', () async {
    SharedPreferences.setMockInitialValues({});
    final store = VocabStore();
    await store.initialize();

    // ReviewHub dwell time adds to totalStudySeconds and reviewHubSeconds
    final reviewSessionId = store.startStudySession(
      source: StudyTimeSource.reviewHub,
      title: '词本 · 错词',
      scopeKey: 'review:errors',
    );
    store.recordStudySeconds(
      45,
      source: StudyTimeSource.reviewHub,
      sessionId: reviewSessionId,
      scopeKey: 'review:errors',
    );
    expect(store.todayStudySeconds, 45);
    expect(store.todayReviewHubSeconds, 45);
    expect(store.todayFlashcardSeconds, 0);

    // Flashcard session + recent-2 error window + detailed event logging
    final fcSessionId = store.startStudySession(
      source: StudyTimeSource.flashcard,
      title: 'Lesson 1',
      scopeKey: 'lesson:1',
      order: StudyOrder.original,
      plannedCount: 10,
    );
    store.markForgot(
      'ambition',
      sessionId: fcSessionId,
      scopeKey: 'lesson:1',
      responseMs: 2400,
      flipped: true,
      flipCount: 1,
      ttsCount: 2,
      inputMethod: 'swipe',
    );
    expect(store.progressFor('ambition').isLatestError, isTrue);

    // First know -> still error (last 2: [forgot, know])
    store.markKnown(
      'ambition',
      sessionId: fcSessionId,
      scopeKey: 'lesson:1',
      responseMs: 1100,
      flipped: false,
      inputMethod: 'keyboard',
    );
    expect(store.progressFor('ambition').isLatestError, isTrue);

    // Second consecutive know -> cleared (last 2: [know, know])
    store.markKnown(
      'ambition',
      sessionId: fcSessionId,
      scopeKey: 'lesson:1',
      responseMs: 850,
      flipped: false,
      inputMethod: 'button',
    );
    expect(store.progressFor('ambition').isLatestError, isFalse);

    store.finishStudySession(fcSessionId, completed: true);

    expect(store.telemetryEvents.where((e) => e.type == 'review').length, 3);
    expect(store.telemetryEvents.where((e) => e.type == 'dwell').length, 1);
    expect(store.studySessions.length, 2);

    // Backup round-trip preserves telemetry events and sessions
    final backup = store.exportBackupJson();
    final store2 = VocabStore();
    await store2.initialize();
    await store2.importBackupJson(backup, replace: true);
    expect(store2.todayReviewHubSeconds, 45);
    expect(store2.telemetryEvents.length, store.telemetryEvents.length);
    expect(store2.studySessions.length, store.studySessions.length);
  });

  testWidgets('Wide layout hides nav logo and StatsPage renders uniform heatmap + slim D|W|M',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final store = VocabStore();
    await tester.runAsync(() => store.initialize());
    await tester.pumpWidget(KaoyanVocabApp(store: store));
    await tester.pump(const Duration(milliseconds: 200));

    // 1. Logo must NOT appear in the top-left navigation rail
    expect(find.byType(KaoyanLogoMark), findsNothing);

    // 2. Navigate to Stats tab
    await tester.tap(find.text('统计'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    // 3. Cumulative card has D|W|M (2 sets of D|W|M total) and no "累计 N 词" badge
    expect(find.text('D'), findsNWidgets(2));
    expect(find.text('W'), findsNWidgets(2));
    expect(find.text('M'), findsNWidgets(2));
    expect(find.textContaining('累计 '), findsNothing);
    expect(find.text('学习热图'), findsOneWidget);

    // 4. Switch to ReviewHub tab and verify dwell-time tracking & 2-layer mask + tap-to-speak
    store.markForgot('ambition');
    await tester.tap(find.text('词本'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('错词'), findsOneWidget);

    // Tap word row when unmasked -> plays TTS directly, does NOT open word detail sheet
    final wordFinder = find.text('ambition');
    if (wordFinder.evaluate().isNotEmpty) {
      final beforeTts =
          store.telemetryEvents.where((e) => e.type == 'tts_play').length;
      await tester.tap(wordFinder.first);
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('单卡复习'), findsNothing);
      expect(
        store.telemetryEvents.where((e) => e.type == 'tts_play').length,
        greaterThan(beforeTts),
      );
    }

    // Two-layer mask pill cycles: 遮罩 -> 全遮 -> 显助记 -> 遮罩
    expect(find.text('遮罩'), findsOneWidget);
    await tester.tap(find.text('遮罩'));
    await tester.pump();
    expect(find.text('全遮'), findsOneWidget);

    if (wordFinder.evaluate().isNotEmpty) {
      // Tap 1 in 全遮 -> peels layer 1 (mnemonic first, meaning still masked)
      await tester.tap(wordFinder.first);
      await tester.pump();
      // Tap 2 in 全遮 -> peels layer 2 (translation)
      await tester.tap(wordFinder.first);
      await tester.pump();
    }

    await tester.tap(find.text('全遮'));
    await tester.pump();
    expect(find.text('显助记'), findsOneWidget);

    await tester.tap(find.text('显助记'));
    await tester.pump();
    expect(find.text('遮罩'), findsOneWidget);

    // 5. Open filter deck on wide screen and verify U1 pill stays sleek (<= 40px tall)
    await tester.tap(find.byIcon(Icons.filter_list_rounded));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    final u1Size = tester.getSize(find.text('U1'));
    expect(u1Size.height, lessThan(40));

    expect(tester.takeException(), isNull);
  });

  testWidgets('Flashcard forgot counts on first tap, no double-count on second tap or hint-assisted know, and requeues',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final store = VocabStore();
    await tester.runAsync(() => store.initialize());
    final tts = TtsService();

    const entries = [
      VocabEntry(
        id: 't1',
        wordKey: 'ambition',
        word: 'ambition',
        meaning: 'n. 雄心，抱负',
        unit: 1,
        lesson: 1,
        order: 1,
        mnemonic: 'amb(四处) + it(走) + ion -> 四处奔走追求 -> 雄心',
      ),
      VocabEntry(
        id: 't2',
        wordKey: 'scarce',
        word: 'scarce',
        meaning: 'adj. 稀缺的',
        unit: 1,
        lesson: 1,
        order: 2,
        mnemonic: 's + carce -> 稀少珍贵',
      ),
      VocabEntry(
        id: 't3',
        wordKey: 'vivid',
        word: 'vivid',
        meaning: 'adj. 生动的',
        unit: 1,
        lesson: 1,
        order: 3,
      ),
    ];

    await tester.pumpWidget(
      MaterialApp(
        home: FlashcardPage(
          store: store,
          tts: tts,
          title: 'Test Deck',
          entries: entries,
          requeueEnabled: true,
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));

    // 1. 1st tap on 不会 -> immediately counts 1 forgot & shows hint
    expect(find.text('不会'), findsOneWidget);
    await tester.tap(find.text('不会'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('词根 / 助记提示'), findsOneWidget);
    expect(find.text('仍不会'), findsOneWidget);
    expect(store.progressFor('ambition').forgetCount, 1);

    // Undo on same card rolls back the pending forgot cleanly
    await tester.tap(find.byIcon(Icons.undo_rounded));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(store.progressFor('ambition').forgetCount, 0);
    expect(find.text('不会'), findsOneWidget);

    // Tap 不会 again (counts 1), then tap 仍不会 -> does NOT double count
    await tester.tap(find.text('不会'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(store.progressFor('ambition').forgetCount, 1);

    await tester.tap(find.text('仍不会'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(store.progressFor('ambition').forgetCount, 1);
    expect(store.progressFor('ambition').isLatestError, isTrue);
    expect(find.text('scarce'), findsOneWidget);
    expect(find.text('1 / 4'), findsNothing); // ambition was requeued (3 -> 4)
    expect(find.text('2 / 4'), findsOneWidget);

    // 2. On scarce: tap 不会 (counts 1 forgot), then tap 认识 ->
    // slides right (know direction), backend stays forgot (knowCount == 0), requeues!
    await tester.tap(find.text('不会'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(store.progressFor('scarce').forgetCount, 1);
    expect(store.progressFor('scarce').knowCount, 0);

    await tester.tap(find.text('认识'));
    await tester.pump();
    // Mid-animation check: card moves RIGHT (+x) toward "认识"
    await tester.pump(const Duration(milliseconds: 80));
    final transforms = tester.widgetList<Transform>(find.byType(Transform));
    final movedRight = transforms.any((t) => t.transform.getTranslation().x > 0);
    expect(movedRight, isTrue);

    await tester.pump(const Duration(milliseconds: 400));
    expect(store.progressFor('scarce').forgetCount, 1);
    expect(store.progressFor('scarce').knowCount, 0);
    expect(store.progressFor('scarce').isLatestError, isTrue);
    expect(find.text('vivid'), findsOneWidget);
    expect(find.text('3 / 5'), findsOneWidget); // scarce was requeued too (4 -> 5)

    expect(tester.takeException(), isNull);
  });

  testWidgets('KaoyanVocabApp renders and Inspector dock toggles without errors',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.binding.setSurfaceSize(const Size(1024, 768));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final store = VocabStore();
    await tester.pumpWidget(KaoyanVocabApp(store: store));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 200));

    if (kUiInspectorEnabled) {
      // Hover & toggle dock position and collapse — must not throw No Overlay / RenderBox errors
      final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await gesture.addPointer(location: const Offset(250, 200));
      addTearDown(gesture.removePointer);
      await tester.pump();

      expect(find.text('置顶'), findsOneWidget);
      await tester.tap(find.text('置顶'));
      await tester.pump();
      expect(find.text('置底'), findsOneWidget);

      await tester.tap(find.text('收起'));
      await tester.pump();
      expect(find.text('展开'), findsOneWidget);

      await tester.tap(find.text('展开'));
      await tester.pump();
      expect(find.text('置底'), findsOneWidget);
    }

    expect(tester.takeException(), isNull);
  });

  test('TtsService.formatMeaningForSpeech strips POS tags and ellipses cleanly', () {
    expect(
      TtsService.formatMeaningForSpeech('n. 野心，抱负，理想'),
      '野心，抱负，理想',
    );
    expect(
      TtsService.formatMeaningForSpeech('vt./vi. 革新，创新，改革'),
      '革新，创新，改革',
    );
    expect(
      TtsService.formatMeaningForSpeech('vt. 实施，执行；传导；引导；n. 行为'),
      '实施，执行；传导；引导；行为',
    );
    expect(
      TtsService.formatMeaningForSpeech('adj. 直接的；v.指导'),
      '直接的；指导',
    );
    expect(
      TtsService.formatMeaningForSpeech('vt. 使… 吓一跳'),
      '使 吓一跳',
    );
  });

  test('AppSettings persists and clamps listenRate (0.5x .. 2.0x)', () {
    const defaults = AppSettings();
    expect(defaults.listenRate, 1.0);

    final parsed = AppSettings.fromJson({'listenRate': 1.6});
    expect(parsed.listenRate, 1.6);
    expect(parsed.toJson()['listenRate'], 1.6);

    final clampedHigh = AppSettings.fromJson({'listenRate': 3.5});
    expect(clampedHigh.listenRate, 2.0);

    final clampedLow = AppSettings.fromJson({'listenRate': 0.1});
    expect(clampedLow.listenRate, 0.5);
  });

  testWidgets(
      'ReviewHub ExpressiveFabMenu houses 听词 & 开刷, plays En+Zh sequentially at configured listenRate, and Sync page exposes 听词速度',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final store = VocabStore();
    await tester.runAsync(() => store.initialize());
    store.updateSettings(store.settings.copyWith(listenRate: 1.5, accent: 'en-GB'));
    store.markForgot('ambition');
    store.markForgot('ambition'); // higher forgetCount -> 1st in errors list
    store.markForgot('action'); // 2nd in errors list

    final fakeTts = _RecordingTtsService();
    await tester.pumpWidget(KaoyanVocabApp(store: store, tts: fakeTts));
    await tester.pump(const Duration(milliseconds: 200));

    // 1. Verify Sync page has 听词速度 control
    await tester.tap(find.text('同步'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('听词速度'), findsOneWidget);
    expect(find.text('1.5×'), findsOneWidget);

    // 2. Navigate to 词本 (ReviewHub)
    await tester.tap(find.text('词本'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    // Rounded-rectangle + FAB menu exists on ReviewHub
    final reviewFabFinder = find.descendant(
      of: find.byType(ExpressiveFabMenu),
      matching: find.byIcon(Icons.add_rounded),
    );
    expect(reviewFabFinder, findsAtLeastNWidgets(1));

    // Open + FAB menu on active ReviewHub tab (pump in steps so staggered spring items animate in)
    await tester.tap(reviewFabFinder.last);
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    expect(find.text('听词 (2)'), findsOneWidget);
    expect(find.text('开刷 (2)'), findsOneWidget);

    // 3. Tap 听词 (2) and let sequential En -> Zh playback finish both words
    await tester.tap(find.text('听词 (2)'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));

    // Mini player bar is visible during playback
    expect(find.text('1/2 · 1.5×'), findsOneWidget);

    // Pump enough virtual time for both words (En + gap + Zh + inter-word gap)
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    expect(fakeTts.calls.length, 4);
    expect(fakeTts.calls[0].text, 'ambition');
    expect(fakeTts.calls[0].accent, 'en-GB');
    expect(fakeTts.calls[0].rate, 1.5);
    expect(fakeTts.calls[1].accent, 'zh-CN');
    expect(fakeTts.calls[1].rate, 1.5);
    expect(fakeTts.calls[1].text.contains('n.'), isFalse);

    expect(fakeTts.calls[2].text, 'action');
    expect(fakeTts.calls[2].accent, 'en-GB');
    expect(fakeTts.calls[2].rate, 1.5);
    expect(fakeTts.calls[3].accent, 'zh-CN');
    expect(fakeTts.calls[3].rate, 1.5);
    expect(fakeTts.calls[3].text.contains('n.'), isFalse);

    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Flashcard back face renders VocabExampleCard with exam year badge and example TTS, and nav capsule expands inside-out',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.binding.setSurfaceSize(const Size(420, 840));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final store = VocabStore();
    await tester.runAsync(() => store.initialize());
    final fakeTts = _RecordingTtsService();

    // 1. Verify VocabEntry example fields & Flashcard back face VocabExampleCard
    final entry = VocabEntry.fromJson(const {
      'id': 'u1_l1_001',
      'wordKey': 'ambition',
      'word': 'ambition',
      'meaning': 'n. 野心，抱负，理想',
      'unit': 1,
      'lesson': 1,
      'order': 1,
      'mnemonic': 'ambi-（周围）+ it（走）+ -ion → 野心、抱负',
      'example': 'Her ambition to reform the system inspired a new generation.',
      'exampleZh': '她改革制度的抱负激励了新一代人。',
      'exampleSource': '2022 英语一 Text 2',
    });
    expect(entry.hasExample, isTrue);
    expect(entry.hasExampleSource, isTrue);
    expect(entry.toJson()['exampleSource'], '2022 英语一 Text 2');

    await tester.pumpWidget(
      MaterialApp(
        home: FlashcardPage(
          store: store,
          tts: fakeTts,
          title: 'Example Test',
          entries: [entry],
          requeueEnabled: false,
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));

    // Flip card to back face
    await tester.tap(find.text('ambition'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.text('真题例句'), findsOneWidget);
    expect(find.text('2022 英语一 Text 2'), findsOneWidget);
    expect(find.text('她改革制度的抱负激励了新一代人。'), findsOneWidget);

    // Tap example TTS button
    final speakBtn = find.byTooltip('朗读例句');
    expect(speakBtn, findsOneWidget);
    await tester.tap(speakBtn);
    await tester.pump();
    expect(
      fakeTts.calls.any((c) => c.text == entry.example),
      isTrue,
    );

    // 2. Verify nav menu capsule expands visibly from inside out when switching tabs
    await tester.pumpWidget(KaoyanVocabApp(store: store, tts: fakeTts));
    await tester.pump(const Duration(milliseconds: 200));

    await tester.tap(find.text('统计'));
    await tester.pump();
    // Mid-animation (~90ms into 540ms): capsule should be clearly expanding between seed and full size
    await tester.pump(const Duration(milliseconds: 90));
    final statsNavColumn = find.ancestor(
      of: find.text('统计'),
      matching: find.byType(Column),
    );
    final midContainers = tester.widgetList<Container>(
      find.descendant(of: statsNavColumn.first, matching: find.byType(Container)),
    );
    final midPill = midContainers.firstWhere(
      (c) => c.constraints != null && c.constraints!.maxWidth < 56,
    );
    expect(midPill.constraints!.maxWidth, greaterThan(10));
    expect(midPill.constraints!.maxWidth, lessThan(50));
    expect(midPill.constraints!.maxHeight, greaterThan(10));
    expect(midPill.constraints!.maxHeight, lessThan(30));

    // Pump past 540ms to resting state: settles to full 56x30 capsule
    await tester.pump(const Duration(milliseconds: 600));
    final endContainers = tester.widgetList<Container>(
      find.descendant(of: statsNavColumn.first, matching: find.byType(Container)),
    );
    final endPill = endContainers.firstWhere(
      (c) =>
          c.constraints != null &&
          (c.constraints!.maxWidth - 56.0).abs() < 0.5 &&
          (c.constraints!.maxHeight - 30.0).abs() < 0.5,
    );
    expect(endPill.constraints!.maxWidth, closeTo(56.0, 0.5));
    expect(endPill.constraints!.maxHeight, closeTo(30.0, 0.5));

    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Flashcard undo cancels mid-animation swipe, works on completion view, and prevents skip on reverse-flick or requeued cursor',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final store = VocabStore();
    await tester.runAsync(() => store.initialize());
    final tts = _RecordingTtsService();

    const entries = [
      VocabEntry(
        id: 'u1_l1_001',
        wordKey: 'ambition',
        word: 'ambition',
        meaning: 'n. 雄心',
        unit: 1,
        lesson: 1,
        order: 1,
      ),
      VocabEntry(
        id: 'u1_l1_002',
        wordKey: 'scarce',
        word: 'scarce',
        meaning: 'adj. 稀缺的',
        unit: 1,
        lesson: 1,
        order: 2,
      ),
    ];

    await tester.pumpWidget(
      MaterialApp(
        home: FlashcardPage(
          store: store,
          tts: tts,
          title: 'Undo & Skip Guard Test',
          entries: entries,
          requeueEnabled: true,
          sequentialScopeKey: 'lesson:test_undo',
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));

    // 1. Tap 认识 on card 1, then immediately tap Undo MID-ANIMATION (at 80ms < 230ms)
    await tester.tap(find.text('认识'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    await tester.tap(find.byIcon(Icons.undo_rounded));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    // Card 1 must still be on screen and NOT counted or skipped!
    expect(find.text('ambition'), findsOneWidget);
    expect(store.progressFor('ambition').knowCount, 0);

    // 2. Complete both cards (card 1 known, card 2 known) -> reach completion screen
    await tester.tap(find.text('认识'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('scarce'), findsOneWidget);

    await tester.tap(find.text('认识'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('本轮抽卡完成！'), findsOneWidget);

    // 3. Undo directly from the completion screen -> returns to card 2 cleanly!
    expect(find.text('撤销最后一张 (Z)'), findsOneWidget);
    await tester.tap(find.text('撤销最后一张 (Z)'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('scarce'), findsOneWidget);
    expect(store.progressFor('scarce').knowCount, 0);

    // 4. Explicit sequential cursor 0 must NOT jump ahead via fallback
    store.saveSequentialCursor('lesson:test_undo', 0);
    expect(store.nextSequentialIndex('lesson:test_undo', entries), 0);

    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Flashcard resumed mid-deck keeps undo enabled and re-entry cursor never skips words even with requeued forgotten cards',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final store = VocabStore();
    await tester.runAsync(() => store.initialize());
    final tts = _RecordingTtsService();

    final entries = [
      for (var i = 0; i < 6; i++)
        VocabEntry(
          id: 'r$i',
          wordKey: 'word$i',
          word: 'word$i',
          meaning: 'n. 词$i',
          unit: 1,
          lesson: 1,
          order: i,
        ),
    ];

    Future<void> openDeck(int startIndex) async {
      await tester.pumpWidget(
        MaterialApp(
          key: UniqueKey(),
          home: FlashcardPage(
            store: store,
            tts: tts,
            title: 'Resume',
            entries: entries,
            initialIndex: startIndex,
            requeueEnabled: true,
            sequentialScopeKey: 'lesson:resume',
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }

    // Resumed at card 3: undo must be enabled and steps back to card 2.
    await openDeck(3);
    expect(find.text('word3'), findsOneWidget);
    final undoButton = find.widgetWithIcon(IconButton, Icons.undo_rounded);
    expect(tester.widget<IconButton>(undoButton).onPressed, isNotNull);
    await tester.tap(undoButton);
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('word2'), findsOneWidget);
    expect(store.nextSequentialIndex('lesson:resume', entries), 2);

    // Forget word2 (requeued 3-5 cards later), then know word3, then exit.
    await tester.tap(find.text('不会'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await tester.tap(find.text('认识'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('word4'), findsOneWidget);

    // Cursor must point at the next unseen original word (word4 -> index 4),
    // not at the requeued duplicate and not at an inflated queue index.
    expect(store.nextSequentialIndex('lesson:resume', entries), 4);

    // Real bundled vocab_compact.json sanity check: 100% examples & U4-U10 mnemonics
    final ds = store.dataset!;
    expect(ds.entries.length, 2933);
    expect(ds.entries.every((e) => e.hasExample && e.exampleZh.isNotEmpty), isTrue);
    expect(ds.entries.where((e) => e.hasExampleSource).length, greaterThan(2400));
    expect(ds.entries.where((e) => e.unit >= 4 && e.hasMnemonic).length, greaterThan(1900));

    expect(tester.takeException(), isNull);
  });
}

class _RecordedTtsCall {
  const _RecordedTtsCall(this.text, this.accent, this.rate);
  final String text;
  final String accent;
  final double rate;
}

class _RecordingTtsService extends TtsService {
  final List<_RecordedTtsCall> calls = [];

  @override
  Future<void> speak(
    String text, {
    String accent = 'en-US',
    double rate = 1.0,
  }) async {
    calls.add(_RecordedTtsCall(text, accent, rate));
  }

  @override
  Future<bool> speakAndWait(
    String text, {
    String accent = 'en-US',
    double rate = 1.0,
  }) async {
    calls.add(_RecordedTtsCall(text, accent, rate));
    await Future<void>.delayed(const Duration(milliseconds: 50));
    return true;
  }

  @override
  Future<void> stop() async {}
}
