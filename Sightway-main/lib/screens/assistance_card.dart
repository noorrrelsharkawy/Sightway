import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'style.dart';

class AssistanceCard extends StatelessWidget {
  const AssistanceCard({
    super.key,
    required this.active,
    required this.sound,
    required this.toggle,
    required this.connected,
  });
  final bool active, sound, connected;
  final VoidCallback? toggle;
  @override
  Widget build(BuildContext context) {
    final color = active ? mint : gold;
    final hint = !sound
        ? 'Voice assistance is off in Settings.'
        : !active
        ? 'Start to hear spoken alerts.'
        : !connected
        ? 'Connect your stick for sensor alerts.'
        : 'Listening for stick alerts.';
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: const LinearGradient(
          colors: [Color(0xff102e4b), Color(0xff124863), Color(0xff0f605f)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        boxShadow: const [
          BoxShadow(
            color: Color(0x20132e48),
            offset: Offset(0, 6),
            blurRadius: 14,
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(24),
        child: Stack(
          children: [
            Positioned(
              right: -21,
              top: -26,
              child: ExcludeSemantics(
                child: CustomPaint(
                  size: const Size(164, 164),
                  painter: _Beacon(active),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  LayoutBuilder(
                    builder: (ctx, c) {
                      final wide =
                          c.maxWidth >= 285 &&
                          MediaQuery.textScalerOf(ctx).scale(20) <= 23;
                      return Padding(
                        padding: EdgeInsets.only(right: wide ? 74 : 0),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Semantics(
                              liveRegion: true,
                              child: Row(
                                children: [
                                  Container(
                                    width: 10,
                                    height: 10,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: color,
                                      boxShadow: [
                                        BoxShadow(
                                          color: color.withValues(alpha: .16),
                                          spreadRadius: 4,
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Text(
                                      active
                                          ? 'Assistance Active'
                                          : 'Assistance Inactive',
                                      style: title.copyWith(
                                        color: Colors.white,
                                        fontSize: 21,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            small,
                            Text(
                              hint,
                              style: note.copyWith(
                                color: const Color(0xffdbedf5),
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: 20),
                  action(
                    active ? 'Stop Assistance' : 'Start Assistance',
                    active
                        ? Icons.stop_circle_outlined
                        : Icons.play_circle_fill_rounded,
                    toggle,
                    background: active ? rose : mint,
                    foreground: active ? red : ink,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// Decorative navigation signal, deliberately separate from real sensor readings.
class _Beacon extends CustomPainter {
  const _Beacon(this.active);
  final bool active;
  @override
  void paint(Canvas canvas, Size size) {
    const c = Offset(88, 80);
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    for (final radius in [22.0, 39.0, 57.0, 75.0]) {
      p
        ..color = mint.withValues(alpha: active ? 0.22 : .12)
        ..strokeWidth = 1.2;
      canvas.drawCircle(c, radius, p);
      p
        ..color = mint.withValues(alpha: active ? 0.58 : .23)
        ..strokeWidth = 2.0;
      canvas.drawArc(
        Rect.fromCircle(center: c, radius: radius),
        -1.4 + radius * .02,
        math.pi * .43,
        false,
        p,
      );
    }
    p
      ..style = PaintingStyle.fill
      ..color = mint.withValues(alpha: active ? 0.90 : .38);
    final pointer = Path()
      ..moveTo(c.dx + 11, c.dy - 14)
      ..lineTo(c.dx + 4, c.dy + 13)
      ..lineTo(c.dx - 2, c.dy + 3)
      ..lineTo(c.dx - 14, c.dy - 1)
      ..close();
    canvas.drawPath(pointer, p);
  }

  @override
  bool shouldRepaint(_Beacon oldDelegate) => oldDelegate.active != active;
}

class Wordmark extends StatelessWidget {
  const Wordmark({super.key});
  @override
  Widget build(BuildContext context) => Row(
    children: [
      Container(
        width: 44,
        height: 44,
        decoration: BoxDecoration(
          color: ink,
          borderRadius: BorderRadius.circular(15),
        ),
        child: const Icon(Icons.visibility_outlined, color: mint, size: 29),
      ),
      const SizedBox(width: 11),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Sightway',
              style: TextStyle(
                fontSize: 23,
                height: 1.12,
                letterSpacing: -.8,
                fontWeight: FontWeight.w800,
                color: ink,
              ),
            ),
            Text(
              'Blind Stick Assistant',
              style: note.copyWith(fontSize: 13, fontWeight: FontWeight.w500),
            ),
          ],
        ),
      ),
    ],
  );
}
