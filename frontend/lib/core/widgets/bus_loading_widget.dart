import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// Custom animated moving bus loader with parallax skyline/clouds,
/// scrolling dashed road, rotating spoked wheels, suspension bounce,
/// and pulsing status caption.
class BusLoadingWidget extends StatefulWidget {
  const BusLoadingWidget({
    super.key,
    this.message = 'Analyzing passenger demand...',
    this.compact = false,
  });

  final String message;
  final bool compact;

  @override
  State<BusLoadingWidget> createState() => _BusLoadingWidgetState();
}

class _BusLoadingWidgetState extends State<BusLoadingWidget>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2400),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final canvasHeight = widget.compact ? 115.0 : 165.0;
    final canvasWidth = widget.compact ? 250.0 : 330.0;

    return Center(
      child: SingleChildScrollView(
        padding: EdgeInsets.symmetric(vertical: widget.compact ? 16 : 28),
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, _) {
            final t = _controller.value;
            final pulseOpacity =
                0.55 + 0.45 * (0.5 + 0.5 * math.sin(t * 2 * math.pi * 2));

            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: canvasWidth,
                  height: canvasHeight,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(20),
                    gradient: const LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Color(0xFFE3F2FD), Color(0xFFF1F8FF)],
                    ),
                    border: Border.all(color: const Color(0xFFBBDEFB)),
                    boxShadow: [
                      BoxShadow(
                        color: theme.colorScheme.primary.withValues(
                          alpha: 0.08,
                        ),
                        blurRadius: 16,
                        offset: const Offset(0, 6),
                      ),
                    ],
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: CustomPaint(
                    painter: _MovingBusScenePainter(
                      progress: t,
                      primaryColor: theme.colorScheme.primary,
                      accentColor: theme.colorScheme.secondary,
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Opacity(
                  opacity: pulseOpacity.clamp(0.4, 1.0),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.auto_awesome_rounded,
                        size: widget.compact ? 15 : 17,
                        color: theme.colorScheme.primary,
                      ),
                      const SizedBox(width: 7),
                      Flexible(
                        child: Text(
                          widget.message,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: widget.compact ? 13 : 14.5,
                            fontWeight: FontWeight.w700,
                            color: theme.colorScheme.primary,
                            letterSpacing: 0.2,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _MovingBusScenePainter extends CustomPainter {
  _MovingBusScenePainter({
    required this.progress,
    required this.primaryColor,
    required this.accentColor,
  });

  final double progress;
  final Color primaryColor;
  final Color accentColor;

  @override
  void paint(Canvas canvas, Size size) {
    final roadTop = size.height * 0.74;

    // 1. Soft parallax clouds (slow drift right-to-left)
    final cloudPaint = Paint()..color = Colors.white.withValues(alpha: 0.85);
    for (var i = 0; i < 3; i++) {
      final rawX =
          ((1.0 - ((progress * 0.5 + i * 0.36) % 1.0)) * (size.width + 80)) -
          40;
      final cloudY = size.height * (0.18 + (i % 2) * 0.1);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset(rawX, cloudY), width: 46, height: 14),
          const Radius.circular(8),
        ),
        cloudPaint,
      );
      canvas.drawCircle(Offset(rawX - 8, cloudY - 5), 8, cloudPaint);
      canvas.drawCircle(Offset(rawX + 7, cloudY - 6), 10, cloudPaint);
    }

    // 2. Parallax distant city skyline & roadside trees (medium speed right-to-left)
    final skylinePaint = Paint()
      ..color = const Color(0xFF90CAF9).withValues(alpha: 0.42);
    const buildingWidths = [22.0, 16.0, 28.0, 18.0, 24.0, 20.0];
    const buildingHeights = [28.0, 42.0, 34.0, 48.0, 30.0, 38.0];
    final cycleSpan = size.width + 60;
    for (var i = 0; i < buildingWidths.length; i++) {
      final baseOffset = (i / buildingWidths.length) * cycleSpan;
      final bx =
          cycleSpan - ((progress * cycleSpan + baseOffset) % cycleSpan) - 30;
      final bw = buildingWidths[i];
      final bh = buildingHeights[i] * (size.height / 165.0);
      canvas.drawRRect(
        RRect.fromRectAndCorners(
          Rect.fromLTWH(bx, roadTop - bh, bw, bh),
          topLeft: const Radius.circular(3),
          topRight: const Radius.circular(3),
        ),
        skylinePaint,
      );
    }

    // Roadside milestone markers scrolling faster
    final postPaint = Paint()
      ..color = const Color(0xFF64B5F6).withValues(alpha: 0.65);
    for (var i = 0; i < 4; i++) {
      final mx =
          cycleSpan -
          (((progress * 2.0 * cycleSpan) + i * (cycleSpan / 4)) % cycleSpan) -
          20;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(mx, roadTop - 13, 5, 13),
          const Radius.circular(2),
        ),
        postPaint,
      );
    }

    // 3. Road surface & scrolling dashed lane markings
    final roadPaint = Paint()..color = const Color(0xFF334155);
    canvas.drawRect(
      Rect.fromLTWH(0, roadTop, size.width, size.height - roadTop),
      roadPaint,
    );

    final curbPaint = Paint()..color = const Color(0xFF94A3B8);
    canvas.drawRect(Rect.fromLTWH(0, roadTop, size.width, 2.5), curbPaint);

    final dashPaint = Paint()
      ..color = const Color(0xFFFACC15)
      ..strokeWidth = 2.6
      ..strokeCap = StrokeCap.round;
    const dashWidth = 18.0;
    const dashGap = 16.0;
    const dashPeriod = dashWidth + dashGap;
    final dashShift = (progress * 4 * dashPeriod) % dashPeriod;
    final laneY = roadTop + (size.height - roadTop) * 0.52;
    for (double x = -dashPeriod; x < size.width + dashPeriod; x += dashPeriod) {
      final startX = x - dashShift;
      canvas.drawLine(
        Offset(startX, laneY),
        Offset(startX + dashWidth, laneY),
        dashPaint,
      );
    }

    // 4. Stylized Smart Transit Bus with suspension bounce & subtle horizontal sway
    final scale = (size.height / 165.0).clamp(0.68, 1.15);
    final bounceY = math.sin(progress * 2 * math.pi * 3) * 2.2 * scale;
    final swayX = math.sin(progress * 2 * math.pi) * 6.0 * scale;

    final busWidth = 132.0 * scale;
    final busHeight = 56.0 * scale;
    final wheelRadius = 10.5 * scale;
    final busLeft = (size.width - busWidth) / 2 + swayX;
    final wheelCenterY = roadTop + 2.0 * scale;
    final busBottom = wheelCenterY - 2.0 * scale + bounceY;
    final busTop = busBottom - busHeight;

    // Bus shadow on road
    final shadowPaint = Paint()..color = Colors.black.withValues(alpha: 0.25);
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(
          size.width / 2 + swayX,
          wheelCenterY + wheelRadius * 0.78,
        ),
        width: busWidth * 0.92,
        height: 7.0 * scale,
      ),
      shadowPaint,
    );

    // Exhaust puffs behind the bus (left side)
    for (var p = 0; p < 3; p++) {
      final puffPhase = (progress * 3 + p * 0.33) % 1.0;
      final puffX = busLeft - (8 + puffPhase * 24) * scale;
      final puffY = busBottom - (6 + puffPhase * 10) * scale;
      final puffRadius = (3.5 + puffPhase * 5.0) * scale;
      final puffPaint = Paint()
        ..color = Colors.white.withValues(alpha: (1.0 - puffPhase) * 0.55);
      canvas.drawCircle(Offset(puffX, puffY), puffRadius, puffPaint);
    }

    // Headlight beam ahead of bus (right side)
    final beamPath = Path()
      ..moveTo(busLeft + busWidth, busBottom - 12 * scale)
      ..lineTo(busLeft + busWidth + 34 * scale, busBottom - 20 * scale)
      ..lineTo(busLeft + busWidth + 34 * scale, busBottom - 1 * scale)
      ..close();
    final beamPaint = Paint()
      ..shader =
          LinearGradient(
            colors: [
              const Color(0xFFFFF59D).withValues(alpha: 0.55),
              const Color(0xFFFFF59D).withValues(alpha: 0.0),
            ],
          ).createShader(
            Rect.fromLTWH(
              busLeft + busWidth,
              busBottom - 22 * scale,
              36 * scale,
              22 * scale,
            ),
          );
    canvas.drawPath(beamPath, beamPaint);

    // Bus main body
    final bodyRect = RRect.fromRectAndCorners(
      Rect.fromLTWH(busLeft, busTop, busWidth, busHeight),
      topLeft: Radius.circular(10 * scale),
      topRight: Radius.circular(14 * scale),
      bottomLeft: Radius.circular(6 * scale),
      bottomRight: Radius.circular(6 * scale),
    );
    final bodyPaint = Paint()..color = primaryColor;
    canvas.drawRRect(bodyRect, bodyPaint);

    // Roof AC pod
    final roofPaint = Paint()..color = accentColor;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(
          busLeft + 24 * scale,
          busTop - 4.5 * scale,
          52 * scale,
          5 * scale,
        ),
        Radius.circular(3 * scale),
      ),
      roofPaint,
    );

    // Accent stripe across mid-body
    final stripePaint = Paint()..color = const Color(0xFF38BDF8);
    canvas.drawRect(
      Rect.fromLTWH(busLeft, busTop + busHeight * 0.56, busWidth, 5.5 * scale),
      stripePaint,
    );

    // Passenger windows + front windshield
    final windowPaint = Paint()..color = const Color(0xFFE0F2FE);
    final windowTop = busTop + 8 * scale;
    final windowHeight = 19 * scale;
    final windowWidth = 19 * scale;
    for (var w = 0; w < 4; w++) {
      final wx = busLeft + (10 + w * 24) * scale;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(wx, windowTop, windowWidth, windowHeight),
          Radius.circular(4 * scale),
        ),
        windowPaint,
      );
    }
    // Front windshield
    canvas.drawRRect(
      RRect.fromRectAndCorners(
        Rect.fromLTWH(
          busLeft + 107 * scale,
          windowTop,
          21 * scale,
          windowHeight + 3 * scale,
        ),
        topLeft: Radius.circular(3 * scale),
        bottomLeft: Radius.circular(3 * scale),
        topRight: Radius.circular(9 * scale),
        bottomRight: Radius.circular(3 * scale),
      ),
      windowPaint,
    );

    // Headlight & tail light
    canvas.drawCircle(
      Offset(busLeft + busWidth - 3 * scale, busBottom - 10 * scale),
      3.5 * scale,
      Paint()..color = const Color(0xFFFDE047),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(
          busLeft + 1.5 * scale,
          busBottom - 14 * scale,
          3.5 * scale,
          8 * scale,
        ),
        Radius.circular(1.5 * scale),
      ),
      Paint()..color = const Color(0xFFEF4444),
    );

    // 5. Rotating front and rear wheels
    final wheelAngle = progress * 2 * math.pi * 4;
    _drawWheel(
      canvas,
      Offset(busLeft + 28 * scale, wheelCenterY),
      wheelRadius,
      wheelAngle,
    );
    _drawWheel(
      canvas,
      Offset(busLeft + busWidth - 28 * scale, wheelCenterY),
      wheelRadius,
      wheelAngle,
    );
  }

  void _drawWheel(Canvas canvas, Offset center, double radius, double angle) {
    // Outer tire
    canvas.drawCircle(center, radius, Paint()..color = const Color(0xFF0F172A));
    // Rim
    canvas.drawCircle(
      center,
      radius * 0.62,
      Paint()..color = const Color(0xFFCBD5E1),
    );
    // Rotating spokes
    final spokePaint = Paint()
      ..color = const Color(0xFF334155)
      ..strokeWidth = radius * 0.16
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < 4; i++) {
      final a = angle + i * (math.pi / 2);
      final dx = math.cos(a) * radius * 0.55;
      final dy = math.sin(a) * radius * 0.55;
      canvas.drawLine(
        Offset(center.dx - dx, center.dy - dy),
        Offset(center.dx + dx, center.dy + dy),
        spokePaint,
      );
    }
    // Hubcap center
    canvas.drawCircle(center, radius * 0.22, Paint()..color = primaryColor);
  }

  @override
  bool shouldRepaint(covariant _MovingBusScenePainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.primaryColor != primaryColor;
  }
}
