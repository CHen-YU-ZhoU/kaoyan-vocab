import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:kaoyan_vocab/main.dart';
import 'package:kaoyan_vocab/models/vocab_models.dart';
import 'package:kaoyan_vocab/services/sync_service.dart';
import 'package:kaoyan_vocab/services/vocab_store.dart';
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

  test('Dual error logic: overwrite for Courses vs cumulative for ReviewHub', () {
    // 1. Forgotten once -> both latest (Courses) and cumulative (ReviewHub) are error
    final p1 = WordProgress(
      wordKey: 'ambition',
      forgetByDevice: const {'devA': 1},
      lastForgotAt: 1000,
      lastKnownAt: 0,
    );
    expect(p1.isLatestError, isTrue);
    expect(p1.isActiveError, isTrue);

    // 2. Later marked known -> Courses overwrite clears error, ReviewHub cumulative keeps it
    final p2 = p1.copyWith(
      knowByDevice: const {'devA': 1},
      lastKnownAt: 2000,
    );
    expect(p2.isLatestError, isFalse);
    expect(p2.isActiveError, isTrue);
    expect(p2.forgetCount, 1);

    // 3. Forgotten again later -> Courses overwrite sets back to error, cumulative increments
    final p3 = p2.copyWith(
      forgetByDevice: const {'devA': 2},
      lastForgotAt: 3000,
    );
    expect(p3.isLatestError, isTrue);
    expect(p3.isActiveError, isTrue);
    expect(p3.forgetCount, 2);

    // 4. Multi-device merge preserves latest lastKnownAt / lastForgotAt
    final merged = WordProgress.merge(p2, p3);
    expect(merged.lastForgotAt, 3000);
    expect(merged.lastKnownAt, 2000);
    expect(merged.isLatestError, isTrue);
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
}
