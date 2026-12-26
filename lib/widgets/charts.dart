import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../models/models.dart';
import '../theme/app_theme.dart';

/// Smooth radial progress arc transitioning Emerald -> Amber -> Red.
class QuotaRadialGauge extends StatelessWidget {
  final double ratio;
  final String centerValue;
  final String centerLabel;
  final double size;

  const QuotaRadialGauge({
    super.key,
    required this.ratio,
    required this.centerValue,
    required this.centerLabel,
    this.size = 116,
  });

  @override
  Widget build(BuildContext context) {
    final color = AppColors.quotaColor(ratio);
    final trackColor = AppColors.border(context).withValues(alpha: 0.65);

    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _RadialPainter(
          ratio: ratio.clamp(0.0, 1.0),
          color: color,
          trackColor: trackColor,
        ),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                centerValue,
                style: TextStyle(
                  fontSize: size * 0.2,
                  fontWeight: FontWeight.w700,
                  color: color,
                  height: 1.05,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                centerLabel,
                style: TextStyle(
                  fontSize: size * 0.095,
                  color: AppColors.muted(context),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RadialPainter extends CustomPainter {
  final double ratio;
  final Color color;
  final Color trackColor;

  _RadialPainter({
    required this.ratio,
    required this.color,
    required this.trackColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (math.min(size.width, size.height) / 2) - 10;
    const startAngle = -math.pi * 0.5;
    final rect = Rect.fromCircle(center: center, radius: radius);

    final trackPaint = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 10
      ..strokeCap = StrokeCap.round;

    canvas.drawCircle(center, radius, trackPaint);

    if (ratio > 0) {
      final glowPaint = Paint()
        ..color = color.withValues(alpha: 0.28)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 14
        ..strokeCap = StrokeCap.round
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5);
      canvas.drawArc(rect, startAngle, math.pi * 2 * ratio, false, glowPaint);

      final fgPaint = Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 10
        ..strokeCap = StrokeCap.round;
      canvas.drawArc(rect, startAngle, math.pi * 2 * ratio, false, fgPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _RadialPainter old) =>
      old.ratio != ratio || old.color != color || old.trackColor != trackColor;
}

/// Real-time dual-line smooth bandwidth chart (Download + Upload Mbps).
class LiveBandwidthChart extends StatelessWidget {
  final List<BandwidthSample> samples;
  final double height;

  const LiveBandwidthChart({
    super.key,
    required this.samples,
    this.height = 145,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      width: double.infinity,
      child: CustomPaint(
        painter: _BandwidthChartPainter(
          samples: samples,
          gridColor: AppColors.border(context).withValues(alpha: 0.5),
          textColor: AppColors.muted(context),
        ),
      ),
    );
  }
}

class _BandwidthChartPainter extends CustomPainter {
  final List<BandwidthSample> samples;
  final Color gridColor;
  final Color textColor;

  _BandwidthChartPainter({
    required this.samples,
    required this.gridColor,
    required this.textColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (samples.length < 2) return;

    var maxVal = 10.0;
    for (final s in samples) {
      if (s.downMbps > maxVal) maxVal = s.downMbps;
      if (s.upMbps > maxVal) maxVal = s.upMbps;
    }
    maxVal = (maxVal * 1.25).ceilToDouble();

    final padLeft = 8.0;
    final padRight = 38.0;
    final padTop = 10.0;
    final padBottom = 10.0;
    final w = size.width - padLeft - padRight;
    final h = size.height - padTop - padBottom;

    // Grid lines & scale labels
    final gridPaint = Paint()
      ..color = gridColor
      ..strokeWidth = 0.8;
    for (var i = 0; i <= 3; i++) {
      final y = padTop + (h / 3) * i;
      canvas.drawLine(Offset(padLeft, y), Offset(padLeft + w, y), gridPaint);
      final v = maxVal * (1 - i / 3);
      final tp = TextPainter(
        text: TextSpan(
          text: v.toStringAsFixed(0),
          style: TextStyle(color: textColor, fontSize: 10),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(padLeft + w + 6, y - tp.height / 2));
    }

    void drawSeries(List<double> values, Color color, {bool fill = true}) {
      final path = Path();
      final fillPath = Path();
      final step = w / (values.length - 1);

      for (var i = 0; i < values.length; i++) {
        final x = padLeft + i * step;
        final y = padTop + h - (values[i] / maxVal).clamp(0.0, 1.0) * h;
        if (i == 0) {
          path.moveTo(x, y);
          fillPath.moveTo(x, padTop + h);
          fillPath.lineTo(x, y);
        } else {
          final prevX = padLeft + (i - 1) * step;
          final prevY =
              padTop + h - (values[i - 1] / maxVal).clamp(0.0, 1.0) * h;
          final cx = (prevX + x) / 2;
          path.cubicTo(cx, prevY, cx, y, x, y);
          fillPath.cubicTo(cx, prevY, cx, y, x, y);
        }
      }

      if (fill) {
        fillPath.lineTo(padLeft + w, padTop + h);
        fillPath.close();
        final fillPaint = Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              color.withValues(alpha: 0.30),
              color.withValues(alpha: 0.01),
            ],
          ).createShader(Rect.fromLTWH(padLeft, padTop, w, h));
        canvas.drawPath(fillPath, fillPaint);
      }

      final linePaint = Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;
      canvas.drawPath(path, linePaint);

      // Glowing end dot
      final lastX = padLeft + w;
      final lastY =
          padTop + h - (values.last / maxVal).clamp(0.0, 1.0) * h;
      canvas.drawCircle(
          Offset(lastX, lastY), 5, Paint()..color = color.withValues(alpha: 0.28));
      canvas.drawCircle(Offset(lastX, lastY), 3, Paint()..color = color);
    }

    drawSeries(samples.map((s) => s.upMbps).toList(), AppColors.violet,
        fill: false);
    drawSeries(samples.map((s) => s.downMbps).toList(), AppColors.cyan,
        fill: true);
  }

  @override
  bool shouldRepaint(covariant _BandwidthChartPainter old) => true;
}

/// Animated Speedometer Gauge for built-in Speed Test.
class SpeedometerGauge extends StatelessWidget {
  final double mbps;
  final double maxMbps;
  final String phaseLabel;
  final Color accentColor;

  const SpeedometerGauge({
    super.key,
    required this.mbps,
    this.maxMbps = 100,
    required this.phaseLabel,
    this.accentColor = AppColors.emerald,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 230,
      height: 185,
      child: CustomPaint(
        painter: _SpeedGaugePainter(
          ratio: (mbps / maxMbps).clamp(0.0, 1.0),
          accent: accentColor,
          track: AppColors.border(context),
        ),
        child: Align(
          alignment: const Alignment(0, 0.28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                mbps.toStringAsFixed(1),
                style: TextStyle(
                  fontSize: 40,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary(context),
                  height: 1.0,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                'Mbps',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: accentColor,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                phaseLabel,
                style: TextStyle(
                  fontSize: 12,
                  color: AppColors.muted(context),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SpeedGaugePainter extends CustomPainter {
  final double ratio;
  final Color accent;
  final Color track;

  _SpeedGaugePainter({
    required this.ratio,
    required this.accent,
    required this.track,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height * 0.62);
    final radius = size.width * 0.4;
    const startAngle = math.pi * 0.78;
    const sweepTotal = math.pi * 1.44;
    final rect = Rect.fromCircle(center: center, radius: radius);

    // Tick marks
    final tickPaint = Paint()
      ..color = track
      ..strokeWidth = 2;
    for (var i = 0; i <= 16; i++) {
      final a = startAngle + sweepTotal * (i / 16);
      final inner = radius - (i % 4 == 0 ? 18 : 13);
      final outer = radius - 8;
      canvas.drawLine(
        Offset(center.dx + math.cos(a) * inner, center.dy + math.sin(a) * inner),
        Offset(center.dx + math.cos(a) * outer, center.dy + math.sin(a) * outer),
        tickPaint,
      );
    }

    canvas.drawArc(
      rect,
      startAngle,
      sweepTotal,
      false,
      Paint()
        ..color = track.withValues(alpha: 0.65)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 14
        ..strokeCap = StrokeCap.round,
    );

    if (ratio > 0) {
      canvas.drawArc(
        rect,
        startAngle,
        sweepTotal * ratio,
        false,
        Paint()
          ..color = accent.withValues(alpha: 0.28)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 20
          ..strokeCap = StrokeCap.round
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8),
      );

      canvas.drawArc(
        rect,
        startAngle,
        sweepTotal * ratio,
        false,
        Paint()
          ..shader = SweepGradient(
            startAngle: startAngle,
            endAngle: startAngle + sweepTotal,
            colors: const [AppColors.cyan, AppColors.emerald, AppColors.amber],
          ).createShader(rect)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 14
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _SpeedGaugePainter old) =>
      old.ratio != ratio || old.accent != accent;
}

/// 7-day daily usage bar chart with a dashed daily allowance target line.
class WeeklyUsageBarChart extends StatelessWidget {
  final List<double> dailyGb;
  final List<String> labels;
  final double targetDailyGb;
  final double height;

  const WeeklyUsageBarChart({
    super.key,
    required this.dailyGb,
    required this.labels,
    required this.targetDailyGb,
    this.height = 148,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      width: double.infinity,
      child: CustomPaint(
        painter: _WeeklyBarPainter(
          values: dailyGb,
          labels: labels,
          target: targetDailyGb,
          mutedColor: AppColors.muted(context),
          borderColor: AppColors.border(context),
        ),
      ),
    );
  }
}

class _WeeklyBarPainter extends CustomPainter {
  final List<double> values;
  final List<String> labels;
  final double target;
  final Color mutedColor;
  final Color borderColor;

  _WeeklyBarPainter({
    required this.values,
    required this.labels,
    required this.target,
    required this.mutedColor,
    required this.borderColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (values.isEmpty) return;
    final padTop = 18.0;
    final padBottom = 24.0;
    final padH = 8.0;
    final h = size.height - padTop - padBottom;
    final w = size.width - padH * 2;

    var maxVal = target * 1.3;
    for (final v in values) {
      if (v > maxVal) maxVal = v * 1.2;
    }
    if (maxVal < 1) maxVal = 1;

    // Baseline
    canvas.drawLine(
      Offset(padH, padTop + h),
      Offset(padH + w, padTop + h),
      Paint()..color = borderColor,
    );

    // Dashed target line
    final targetY = padTop + h - (target / maxVal).clamp(0.0, 1.0) * h;
    final dashPaint = Paint()
      ..color = AppColors.amber.withValues(alpha: 0.75)
      ..strokeWidth = 1.4;
    for (var x = padH; x < padH + w; x += 9) {
      canvas.drawLine(
        Offset(x, targetY),
        Offset(math.min(x + 5, padH + w), targetY),
        dashPaint,
      );
    }

    final targetTp = TextPainter(
      text: TextSpan(
        text: 'الحد ${target.toStringAsFixed(1)}G',
        style: const TextStyle(
          color: AppColors.amber,
          fontSize: 9.5,
          fontWeight: FontWeight.w700,
        ),
      ),
      textDirection: TextDirection.rtl,
    )..layout();
    targetTp.paint(canvas, Offset(padH + 2, math.max(0, targetY - 13)));

    final slotW = w / values.length;
    final barW = math.min(26.0, slotW * 0.56);

    for (var i = 0; i < values.length; i++) {
      final v = values[i];
      final ratio = (v / maxVal).clamp(0.0, 1.0);
      final barH = math.max(3.0, ratio * h);
      final cx = padH + slotW * i + slotW / 2;
      final isOver = v > target;
      final barColor = isOver ? AppColors.red : AppColors.emerald;

      final rect = RRect.fromRectAndCorners(
        Rect.fromLTWH(cx - barW / 2, padTop + h - barH, barW, barH),
        topLeft: const Radius.circular(6),
        topRight: const Radius.circular(6),
      );
      canvas.drawRRect(
        rect,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [barColor, barColor.withValues(alpha: 0.45)],
          ).createShader(rect.outerRect),
      );

      final vTp = TextPainter(
        text: TextSpan(
          text: v.toStringAsFixed(1),
          style: TextStyle(color: barColor, fontSize: 9.5, fontWeight: FontWeight.w700),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      vTp.paint(canvas, Offset(cx - vTp.width / 2, padTop + h - barH - 13));

      if (i < labels.length) {
        final lTp = TextPainter(
          text: TextSpan(
            text: labels[i],
            style: TextStyle(color: mutedColor, fontSize: 10),
          ),
          textDirection: TextDirection.rtl,
        )..layout();
        lTp.paint(canvas, Offset(cx - lTp.width / 2, padTop + h + 6));
      }
    }
  }

  @override
  bool shouldRepaint(covariant _WeeklyBarPainter old) => true;
}

/// Compact live latency/ping sparkline chart.
class PingSparklineChart extends StatelessWidget {
  final List<int?> latenciesMs;
  final double height;

  const PingSparklineChart({
    super.key,
    required this.latenciesMs,
    this.height = 84,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      width: double.infinity,
      child: CustomPaint(
        painter: _PingSparkPainter(
          values: latenciesMs,
          gridColor: AppColors.border(context).withValues(alpha: 0.5),
        ),
      ),
    );
  }
}

class _PingSparkPainter extends CustomPainter {
  final List<int?> values;
  final Color gridColor;

  _PingSparkPainter({required this.values, required this.gridColor});

  @override
  void paint(Canvas canvas, Size size) {
    if (values.isEmpty) return;
    final pad = 10.0;
    final w = size.width - pad * 2;
    final h = size.height - pad * 2;

    var maxV = 60;
    for (final v in values) {
      if (v != null && v > maxV) maxV = v;
    }
    maxV = (maxV * 1.2).ceil();

    canvas.drawLine(
      Offset(pad, pad + h / 2),
      Offset(pad + w, pad + h / 2),
      Paint()..color = gridColor,
    );

    final slotW = w / math.max(values.length, 1);
    final barW = math.max(3.0, math.min(10.0, slotW * 0.6));

    for (var i = 0; i < values.length; i++) {
      final v = values[i];
      final x = pad + i * slotW + slotW / 2;
      if (v == null) {
        // Packet loss marker
        canvas.drawRect(
          Rect.fromLTWH(x - barW / 2, pad + h - 8, barW, 8),
          Paint()..color = AppColors.red,
        );
      } else {
        final barH = math.max(4.0, (v / maxV).clamp(0.0, 1.0) * h);
        final color = v < 45
            ? AppColors.emerald
            : v < 90
                ? AppColors.amber
                : AppColors.red;
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(x - barW / 2, pad + h - barH, barW, barH),
            const Radius.circular(3),
          ),
          Paint()..color = color,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _PingSparkPainter old) => true;
}

