import 'dart:math' as math;
import 'dart:typed_data';

import 'settings.dart';

/// One shake inside a rendered bar, used to drive the visuals.
class ShakeEvent {
  final double time; // seconds from bar start
  final int beat; // 0-based beat in the bar
  final bool onBeat;
  final bool accent;
  final bool forward; // alternating stroke direction
  const ShakeEvent(this.time, this.beat, this.onBeat, this.accent, this.forward);
}

class RenderedBar {
  final Float64List samples;
  final int sampleRate;
  final double seconds;
  final List<ShakeEvent> events;
  const RenderedBar(this.samples, this.sampleRate, this.seconds, this.events);

  Uint8List toWav() => encodeWav(samples, sampleRate);

  /// The latest event at or before [t] seconds into the bar.
  ShakeEvent? eventAt(double t) {
    ShakeEvent? last;
    for (final e in events) {
      if (e.time <= t) {
        last = e;
      } else {
        break;
      }
    }
    return last ?? (events.isEmpty ? null : events.last);
  }
}

/// Step start times (seconds) for one bar, plus the bar length.
({List<double> times, double barSeconds}) stepTimes(MetronomeSettings s) {
  final steps = s.beats * s.perBeat;
  final base = 60.0 / s.bpm / s.perBeat;
  final sw = s.swingAllowed ? s.swing / 100 * base * 0.66 : 0.0;
  final times = <double>[];
  var t = 0.0;
  for (var i = 0; i < steps; i++) {
    times.add(t);
    t += sw == 0 ? base : (i.isEven ? base + sw : base - sw);
  }
  return (times: times, barSeconds: t);
}

const _preSwell = 0.012; // seconds of bead movement before the hit

/// Renders one bar as a seamless loop. Hits that start before 0 wrap
/// around to the end, so looping the buffer is sample-accurate.
RenderedBar renderBar(MetronomeSettings s,
    {int sampleRate = 44100, int seed = 7}) {
  final rnd = math.Random(seed);
  final st = stepTimes(s);
  final total = (st.barSeconds * sampleRate).round();
  final buf = Float64List(total);
  final events = <ShakeEvent>[];
  final tone = shakerTones[s.tone];

  for (var i = 0; i < st.times.length; i++) {
    final beat = i ~/ s.perBeat;
    final onBeat = i % s.perBeat == 0;
    final accent = onBeat && beat == s.accentIndex;
    final forward = i.isEven;
    var level = onBeat ? 0.55 : s.ghost * 0.55;
    if (accent) level = 1.0;

    final hit =
        renderHit(tone, level, forward, sampleRate, rnd, accent: accent);
    final start =
        (st.times[i] * sampleRate).round() - (_preSwell * sampleRate).round();
    for (var k = 0; k < hit.length; k++) {
      final idx = (start + k) % total;
      buf[idx < 0 ? idx + total : idx] += hit[k];
    }
    events.add(ShakeEvent(st.times[i], beat, onBeat, accent, forward));
  }

  if (s.cowbell) {
    // Cowbell on beat 1; its tail wraps around the loop like the shakes.
    final bell = renderCowbell(sampleRate, rnd);
    for (var k = 0; k < bell.length; k++) {
      buf[k % total] += bell[k] * 0.75;
    }
  }

  // Gentle soft-clip so stacked hits at fast tempos never crackle.
  for (var i = 0; i < total; i++) {
    buf[i] = _tanh(buf[i] * 0.8);
  }
  return RenderedBar(buf, sampleRate, st.barSeconds, events);
}

/// A single shaker stroke: grainy noise through a band-pass and a
/// high-pass filter, with a short swell before the hit and a fast decay.
/// An [accent] stroke is a harder shake: lower, longer, and with the
/// "thump" of the beads hitting the shell wall layered underneath.
Float64List renderHit(ShakerTone tone, double level, bool forward,
    int sampleRate, math.Random rnd,
    {bool accent = false}) {
  final len = tone.length *
      (forward ? 1.15 : 1.0) *
      (accent ? 1.6 : 1.0) *
      (1 + (rnd.nextDouble() - 0.5) * 0.15);
  final n = ((len + _preSwell + 0.01) * sampleRate).round();
  final out = Float64List(n);

  final freq = tone.freq *
      (forward ? 1.0 : 0.88) *
      (accent ? 0.72 : 1.0) *
      (1 + (rnd.nextDouble() - 0.5) * 0.08);
  final bp = _Biquad.bandPass(freq, tone.q, sampleRate);
  final hp = _Biquad.highPass(accent ? 1600 : 2200, 0.707, sampleRate);

  var peak = 1e-9;
  for (var i = 0; i < n; i++) {
    // "Bead" texture: most samples are quiet, some are loud grains.
    final w =
        (rnd.nextDouble() * 2 - 1) * (rnd.nextDouble() < 0.35 ? 1.0 : 0.35);
    final v = hp.process(bp.process(w));
    out[i] = v;
    if (v.abs() > peak) peak = v.abs();
  }

  final decayTau = len / 6.9; // reaches about -60 dB at `len`
  for (var i = 0; i < n; i++) {
    final t = i / sampleRate - _preSwell; // 0 = the hit
    double env;
    if (t < -0.004) {
      env = 0.25 * ((t + _preSwell) / 0.008).clamp(0.0, 1.0);
    } else if (t < 0.004) {
      env = 0.25 + 0.75 * ((t + 0.004) / 0.008);
    } else {
      env = math.exp(-(t - 0.004) / decayTau);
    }
    out[i] = out[i] / peak * env * level;
  }

  if (accent) {
    final body = _Biquad.bandPass(1100, 1.3, sampleRate);
    final start = (_preSwell * sampleRate).round();
    final m = math.min(n - start, (0.04 * sampleRate).round());
    final thump = Float64List(m);
    var tp = 1e-9;
    for (var i = 0; i < m; i++) {
      thump[i] = body.process(rnd.nextDouble() * 2 - 1);
      if (thump[i].abs() > tp) tp = thump[i].abs();
    }
    for (var i = 0; i < m; i++) {
      final t = i / sampleRate;
      final env = t < 0.003 ? t / 0.003 : math.exp(-(t - 0.003) / 0.006);
      out[start + i] += thump[i] / tp * env * level * 0.7;
    }
  }
  return out;
}

/// An acoustic-style cowbell: a stick click plus a cluster of inharmonic
/// metal partials, each fading at its own rate (the high ones fastest).
Float64List renderCowbell(int sampleRate, math.Random rnd) {
  const partials = [
    // freq Hz, level, decay seconds
    (562.0, 0.55, 0.30),
    (845.0, 1.00, 0.24),
    (1340.0, 0.45, 0.12),
    (1715.0, 0.35, 0.09),
    (2610.0, 0.20, 0.05),
  ];
  final n = (0.9 * sampleRate).round();
  final fade = (0.08 * sampleRate).round(); // no click where the tail ends
  final out = Float64List(n);
  for (final (f, level, decay) in partials) {
    final w = 2 * math.pi * f / sampleRate;
    final phase = rnd.nextDouble() * 2 * math.pi;
    for (var i = 0; i < n; i++) {
      final t = i / sampleRate;
      final attack = t < 0.002 ? t / 0.002 : 1.0;
      final release = i > n - fade ? (n - i) / fade : 1.0;
      out[i] +=
          math.sin(w * i + phase) * level * attack * release * math.exp(-t / decay);
    }
  }
  // stick click: a few milliseconds of bright filtered noise
  final click = _Biquad.bandPass(3800, 1.2, sampleRate);
  final clickLen = (0.006 * sampleRate).round();
  for (var i = 0; i < clickLen; i++) {
    final env = math.exp(-i / (0.0012 * sampleRate));
    out[i] += click.process(rnd.nextDouble() * 2 - 1) * env * 2.5;
  }
  var peak = 1e-9;
  for (final v in out) {
    if (v.abs() > peak) peak = v.abs();
  }
  for (var i = 0; i < n; i++) {
    out[i] /= peak;
  }
  return out;
}

double _tanh(double x) {
  final e = math.exp(2 * x);
  return (e - 1) / (e + 1);
}

class _Biquad {
  final double b0, b1, b2, a1, a2;
  double _x1 = 0, _x2 = 0, _y1 = 0, _y2 = 0;
  _Biquad(this.b0, this.b1, this.b2, this.a1, this.a2);

  factory _Biquad.bandPass(double f, double q, int sr) {
    final w0 = 2 * math.pi * math.min(f, sr * 0.45) / sr;
    final alpha = math.sin(w0) / (2 * q);
    final a0 = 1 + alpha;
    return _Biquad(alpha / a0, 0, -alpha / a0, -2 * math.cos(w0) / a0,
        (1 - alpha) / a0);
  }

  factory _Biquad.highPass(double f, double q, int sr) {
    final w0 = 2 * math.pi * f / sr;
    final c = math.cos(w0);
    final alpha = math.sin(w0) / (2 * q);
    final a0 = 1 + alpha;
    return _Biquad((1 + c) / 2 / a0, -(1 + c) / a0, (1 + c) / 2 / a0,
        -2 * c / a0, (1 - alpha) / a0);
  }

  double process(double x) {
    final y = b0 * x + b1 * _x1 + b2 * _x2 - a1 * _y1 - a2 * _y2;
    _x2 = _x1;
    _x1 = x;
    _y2 = _y1;
    _y1 = y;
    return y;
  }
}

/// 16-bit mono PCM WAV.
Uint8List encodeWav(Float64List samples, int sampleRate) {
  final dataBytes = samples.length * 2;
  final b = ByteData(44 + dataBytes);
  void str(int o, String s) {
    for (var i = 0; i < s.length; i++) {
      b.setUint8(o + i, s.codeUnitAt(i));
    }
  }

  str(0, 'RIFF');
  b.setUint32(4, 36 + dataBytes, Endian.little);
  str(8, 'WAVE');
  str(12, 'fmt ');
  b.setUint32(16, 16, Endian.little);
  b.setUint16(20, 1, Endian.little); // PCM
  b.setUint16(22, 1, Endian.little); // mono
  b.setUint32(24, sampleRate, Endian.little);
  b.setUint32(28, sampleRate * 2, Endian.little);
  b.setUint16(32, 2, Endian.little);
  b.setUint16(34, 16, Endian.little);
  str(36, 'data');
  b.setUint32(40, dataBytes, Endian.little);
  for (var i = 0; i < samples.length; i++) {
    final v = (samples[i].clamp(-1.0, 1.0) * 32767).round();
    b.setInt16(44 + i * 2, v, Endian.little);
  }
  return b.buffer.asUint8List();
}
