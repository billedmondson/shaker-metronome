import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import 'metronome_engine.dart';
import 'settings.dart';
import 'shaker_synth.dart';

const stageColor = Color(0xFF0F3D3A);
const panelColor = Color(0xFF12403C);
const pipOff = Color(0xFF1F5A54);
const eggColor = Color(0xFFF2C14E);
const coral = Color(0xFFFF6B57);
const ink = Color(0xFFEAF5F2);
const mute = Color(0xFF9CC2BC);

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ShakerApp());
}

class ShakerApp extends StatelessWidget {
  const ShakerApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Shaker Metronome',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        colorScheme: ColorScheme.fromSeed(
          seedColor: stageColor,
          brightness: Brightness.dark,
          primary: coral,
          secondary: eggColor,
          surface: const Color(0xFF0C2B29),
        ),
        scaffoldBackgroundColor: const Color(0xFF0C2B29),
        sliderTheme: const SliderThemeData(
          activeTrackColor: coral,
          thumbColor: coral,
          inactiveTrackColor: pipOff,
        ),
      ),
      home: const MetronomePage(),
    );
  }
}

class MetronomePage extends StatefulWidget {
  const MetronomePage({super.key});

  @override
  State<MetronomePage> createState() => _MetronomePageState();
}

class _MetronomePageState extends State<MetronomePage>
    with SingleTickerProviderStateMixin {
  final engine = MetronomeEngine();
  MetronomeSettings s = const MetronomeSettings();
  bool playing = false;
  late final Ticker _ticker;
  ShakeEvent? _event;
  Timer? _restartDebounce;
  final List<DateTime> _taps = [];

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onTick);
    MetronomeSettings.load().then((loaded) {
      if (mounted) setState(() => s = loaded);
    });
  }

  @override
  void dispose() {
    _ticker.dispose();
    _restartDebounce?.cancel();
    engine.dispose();
    WakelockPlus.disable();
    super.dispose();
  }

  void _onTick(Duration _) {
    final e = engine.currentEvent();
    if (!identical(e, _event)) setState(() => _event = e);
  }

  Future<void> _toggle() async {
    HapticFeedback.lightImpact();
    if (playing) {
      setState(() {
        playing = false;
        _event = null;
      });
      _ticker.stop();
      await engine.stop();
      WakelockPlus.disable();
    } else {
      setState(() => playing = true);
      await engine.start(s);
      if (!_ticker.isActive) _ticker.start();
      WakelockPlus.enable(); // keep the screen on while it plays
    }
  }

  void _update(MetronomeSettings next) {
    final old = s;
    setState(() => s = next);
    next.save();
    if (!playing) return;
    if (next.volume != old.volume) engine.setVolume(next.volume);
    if (next.soundDiffers(old)) {
      _restartDebounce?.cancel();
      _restartDebounce = Timer(const Duration(milliseconds: 150), () {
        if (playing) engine.start(s);
      });
    }
  }

  void _tap() {
    HapticFeedback.selectionClick();
    final now = DateTime.now();
    if (_taps.isNotEmpty &&
        now.difference(_taps.last) > const Duration(seconds: 2)) {
      _taps.clear();
    }
    _taps.add(now);
    if (_taps.length > 6) _taps.removeAt(0);
    if (_taps.length > 1) {
      final ms = now.difference(_taps.first).inMicroseconds /
          1000 /
          (_taps.length - 1);
      _update(s.copyWith(bpm: (60000 / ms).round()));
    }
    if (!playing) engine.preview(s);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(4, 8, 4, 12),
              child: Text('Shaker metronome',
                  style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800)),
            ),
            _stage(),
            const SizedBox(height: 14),
            _tempoCard(),
            _beatsCard(),
            _patternCard(),
            _soundCard(),
          ],
        ),
      ),
    );
  }

  Widget _stage() {
    final e = _event;
    double angle = 0, lift = 0;
    if (e != null) {
      final deg = e.accent ? 16.0 : (e.onBeat ? 11.0 : 6.0);
      angle = (e.forward ? -1 : 1) * deg * math.pi / 180;
      lift = e.accent ? -8 : -3;
    }
    return Container(
      decoration: BoxDecoration(
        color: stageColor,
        borderRadius: BorderRadius.circular(22),
      ),
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 20),
      child: Column(
        children: [
          SizedBox(
            height: 190,
            child: TweenAnimationBuilder<double>(
              tween: Tween(end: angle),
              duration: const Duration(milliseconds: 70),
              curve: Curves.easeOutBack,
              builder: (_, a, child) => Transform.translate(
                offset: Offset(0, lift),
                child: Transform.rotate(
                  angle: a,
                  alignment: const Alignment(0, 0.7),
                  child: child,
                ),
              ),
              child: const CustomPaint(
                size: Size(150, 180),
                painter: EggPainter(),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text('${s.bpm}',
              style: const TextStyle(
                  fontSize: 88,
                  height: 1,
                  fontWeight: FontWeight.w800,
                  color: ink,
                  fontFeatures: [FontFeature.tabularFigures()])),
          const Text('beats per minute',
              style: TextStyle(color: mute, fontSize: 15)),
          const SizedBox(height: 4),
          Text(tempoTerm(s.bpm),
              style: const TextStyle(color: eggColor, fontSize: 15)),
          const SizedBox(height: 16),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 10,
            runSpacing: 10,
            children: List.generate(s.beats, (i) {
              final on = e != null && e.beat == i;
              final ac = i == s.accentIndex;
              return AnimatedScale(
                scale: on ? 1.25 : 1,
                duration: const Duration(milliseconds: 60),
                child: Container(
                  width: 22,
                  height: 22,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: on ? (ac ? coral : eggColor) : pipOff,
                    border: ac ? Border.all(color: coral, width: 3) : null,
                  ),
                ),
              );
            }),
          ),
          const SizedBox(height: 20),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              SizedBox(
                height: 56,
                width: 160,
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: playing ? coral : eggColor,
                    foregroundColor:
                        playing ? Colors.white : const Color(0xFF2A1D00),
                    textStyle: const TextStyle(
                        fontSize: 20, fontWeight: FontWeight.w700),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14)),
                  ),
                  onPressed: _toggle,
                  child: Text(playing ? 'Stop' : 'Start'),
                ),
              ),
              const SizedBox(width: 10),
              SizedBox(
                height: 56,
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: ink,
                    side: const BorderSide(color: Color(0xFF2F7A72), width: 2),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14)),
                    textStyle: const TextStyle(
                        fontSize: 16, fontWeight: FontWeight.w700),
                  ),
                  onPressed: _tap,
                  child: const Text('Tap tempo'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _card(String title, List<Widget> children) => Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        decoration: BoxDecoration(
          color: panelColor,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: pipOff),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title,
                style: const TextStyle(
                    color: mute, fontSize: 15, fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            ...children,
          ],
        ),
      );

  Widget _chips(List<String> labels, int selected, ValueChanged<int> onPick) =>
      Wrap(
        spacing: 6,
        runSpacing: 6,
        children: List.generate(
          labels.length,
          (i) => ChoiceChip(
            label: Text(labels[i]),
            selected: i == selected,
            showCheckmark: false,
            onSelected: (_) => onPick(i),
          ),
        ),
      );

  Widget _sliderRow(String label, double value, double min, double max,
          String shown, ValueChanged<double>? onChanged) =>
      Row(
        children: [
          SizedBox(width: 64, child: Text(label)),
          Expanded(
            child: Slider(
                value: value.clamp(min, max),
                min: min,
                max: max,
                onChanged: onChanged),
          ),
          SizedBox(
            width: 48,
            child: Text(shown,
                textAlign: TextAlign.right,
                style: const TextStyle(fontWeight: FontWeight.w700)),
          ),
        ],
      );

  Widget _tempoCard() => _card('Tempo', [
        Row(
          children: [
            IconButton.filledTonal(
              tooltip: 'Slower',
              onPressed: () => _update(s.copyWith(bpm: s.bpm - 1)),
              icon: const Icon(Icons.remove),
            ),
            Expanded(
              child: Slider(
                value: s.bpm.toDouble(),
                min: minBpm.toDouble(),
                max: maxBpm.toDouble(),
                onChanged: (v) => _update(s.copyWith(bpm: v.round())),
              ),
            ),
            IconButton.filledTonal(
              tooltip: 'Faster',
              onPressed: () => _update(s.copyWith(bpm: s.bpm + 1)),
              icon: const Icon(Icons.add),
            ),
          ],
        ),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final p in tempoPresets)
              ActionChip(
                label: Text('$p'),
                onPressed: () => _update(s.copyWith(bpm: p)),
              ),
          ],
        ),
      ]);

  Widget _beatsCard() => _card('Beats per bar', [
        _chips([for (var i = 1; i <= 12; i++) '$i'], s.beats - 1,
            (i) => _update(s.copyWith(beats: i + 1))),
        const SizedBox(height: 12),
        const Text('Accent', style: TextStyle(color: mute)),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (var a = 0; a <= maxAccentBeat; a++)
              ChoiceChip(
                label: Text(a == 0 ? 'None' : 'Beat $a'),
                selected: s.accentBeat == a,
                showCheckmark: false,
                // a beat past the end of the bar can't be accented
                onSelected: a <= s.beats
                    ? (_) => _update(s.copyWith(accentBeat: a))
                    : null,
              ),
          ],
        ),
        if (s.accentBeat > s.beats)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
                'Beat ${s.accentBeat} isn\'t in a ${s.beats}-beat bar, so no beat is accented.',
                style: const TextStyle(color: mute, fontSize: 13)),
          ),
      ]);

  Widget _patternCard() => _card('Shake pattern', [
        _chips(
            [for (final d in subdivisions) d.name],
            subdivisions.indexWhere((d) => d.perBeat == s.perBeat),
            (i) => _update(s.copyWith(perBeat: subdivisions[i].perBeat))),
        const SizedBox(height: 4),
        _sliderRow(
            'Swing',
            s.swing.toDouble(),
            0,
            60,
            s.swingAllowed ? '${s.swing}%' : 'n/a',
            s.swingAllowed
                ? (v) => _update(s.copyWith(swing: v.round()))
                : null),
      ]);

  Widget _soundCard() => _card('Shaker sound', [
        _chips([for (final t in shakerTones) t.name], s.tone, (i) {
          final next = s.copyWith(tone: i);
          _update(next);
          if (!playing) engine.preview(next);
        }),
        const SizedBox(height: 4),
        _sliderRow('Volume', s.volume, 0, 1, '${(s.volume * 100).round()}%',
            (v) => _update(s.copyWith(volume: v))),
        _sliderRow('Ghosts', s.ghost, 0.1, 1, '${(s.ghost * 100).round()}%',
            (v) => _update(s.copyWith(ghost: v))),
        SwitchListTile.adaptive(
          contentPadding: EdgeInsets.zero,
          title: const Text('Cowbell on beat 1'),
          value: s.cowbell,
          onChanged: (v) => _update(s.copyWith(cowbell: v)),
        ),
      ]);
}

/// The egg shaker: shaded shell, seam, highlight and a few visible seeds.
class EggPainter extends CustomPainter {
  const EggPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final shadow = Paint()..color = const Color(0x47000000);
    canvas.drawOval(
        Rect.fromCenter(
            center: Offset(w / 2, h - 4), width: w * 0.6, height: 12),
        shadow);

    final egg = Path()
      ..moveTo(w / 2, 0)
      ..cubicTo(w * 0.88, 0, w, h * 0.5, w, h * 0.66)
      ..cubicTo(w, h * 0.9, w * 0.78, h * 0.94, w / 2, h * 0.94)
      ..cubicTo(w * 0.22, h * 0.94, 0, h * 0.9, 0, h * 0.66)
      ..cubicTo(0, h * 0.5, w * 0.12, 0, w / 2, 0)
      ..close();
    final shell = Paint()
      ..shader = const RadialGradient(
        center: Alignment(-0.3, -0.45),
        radius: 0.95,
        colors: [Color(0xFFFFF1C4), eggColor, Color(0xFFB9821F)],
        stops: [0, 0.35, 1],
      ).createShader(Offset.zero & size);
    canvas.drawPath(egg, shell);

    final seam = Paint()
      ..color = const Color(0x738A5D12)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3;
    canvas.drawPath(
        Path()
          ..moveTo(w * 0.04, h * 0.58)
          ..quadraticBezierTo(w / 2, h * 0.7, w * 0.96, h * 0.58),
        seam);

    canvas.save();
    canvas.translate(w * 0.32, h * 0.26);
    canvas.rotate(-0.42);
    canvas.drawOval(Rect.fromCenter(center: Offset.zero, width: 26, height: 40),
        Paint()..color = const Color(0x59FFFFFF));
    canvas.restore();

    final seed = Paint()..color = const Color(0x8C7A4D0A);
    for (final p in const [
      Offset(0.42, 0.78),
      Offset(0.5, 0.81),
      Offset(0.58, 0.78),
      Offset(0.46, 0.74),
      Offset(0.55, 0.84),
    ]) {
      canvas.drawCircle(Offset(w * p.dx, h * p.dy), 3.5, seed);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
