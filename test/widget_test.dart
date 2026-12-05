// Unit tests for the shaker synthesis and bar timing.
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:shaker_metronome/settings.dart';
import 'package:shaker_metronome/shaker_synth.dart';

void main() {
  test('bar length matches tempo and beats', () {
    const s = MetronomeSettings(bpm: 120, beats: 4);
    final bar = renderBar(s);
    expect(bar.seconds, closeTo(2.0, 1e-9));
    expect(bar.samples.length, 88200);
    expect(bar.events.length, 4);
  });

  test('subdivisions add off-beat shakes', () {
    const s = MetronomeSettings(bpm: 100, beats: 3, perBeat: 4);
    final bar = renderBar(s);
    expect(bar.events.length, 12);
    expect(bar.events.where((e) => e.onBeat).length, 3);
    expect(bar.seconds, closeTo(1.8, 1e-9));
  });

  test('swing shifts off-beats but keeps the bar length', () {
    const s = MetronomeSettings(bpm: 120, beats: 4, perBeat: 2, swing: 50);
    final t = stepTimes(s);
    expect(t.barSeconds, closeTo(2.0, 1e-9));
    expect(t.times[1], greaterThan(0.25)); // late off-beat
    expect(t.times[2], closeTo(0.5, 1e-9)); // beat 2 stays on the grid
  });

  test('accent lands on the chosen beat, or nowhere', () {
    final on = renderBar(const MetronomeSettings(beats: 4));
    expect(on.events.where((e) => e.accent).single.beat, 0);
    for (var b = 1; b <= 4; b++) {
      final bar = renderBar(MetronomeSettings(beats: 4, perBeat: 2, accentBeat: b));
      final acc = bar.events.where((e) => e.accent).toList();
      expect(acc.length, 1);
      expect(acc.single.beat, b - 1);
      expect(acc.single.onBeat, isTrue);
    }
    final off = renderBar(const MetronomeSettings(beats: 4, accentBeat: 0));
    expect(off.events.where((e) => e.accent), isEmpty);
    final outside = renderBar(const MetronomeSettings(beats: 3, accentBeat: 4));
    expect(outside.events.where((e) => e.accent), isEmpty);
  });

  test('accented beat one is clearly louder than other beats', () {
    double peakIn(RenderedBar bar, double from, double to) {
      var p = 0.0;
      final a = (from * bar.sampleRate).round(), b = (to * bar.sampleRate).round();
      for (var i = a; i < b; i++) {
        if (bar.samples[i].abs() > p) p = bar.samples[i].abs();
      }
      return p;
    }

    final on = renderBar(const MetronomeSettings(bpm: 60, beats: 4));
    expect(peakIn(on, 0, 0.15), greaterThan(peakIn(on, 1.0, 1.15) * 1.4));

    final off =
        renderBar(const MetronomeSettings(bpm: 60, beats: 4, accentBeat: 0));
    final ratio = peakIn(off, 0, 0.15) / peakIn(off, 1.0, 1.15);
    expect(ratio, inInclusiveRange(0.8, 1.25));
  });

  test('cowbell sounds on beat 1 only when enabled', () {
    double energy(RenderedBar b, double from, double to) {
      var e = 0.0;
      for (var i = (from * b.sampleRate).round(); i < (to * b.sampleRate).round(); i++) {
        e += b.samples[i] * b.samples[i];
      }
      return e;
    }

    const base = MetronomeSettings(bpm: 60, beats: 4, accentBeat: 0);
    final bell = decodeWav16(File('assets/sounds/cowbell.wav').readAsBytesSync());
    expect(bell.length, greaterThan(15000)); // ~0.45 s at 44.1 kHz
    final off = renderBar(base, cowbell: bell);
    final on = renderBar(base.copyWith(cowbell: true), cowbell: bell);
    expect(on.samples.length, off.samples.length);
    // beat 1 gets much louder with the cowbell...
    expect(energy(on, 0, 0.3), greaterThan(energy(off, 0, 0.3) * 2));
    // ...while beat 2 (1 s later, after the bell has died away) is unchanged
    expect(energy(on, 1.0, 1.3), closeTo(energy(off, 1.0, 1.3), energy(off, 1.0, 1.3) * 0.01));
  });

  test('samples stay in range and are not silent', () {
    final bar = renderBar(const MetronomeSettings(bpm: 240, perBeat: 4));
    var peak = 0.0;
    for (final v in bar.samples) {
      expect(v.abs(), lessThanOrEqualTo(1.0));
      if (v.abs() > peak) peak = v.abs();
    }
    expect(peak, greaterThan(0.3));
  });

  test('WAV header is valid', () {
    final wav = encodeWav(Float64List(100), 44100);
    expect(wav.length, 44 + 200);
    expect(String.fromCharCodes(wav.sublist(0, 4)), 'RIFF');
    expect(String.fromCharCodes(wav.sublist(8, 12)), 'WAVE');
  });

  test('old saved accent setting still loads', () {
    expect(MetronomeSettings.fromJson({'accent': true}).accentBeat, 1);
    expect(MetronomeSettings.fromJson({'accent': false}).accentBeat, 0);
    expect(MetronomeSettings.fromJson({'accentBeat': 3}).accentBeat, 3);
  });

  test('settings clamp and round-trip', () {
    final s = const MetronomeSettings().copyWith(bpm: 999, beats: 0);
    expect(s.bpm, maxBpm);
    expect(s.beats, 1);
    final back = MetronomeSettings.fromJson(s.toJson());
    expect(back.bpm, s.bpm);
    expect(back.soundDiffers(s), isFalse);
  });
}
