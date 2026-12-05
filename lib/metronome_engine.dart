import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:audio_session/audio_session.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_soloud/flutter_soloud.dart';

import 'settings.dart';
import 'shaker_synth.dart';

/// Plays a rendered bar as a seamless loop through SoLoud.
///
/// Because every shake sits at an exact sample position inside the loop,
/// tempo is sample-accurate and never drifts, unlike timer-based
/// metronomes.
class MetronomeEngine {
  final _soloud = SoLoud.instance;
  AudioSession? _session;
  AudioSource? _source;
  SoundHandle? _handle;
  RenderedBar? _bar;
  Float64List? _cowbell;
  final _clock = Stopwatch();
  int _loadCount = 0;
  Future<void> _queue = Future.value();

  /// Output latency compensation for the visuals, in seconds.
  static const visualDelay = 0.04;

  bool get isPlaying => _handle != null;
  RenderedBar? get bar => _bar;

  /// Runs audio operations one at a time so fast taps can't overlap them.
  Future<void> _serial(Future<void> Function() op) {
    final next = _queue.then((_) => op()).catchError((_) {});
    _queue = next;
    return next;
  }

  Future<void> _ensureReady() async {
    if (_session == null) {
      final session = await AudioSession.instance;
      // "music" = AVAudioSessionCategoryPlayback on iOS: plays with the
      // silent switch on, like any music app.
      await session.configure(const AudioSessionConfiguration.music());
      _session = session;
    }
    if (_cowbell == null) {
      try {
        final data = await rootBundle.load('assets/sounds/cowbell.wav');
        _cowbell = decodeWav16(data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes));
      } catch (_) {
        // without the asset the metronome still plays, just with no cowbell
      }
    }
    if (!_soloud.isInitialized) {
      await _soloud.init();
    }
  }

  Future<void> start(MetronomeSettings s) => _serial(() async {
        await _ensureReady();
        await _stopInternal();
        await _session?.setActive(true);
        final bar = renderBar(s, cowbell: _cowbell);
        final src = await _soloud.loadMem('bar_${_loadCount++}.wav', bar.toWav());
        final h = await _soloud.play(src, volume: s.volume, looping: true);
        _clock
          ..reset()
          ..start();
        _bar = bar;
        _source = src;
        _handle = h;
      });

  Future<void> stop() => _serial(_stopInternal);

  Future<void> _stopInternal() async {
    final h = _handle, src = _source;
    _handle = null;
    _source = null;
    _clock.stop();
    if (h != null) await _soloud.stop(h);
    if (src != null) await _soloud.disposeSource(src);
  }

  void setVolume(double v) {
    final h = _handle;
    if (h != null) _soloud.setVolume(h, v);
  }

  /// A single shake, for tap tempo and tone previews.
  Future<void> preview(MetronomeSettings s) => _serial(() async {
        await _ensureReady();
        await _session?.setActive(true);
        final hit = renderHit(
            shakerTones[s.tone], 0.9, true, 44100, math.Random());
        final src = await _soloud.loadMem(
            'hit_${_loadCount++}.wav', encodeWav(hit, 44100));
        await _soloud.play(src, volume: s.volume);
        // Free it once it has finished sounding.
        Timer(const Duration(milliseconds: 600), () {
          _soloud.disposeSource(src).catchError((_) {});
        });
      });

  /// The shake currently sounding, for the beat lights and egg animation.
  ShakeEvent? currentEvent() {
    final bar = _bar;
    if (bar == null || _handle == null) return null;
    final t = _clock.elapsedMicroseconds / 1e6 - visualDelay;
    if (t < 0) return null;
    return bar.eventAt(t % bar.seconds);
  }

  Future<void> dispose() async {
    await stop();
  }
}
