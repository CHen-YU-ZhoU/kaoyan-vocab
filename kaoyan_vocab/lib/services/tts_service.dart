import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_tts/flutter_tts.dart';

/// Reliable cross-platform TTS wrapper (Android, Web, Desktop).
/// On Android:
/// 1) Initializes system TTS with Android 11+ TTS_SERVICE query & English voice probing.
/// 2) Automatically falls back to cached online studio pronunciation via native MediaPlayer
///    when local Android TTS lacks an English voice pack or fails silently (common on Chinese ROMs).
class TtsService {
  TtsService();

  static const MethodChannel _androidAudioChannel = MethodChannel(
    'com.cyz.kaoyanvocab/audio',
  );

  FlutterTts? _tts;
  String? _lastAccent;
  double? _lastRate;
  bool _androidProbed = false;
  bool _androidLocalTtsAvailable = false;
  int _speakGeneration = 0;

  bool get _isAndroidNative =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  FlutterTts? _ensureEngine() {
    if (_tts != null) return _tts;
    try {
      _tts = FlutterTts();
    } catch (_) {
      _tts = null;
    }
    return _tts;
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

  Future<void> _ensureAndroidTtsReady(
    FlutterTts engine,
    String preferredAccent,
  ) async {
    if (_androidProbed) return;
    _androidProbed = true;

    try {
      await engine.awaitSpeakCompletion(false);
      await engine.setQueueMode(0);
    } catch (_) {
      // Optional engine settings.
    }

    final candidates = <String>[
      preferredAccent,
      preferredAccent == 'en-GB' ? 'en-US' : 'en-GB',
      'en',
    ];

    // Check current default TTS engine first.
    for (final lang in candidates) {
      if (await _isLanguageSupported(engine, lang)) {
        _androidLocalTtsAvailable = true;
        return;
      }
    }

    // Try switching to Google TTS or another installed engine that supports English.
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
                _androidLocalTtsAvailable = true;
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

    _androidLocalTtsAvailable = false;
  }

  Future<bool> _playAndroidOnlinePronunciation(
    String text, {
    required String accent,
    required double rate,
  }) async {
    try {
      final ok = await _androidAudioChannel.invokeMethod<bool>(
        'playPronunciation',
        <String, dynamic>{'word': text, 'accent': accent, 'rate': rate},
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
    // User-facing speed multiplier (1.0 == normal speed, 0.5 .. 1.5).
    final userSpeed = rate.clamp(0.5, 1.5);

    if (_isAndroidNative) {
      await _stopAndroidOnlineAudio();
      final playedOnline = await _playAndroidOnlinePronunciation(
        cleaned,
        accent: accent,
        rate: userSpeed,
      );
      if (playedOnline || gen != _speakGeneration) {
        return;
      }

      // Offline or online audio failed: use local Android TTS engine (0.5 == normal).
      final androidTtsRate = (userSpeed * 0.5).clamp(0.25, 0.85);
      final engine = _ensureEngine();
      if (engine == null) return;
      try {
        await _ensureAndroidTtsReady(engine, accent);
        if (gen != _speakGeneration) return;
        await engine.stop();
        if (_lastAccent != accent) {
          final chosen = await _isLanguageSupported(engine, accent)
              ? accent
              : (await _isLanguageSupported(engine, 'en-US')
                    ? 'en-US'
                    : 'en');
          await engine.setLanguage(chosen);
          _lastAccent = accent;
        }
        if (_lastRate != androidTtsRate) {
          await engine.setSpeechRate(androidTtsRate);
          _lastRate = androidTtsRate;
        }
        await engine.setVolume(1.0);
        await engine.setPitch(1.0);
        if (_androidLocalTtsAvailable) {
          await engine.speak(cleaned);
        }
      } catch (_) {
        // Ignore gracefully.
      }
      return;
    }

    // Web Speech API uses 1.0 as normal speed; non-Web desktop engines use 0.5 as normal.
    final platformRate = kIsWeb ? userSpeed : (userSpeed * 0.5).clamp(0.25, 0.85);
    final engine = _ensureEngine();
    if (engine == null) return;

    try {
      await engine.stop();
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
      await engine.speak(cleaned);
    } catch (_) {
      // Ignore TTS failures gracefully on unsupported browsers or headless OS.
    }
  }

  Future<void> stop() async {
    _speakGeneration++;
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
