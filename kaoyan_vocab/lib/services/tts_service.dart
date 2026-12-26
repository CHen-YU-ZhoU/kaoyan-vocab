import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_tts/flutter_tts.dart';

/// Reliable cross-platform TTS wrapper (Android, Web, Desktop).
/// On Android:
/// 1) Initializes system TTS with Android 11+ TTS_SERVICE query & voice probing.
/// 2) Uses cached online studio pronunciation via native MediaPlayer for English
///    (falling back to local Android TTS offline), and local Android TTS for Chinese
///    (falling back to cached online pronunciation when no Chinese voice is installed).
class TtsService {
  TtsService();

  static const MethodChannel _androidAudioChannel = MethodChannel(
    'com.cyz.kaoyanvocab/audio',
  );

  static final RegExp _posAbbrevPattern = RegExp(
    r'(?:^|(?<=[\s；;，,]))(?:(?:vi\.|vt\.|v\.t\.|v\.i\.|v\.|n\.|adj\.|adv\.|prep\.|conj\.|pron\.|int\.|num\.|art\.|aux\.|abbr\.|pl\.|a\.|ad\.)(?:\s*\/\s*(?:vi\.|vt\.|v\.t\.|v\.i\.|v\.|n\.|adj\.|adv\.|prep\.|conj\.|pron\.|int\.|num\.|art\.|aux\.|abbr\.|pl\.|a\.|ad\.))*)\s*',
    caseSensitive: false,
  );

  /// Strips POS abbreviations (e.g. "n.", "vt./vi.", "adj.") and cleans punctuation
  /// so Chinese TTS reads definitions naturally without spelling out English POS tags.
  static String formatMeaningForSpeech(String rawMeaning) {
    final trimmed = rawMeaning.trim();
    if (trimmed.isEmpty) return '';
    var cleaned = trimmed.replaceAll(_posAbbrevPattern, '');
    cleaned = cleaned.replaceAll(RegExp(r'[…]+|\.{3,}'), '');
    cleaned = cleaned.replaceAll(RegExp(r'\s+'), ' ');
    cleaned = cleaned.replaceAll(RegExp(r'[；;]{2,}'), '；');
    cleaned = cleaned.replaceAll(RegExp(r'[，,]{2,}'), '，');
    cleaned = cleaned.replaceFirst(RegExp(r'^[；;，,\s]+'), '');
    cleaned = cleaned.replaceFirst(RegExp(r'[；;，,\s]+$'), '');
    return cleaned.isEmpty ? trimmed : cleaned;
  }

  FlutterTts? _tts;
  String? _lastAccent;
  double? _lastRate;
  bool _androidBaseConfigured = false;
  bool _androidEnglishProbed = false;
  bool _androidEnglishAvailable = false;
  bool _androidChineseProbed = false;
  String? _androidChineseLocale;
  int _speakGeneration = 0;
  bool _flutterTtsSpeaking = false;
  Completer<bool>? _activeSpeechCompleter;

  bool get _isAndroidNative =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  FlutterTts? _ensureEngine() {
    if (_tts != null) return _tts;
    try {
      final engine = FlutterTts();
      engine.setCompletionHandler(() {
        _flutterTtsSpeaking = false;
        final c = _activeSpeechCompleter;
        _activeSpeechCompleter = null;
        if (c != null && !c.isCompleted) {
          c.complete(true);
        }
      });
      engine.setCancelHandler(() {
        _flutterTtsSpeaking = false;
        final c = _activeSpeechCompleter;
        _activeSpeechCompleter = null;
        if (c != null && !c.isCompleted) {
          c.complete(false);
        }
      });
      engine.setErrorHandler((_) {
        _flutterTtsSpeaking = false;
        final c = _activeSpeechCompleter;
        _activeSpeechCompleter = null;
        if (c != null && !c.isCompleted) {
          c.complete(false);
        }
      });
      _tts = engine;
    } catch (_) {
      _tts = null;
    }
    return _tts;
  }

  void _cancelActiveCompleter() {
    final c = _activeSpeechCompleter;
    _activeSpeechCompleter = null;
    if (c != null && !c.isCompleted) {
      c.complete(false);
    }
  }

  Future<bool> _isLanguageSupported(FlutterTts engine, String locale) async {
    try {
      final res = await engine.isLanguageAvailable(locale);
      if (res is bool) return res;
      if (res is num) return res > 0;
      if (res is String) {
        final lower = res.toLowerCase();
        return lower == 'true' || lower == '1';
      }
    } catch (_) {
      // Ignore probe failure.
    }
    return false;
  }

  Future<void> _ensureAndroidBaseConfig(FlutterTts engine) async {
    if (_androidBaseConfigured) return;
    _androidBaseConfigured = true;
    try {
      await engine.awaitSpeakCompletion(false);
      await engine.setQueueMode(0);
    } catch (_) {
      // Optional engine settings.
    }
  }

  Future<void> _ensureAndroidEnglishReady(
    FlutterTts engine,
    String preferredAccent,
  ) async {
    await _ensureAndroidBaseConfig(engine);
    if (_androidEnglishProbed) return;
    _androidEnglishProbed = true;

    final candidates = <String>[
      preferredAccent,
      preferredAccent == 'en-GB' ? 'en-US' : 'en-GB',
      'en',
    ];

    for (final lang in candidates) {
      if (await _isLanguageSupported(engine, lang)) {
        _androidEnglishAvailable = true;
        return;
      }
    }

    try {
      final rawEngines = await engine.getEngines;
      if (rawEngines is List) {
        final engines = rawEngines
            .map((e) => e.toString())
            .where((e) => e.isNotEmpty)
            .toList();
        engines.sort((a, b) {
          final ag = a.contains('google') ? 0 : 1;
          final bg = b.contains('google') ? 0 : 1;
          return ag.compareTo(bg);
        });
        for (final engName in engines) {
          try {
            await engine.setEngine(engName);
            await Future<void>.delayed(const Duration(milliseconds: 120));
            for (final lang in candidates) {
              if (await _isLanguageSupported(engine, lang)) {
                _androidEnglishAvailable = true;
                _androidChineseProbed = false;
                _lastAccent = null;
                return;
              }
            }
          } catch (_) {
            // Try next engine.
          }
        }
      }
    } catch (_) {
      // Engine enumeration failed; will use MediaPlayer pronunciation fallback.
    }

    _androidEnglishAvailable = false;
  }

  Future<String?> _ensureAndroidChineseLocale(FlutterTts engine) async {
    await _ensureAndroidBaseConfig(engine);
    if (_androidChineseProbed) return _androidChineseLocale;
    _androidChineseProbed = true;

    const candidates = ['zh-CN', 'zh-Hans', 'zh-TW', 'zh'];
    for (final lang in candidates) {
      if (await _isLanguageSupported(engine, lang)) {
        _androidChineseLocale = lang;
        return lang;
      }
    }
    _androidChineseLocale = null;
    return null;
  }

  Future<bool> _playAndroidOnlinePronunciation(
    String text, {
    required String accent,
    required double rate,
    bool waitForCompletion = false,
  }) async {
    try {
      final ok = await _androidAudioChannel.invokeMethod<bool>(
        'playPronunciation',
        <String, dynamic>{
          'word': text,
          'accent': accent,
          'rate': rate,
          'waitForCompletion': waitForCompletion,
        },
      );
      return ok == true;
    } catch (_) {
      return false;
    }
  }

  Future<void> _stopAndroidOnlineAudio() async {
    if (!_isAndroidNative) return;
    try {
      await _androidAudioChannel.invokeMethod<bool>('stop');
    } catch (_) {
      // Safe no-op.
    }
  }

  Future<void> speak(
    String text, {
    String accent = 'en-US',
    double rate = 1.0,
  }) async {
    final cleaned = text.trim();
    if (cleaned.isEmpty) return;

    final gen = ++_speakGeneration;
    _cancelActiveCompleter();
    final userSpeed = rate.clamp(0.5, 2.0);
    final isChinese = accent.toLowerCase().startsWith('zh');

    if (_isAndroidNative) {
      await _stopAndroidOnlineAudio();
      if (!isChinese) {
        final playedOnline = await _playAndroidOnlinePronunciation(
          cleaned,
          accent: accent,
          rate: userSpeed,
        );
        if (playedOnline || gen != _speakGeneration) {
          return;
        }
      }

      final androidTtsRate = (userSpeed * 0.5).clamp(0.25, 1.0);
      final engine = _ensureEngine();
      if (engine == null) return;
      try {
        String? chosenLocale;
        if (isChinese) {
          chosenLocale = await _ensureAndroidChineseLocale(engine);
        } else {
          await _ensureAndroidEnglishReady(engine, accent);
          if (_androidEnglishAvailable) {
            chosenLocale = await _isLanguageSupported(engine, accent)
                ? accent
                : (await _isLanguageSupported(engine, 'en-US')
                      ? 'en-US'
                      : 'en');
          }
        }
        if (gen != _speakGeneration) return;
        if (chosenLocale == null) {
          if (isChinese) {
            await _playAndroidOnlinePronunciation(
              cleaned,
              accent: 'zh-CN',
              rate: userSpeed,
            );
          }
          return;
        }
        await engine.stop();
        if (_lastAccent != chosenLocale) {
          await engine.setLanguage(chosenLocale);
          _lastAccent = chosenLocale;
        }
        if (_lastRate != androidTtsRate) {
          await engine.setSpeechRate(androidTtsRate);
          _lastRate = androidTtsRate;
        }
        await engine.setVolume(1.0);
        await engine.setPitch(1.0);
        _flutterTtsSpeaking = true;
        await engine.speak(cleaned);
      } catch (_) {
        _flutterTtsSpeaking = false;
      }
      return;
    }

    final platformRate = kIsWeb ? userSpeed : (userSpeed * 0.5).clamp(0.25, 1.0);
    final engine = _ensureEngine();
    if (engine == null) return;

    try {
      final wasSpeaking = _flutterTtsSpeaking;
      await engine.stop();
      _flutterTtsSpeaking = false;
      if (kIsWeb && wasSpeaking) {
        await Future<void>.delayed(const Duration(milliseconds: 40));
        if (gen != _speakGeneration) return;
      }
      if (_lastAccent != accent) {
        await engine.setLanguage(accent);
        _lastAccent = accent;
      }
      if (_lastRate != platformRate) {
        await engine.setSpeechRate(platformRate);
        _lastRate = platformRate;
      }
      await engine.setVolume(1.0);
      await engine.setPitch(1.0);
      _flutterTtsSpeaking = true;
      await engine.speak(cleaned);
    } catch (_) {
      _flutterTtsSpeaking = false;
    }
  }

  /// Speaks [text] and waits until playback completes (or is cancelled/timed out).
  /// Returns true if speech completed naturally without interruption.
  Future<bool> speakAndWait(
    String text, {
    String accent = 'en-US',
    double rate = 1.0,
  }) async {
    final cleaned = text.trim();
    if (cleaned.isEmpty) return false;

    final gen = ++_speakGeneration;
    _cancelActiveCompleter();
    final userSpeed = rate.clamp(0.5, 2.0);
    final isChinese = accent.toLowerCase().startsWith('zh');

    if (_isAndroidNative) {
      await _stopAndroidOnlineAudio();
      if (gen != _speakGeneration) return false;

      if (!isChinese) {
        final playedOnline = await _playAndroidOnlinePronunciation(
          cleaned,
          accent: accent,
          rate: userSpeed,
          waitForCompletion: true,
        );
        if (gen != _speakGeneration) return false;
        if (playedOnline) return true;
      }

      final engine = _ensureEngine();
      if (engine != null) {
        String? chosenLocale;
        if (isChinese) {
          chosenLocale = await _ensureAndroidChineseLocale(engine);
        } else {
          await _ensureAndroidEnglishReady(engine, accent);
          if (_androidEnglishAvailable) {
            chosenLocale = await _isLanguageSupported(engine, accent)
                ? accent
                : (await _isLanguageSupported(engine, 'en-US')
                      ? 'en-US'
                      : 'en');
          }
        }
        if (gen != _speakGeneration) return false;
        if (chosenLocale != null) {
          final androidTtsRate = (userSpeed * 0.5).clamp(0.25, 1.0);
          return _speakViaFlutterTtsAndWait(
            engine,
            cleaned,
            locale: chosenLocale,
            platformRate: androidTtsRate,
            userSpeed: userSpeed,
            gen: gen,
          );
        }
      }

      if (isChinese && gen == _speakGeneration) {
        final playedOnline = await _playAndroidOnlinePronunciation(
          cleaned,
          accent: 'zh-CN',
          rate: userSpeed,
          waitForCompletion: true,
        );
        return playedOnline && gen == _speakGeneration;
      }
      return false;
    }

    final engine = _ensureEngine();
    if (engine == null) return false;
    final platformRate = kIsWeb ? userSpeed : (userSpeed * 0.5).clamp(0.25, 1.0);

    var resolvedLocale = accent;
    if (isChinese) {
      if (!await _isLanguageSupported(engine, resolvedLocale)) {
        if (await _isLanguageSupported(engine, 'zh')) {
          resolvedLocale = 'zh';
        }
      }
    }
    if (gen != _speakGeneration) return false;

    return _speakViaFlutterTtsAndWait(
      engine,
      cleaned,
      locale: resolvedLocale,
      platformRate: platformRate,
      userSpeed: userSpeed,
      gen: gen,
    );
  }

  Future<bool> _speakViaFlutterTtsAndWait(
    FlutterTts engine,
    String cleaned, {
    required String locale,
    required double platformRate,
    required double userSpeed,
    required int gen,
  }) async {
    try {
      final wasSpeaking = _flutterTtsSpeaking;
      if (wasSpeaking || !kIsWeb) {
        await engine.stop();
        _flutterTtsSpeaking = false;
        if (kIsWeb && wasSpeaking) {
          await Future<void>.delayed(const Duration(milliseconds: 45));
          if (gen != _speakGeneration) return false;
        }
      }
      if (_lastAccent != locale) {
        await engine.setLanguage(locale);
        _lastAccent = locale;
      }
      if (_lastRate != platformRate) {
        await engine.setSpeechRate(platformRate);
        _lastRate = platformRate;
      }
      await engine.setVolume(1.0);
      await engine.setPitch(1.0);
      if (gen != _speakGeneration) return false;

      final completer = Completer<bool>();
      _activeSpeechCompleter = completer;
      _flutterTtsSpeaking = true;

      final res = await engine.speak(cleaned);
      if (gen != _speakGeneration) {
        _cancelActiveCompleter();
        return false;
      }
      if (res is num && res == 0) {
        _flutterTtsSpeaking = false;
        _cancelActiveCompleter();
        return false;
      }

      final timeoutMs = math.min(
        25000,
        math.max(4000, ((cleaned.length * 420) / userSpeed).round() + 3000),
      );
      final completed = await completer.future.timeout(
        Duration(milliseconds: timeoutMs),
        onTimeout: () {
          if (identical(_activeSpeechCompleter, completer)) {
            _activeSpeechCompleter = null;
          }
          _flutterTtsSpeaking = false;
          return gen == _speakGeneration;
        },
      );
      return completed && gen == _speakGeneration;
    } catch (_) {
      _flutterTtsSpeaking = false;
      _cancelActiveCompleter();
      return false;
    }
  }

  /// Speaks an English word followed by its Chinese meaning at [rate].
  Future<bool> speakWordAndMeaning(
    String word,
    String meaning, {
    String accent = 'en-US',
    double rate = 1.0,
  }) async {
    final userSpeed = rate.clamp(0.5, 2.0);
    final okEn = await speakAndWait(word, accent: accent, rate: userSpeed);
    if (!okEn) return false;
    final genAfterEn = _speakGeneration;

    final zhText = formatMeaningForSpeech(meaning);
    if (zhText.isEmpty) return true;

    final gapMs = (260 / userSpeed).round().clamp(140, 460);
    await Future<void>.delayed(Duration(milliseconds: gapMs));
    if (genAfterEn != _speakGeneration) return false;

    return speakAndWait(zhText, accent: 'zh-CN', rate: userSpeed);
  }

  Future<void> stop() async {
    _speakGeneration++;
    _flutterTtsSpeaking = false;
    _cancelActiveCompleter();
    await _stopAndroidOnlineAudio();
    final engine = _tts;
    if (engine == null) return;
    try {
      await engine.stop();
    } catch (_) {
      // Safe no-op.
    }
  }

  Future<void> dispose() async {
    await stop();
  }
}
