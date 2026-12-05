import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

class Subdivision {
  final String name;
  final int perBeat;
  const Subdivision(this.name, this.perBeat);
}

const subdivisions = [
  Subdivision('Quarters', 1),
  Subdivision('Eighths', 2),
  Subdivision('Triplets', 3),
  Subdivision('Sixteenths', 4),
];

class ShakerTone {
  final String name;
  final double freq; // band-pass centre, Hz
  final double q;
  final double length; // seconds of decay
  const ShakerTone(this.name, this.freq, this.q, this.length);
}

const shakerTones = [
  ShakerTone('Egg', 5200, 1.1, 0.07),
  ShakerTone('Bright', 8000, 1.4, 0.05),
  ShakerTone('Warm', 3400, 0.9, 0.09),
  ShakerTone('Cabasa', 6500, 2.2, 0.035),
];

const tempoPresets = [60, 80, 96, 110, 120, 140, 160];
const minBpm = 30;
const maxAccentBeat = 4;
const maxBpm = 260;

String tempoTerm(int bpm) {
  const terms = [
    (40, 'Grave'),
    (60, 'Largo'),
    (66, 'Larghetto'),
    (76, 'Adagio'),
    (108, 'Andante'),
    (120, 'Moderato'),
    (156, 'Allegro'),
    (176, 'Vivace'),
    (200, 'Presto'),
  ];
  for (final t in terms) {
    if (bpm < t.$1) return t.$2;
  }
  return 'Prestissimo';
}

class MetronomeSettings {
  final int bpm;
  final int beats; // beats per bar, 1-12
  final int perBeat; // shakes per beat: 1, 2, 3 or 4
  final int swing; // 0-60 (%), only for 2 or 4 per beat
  final int accentBeat; // 0 = no accent, otherwise the accented beat (1-4)
  final int tone; // index into shakerTones
  final double volume; // 0-1
  final double ghost; // 0.1-1, level of off-beat shakes
  final bool cowbell; // cowbell on beat 1

  const MetronomeSettings({
    this.bpm = 96,
    this.beats = 4,
    this.perBeat = 1,
    this.swing = 0,
    this.accentBeat = 1,
    this.tone = 0,
    this.volume = 0.8,
    this.ghost = 0.45,
    this.cowbell = false,
  });

  bool get swingAllowed => perBeat == 2 || perBeat == 4;

  /// The 0-based beat that gets the accent, or -1 for none (including when
  /// the chosen beat is beyond the bar, e.g. beat 4 in 3/4).
  int get accentIndex =>
      accentBeat >= 1 && accentBeat <= beats ? accentBeat - 1 : -1;

  MetronomeSettings copyWith({
    int? bpm,
    int? beats,
    int? perBeat,
    int? swing,
    int? accentBeat,
    int? tone,
    double? volume,
    double? ghost,
    bool? cowbell,
  }) =>
      MetronomeSettings(
        bpm: (bpm ?? this.bpm).clamp(minBpm, maxBpm),
        beats: (beats ?? this.beats).clamp(1, 12),
        perBeat: perBeat ?? this.perBeat,
        swing: (swing ?? this.swing).clamp(0, 60),
        accentBeat: (accentBeat ?? this.accentBeat).clamp(0, maxAccentBeat),
        tone: (tone ?? this.tone).clamp(0, shakerTones.length - 1),
        volume: (volume ?? this.volume).clamp(0.0, 1.0),
        ghost: (ghost ?? this.ghost).clamp(0.1, 1.0),
        cowbell: cowbell ?? this.cowbell,
      );

  /// True when a change needs the audio loop to be re-rendered
  /// (everything except volume, which is applied live).
  bool soundDiffers(MetronomeSettings o) =>
      bpm != o.bpm ||
      beats != o.beats ||
      perBeat != o.perBeat ||
      swing != o.swing ||
      accentBeat != o.accentBeat ||
      tone != o.tone ||
      ghost != o.ghost ||
      cowbell != o.cowbell;

  Map<String, dynamic> toJson() => {
        'bpm': bpm,
        'beats': beats,
        'perBeat': perBeat,
        'swing': swing,
        'accentBeat': accentBeat,
        'tone': tone,
        'volume': volume,
        'ghost': ghost,
        'cowbell': cowbell,
      };

  factory MetronomeSettings.fromJson(Map<String, dynamic> j) {
    const d = MetronomeSettings();
    return d.copyWith(
      bpm: (j['bpm'] as num?)?.toInt(),
      beats: (j['beats'] as num?)?.toInt(),
      perBeat: (j['perBeat'] as num?)?.toInt(),
      swing: (j['swing'] as num?)?.toInt(),
      // older saves stored a bool for "accent beat one"
      accentBeat: (j['accentBeat'] as num?)?.toInt() ??
          (j['accent'] is bool ? ((j['accent'] as bool) ? 1 : 0) : null),
      tone: (j['tone'] as num?)?.toInt(),
      volume: (j['volume'] as num?)?.toDouble(),
      ghost: (j['ghost'] as num?)?.toDouble(),
      cowbell: j['cowbell'] as bool?,
    );
  }

  static const _key = 'shaker_metronome_settings';

  static Future<MetronomeSettings> load() async {
    try {
      final p = await SharedPreferences.getInstance();
      final s = p.getString(_key);
      if (s == null) return const MetronomeSettings();
      return MetronomeSettings.fromJson(jsonDecode(s) as Map<String, dynamic>);
    } catch (_) {
      return const MetronomeSettings();
    }
  }

  Future<void> save() async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString(_key, jsonEncode(toJson()));
    } catch (_) {}
  }
}
