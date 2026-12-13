import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:material_ui/material_ui.dart';

class Melody extends StatefulWidget {
  const Melody({super.key});

  @override
  State<Melody> createState() => _MelodyState();
}

class _MelodyState extends State<Melody> {
  AudioPlayer? player;
  bool loading = false;
  bool playing = false;
  int elapsed = 0;

  AudioPlayer createPlayer() {
    final audio = AudioPlayer();
    audio.onPositionChanged.listen((position) {
      if (mounted && playing) setState(() => elapsed = position.inMilliseconds);
    });
    audio.onPlayerStateChanged.listen((state) {
      if (!mounted) return;
      setState(() {
        playing = state == PlayerState.playing;
        if (state == PlayerState.completed) elapsed = 0;
      });
    });
    return audio;
  }

  Future<void> toggle() async {
    if (loading) return;
    setState(() => loading = true);
    try {
      final audio = player ??= createPlayer();
      if (playing) {
        await audio.pause();
      } else if (audio.state == PlayerState.paused) {
        await audio.resume();
      } else {
        await audio.play(AssetSource('melody.wav'));
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Couldn’t play the sample. Try again.')),
        );
      }
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  void dispose() {
    unawaited(player?.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final remaining = (8 - elapsed ~/ 1000).clamp(0, 8);
    return Row(
      children: [
        IconButton(
          tooltip: playing ? 'Pause sample' : 'Play sample',
          style: IconButton.styleFrom(
            backgroundColor: const Color(0xfff5f5f8),
            foregroundColor: const Color(0xff25252c),
            fixedSize: const Size.square(48),
          ),
          onPressed: loading ? null : toggle,
          icon: Icon(
            playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
            size: 30,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: CustomPaint(
            size: const Size.fromHeight(36),
            painter: _Wave(elapsed),
          ),
        ),
        const SizedBox(width: 10),
        Text(
          '0:0$remaining',
          style: const TextStyle(fontSize: 12, color: Color(0xff686778)),
        ),
      ],
    );
  }
}

class _Wave extends CustomPainter {
  const _Wave(this.elapsed);
  final int elapsed;
  static const heights = [
    11,
    18,
    27,
    14,
    20,
    26,
    12,
    15,
    22,
    19,
    13,
    8,
    17,
    22,
    15,
    10,
    12,
    16,
    11,
    8,
    14,
    20,
    25,
    31,
    19,
    12,
    17,
    9,
    18,
    22,
    29,
    24,
    16,
    12,
  ];
  @override
  void paint(Canvas canvas, Size size) {
    final step = size.width / heights.length;
    final paint = Paint()
      ..strokeCap = StrokeCap.round
      ..strokeWidth = step * .57;
    for (var i = 0; i < heights.length; i++) {
      final x = (i + .5) * step;
      final half = heights[i] / 2;
      paint.color = i / heights.length < elapsed / 8000
          ? const Color(0xff332d90)
          : const Color(0xff7169e5);
      canvas.drawLine(
        Offset(x, size.height / 2 - half),
        Offset(x, size.height / 2 + half),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_Wave oldDelegate) => oldDelegate.elapsed != elapsed;
}
