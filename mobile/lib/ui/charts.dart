import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../util/format.dart';
import 'common.dart';

class ChartPoint {
  ChartPoint(this.date, this.value, this.label);
  final String date; // YYYY-MM-DD
  final double value;
  final String label; // tooltip text
}

enum ChartKind { line, bar }

/// Line or bar chart over days, with a tap/drag tooltip.
class DayChart extends StatefulWidget {
  const DayChart({
    super.key,
    required this.points,
    required this.kind,
    required this.color,
    required this.yLabel,
    this.goal,
    this.from,
    this.to,
    this.stepDays = 1,
    this.height = 210,
  });

  final List<ChartPoint> points;
  final ChartKind kind;
  final Color color;
  final String Function(double) yLabel;
  final double? goal;
  final DateTime? from;
  final DateTime? to;
  final int stepDays;
  final double height;

  @override
  State<DayChart> createState() => _DayChartState();
}

class _DayChartState extends State<DayChart> {
  int? _sel;

  @override
  void didUpdateWidget(DayChart old) {
    super.didUpdateWidget(old);
    if (old.points != widget.points) _sel = null;
  }

  @override
  Widget build(BuildContext context) {
    if (widget.points.isEmpty) {
      return SizedBox(
        height: widget.height,
        child: Center(child: Text('Nothing logged in this range yet.', style: TextStyle(color: Palette.muted(context)))),
      );
    }
    return LayoutBuilder(builder: (context, box) {
      final geo = _Geometry(widget, Size(box.maxWidth, widget.height));
      void pick(Offset o) {
        var best = 0;
        var bd = double.infinity;
        for (var i = 0; i < geo.xs.length; i++) {
          final d = (geo.xs[i] - o.dx).abs();
          if (d < bd) {
            bd = d;
            best = i;
          }
        }
        setState(() => _sel = best);
      }

      final sel = _sel;
      return GestureDetector(
        onTapDown: (d) => pick(d.localPosition),
        onHorizontalDragUpdate: (d) => pick(d.localPosition),
        onHorizontalDragEnd: (_) {},
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            CustomPaint(
              size: Size(box.maxWidth, widget.height),
              painter: _ChartPainter(
                geo: geo,
                widget: widget,
                selected: sel,
                ink: Palette.muted(context),
                grid: Palette.line(context),
                card: Palette.card(context),
                goalColor: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.55),
              ),
            ),
            if (sel != null && sel < widget.points.length)
              Positioned(
                left: (geo.xs[sel] - 60).clamp(0.0, math.max(0.0, box.maxWidth - 120)),
                top: math.max(0.0, geo.ys[sel] - 56),
                child: IgnorePointer(
                  child: Container(
                    width: 120,
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.inverseSurface,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(widget.points[sel].label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: Theme.of(context).colorScheme.onInverseSurface, fontWeight: FontWeight.w700, fontSize: 13)),
                        Text(fmtDayShort(widget.points[sel].date),
                            style: TextStyle(color: Theme.of(context).colorScheme.onInverseSurface.withValues(alpha: 0.7), fontSize: 12)),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      );
    });
  }
}

class _Geometry {
  _Geometry(DayChart w, this.size) {
    final days = w.points.map((p) => parseDay(p.date)).toList();
    t0 = w.from ?? days.first;
    t1 = w.to ?? days.last;
    if (!t1.isAfter(t0)) t1 = t0.add(const Duration(days: 1));
    final vals = w.points.map((p) => p.value).toList();
    var lo = w.kind == ChartKind.bar ? 0.0 : vals.reduce(math.min);
    var hi = math.max(vals.reduce(math.max), w.goal ?? -double.infinity);
    if (w.kind == ChartKind.line && w.goal != null) lo = math.min(lo, w.goal!);
    ticks = _niceTicks(lo, hi);
    final plotW = size.width - padL - padR;
    final plotH = size.height - padT - padB;
    if (w.kind == ChartKind.bar) {
      final slots = (_daysBetween(t0, t1) / w.stepDays).round() + 1;
      slot = plotW / slots;
      x = (DateTime d) => padL + (_daysBetween(t0, d) / w.stepDays).round() * slot + slot / 2;
    } else {
      final span = t1.difference(t0).inMinutes.toDouble();
      x = (DateTime d) => padL + d.difference(t0).inMinutes / span * plotW;
    }
    y = (double v) => padT + (1 - (v - ticks.first) / (ticks.last - ticks.first)) * plotH;
    xs = [for (final d in days) x(d)];
    ys = [for (final v in vals) y(v)];
  }

  static const padL = 44.0, padR = 12.0, padT = 14.0, padB = 26.0;
  final Size size;
  late DateTime t0, t1;
  late List<double> ticks;
  double slot = 0;
  late double Function(DateTime) x;
  late double Function(double) y;
  late List<double> xs, ys;

  static int _daysBetween(DateTime a, DateTime b) =>
      DateTime.utc(b.year, b.month, b.day).difference(DateTime.utc(a.year, a.month, a.day)).inDays;

  static List<double> _niceTicks(double min, double max) {
    if (min == max) {
      min -= 1;
      max += 1;
    }
    final step0 = (max - min) / 4;
    final mag = math.pow(10, (math.log(step0) / math.ln10).floor()).toDouble();
    final step = [1, 2, 2.5, 5, 10].map((m) => m * mag).firstWhere((s) => s >= step0);
    final lo = (min / step).floor() * step;
    final hi = (max / step).ceil() * step;
    return [for (var v = lo; v <= hi + step / 2; v += step) double.parse(v.toStringAsFixed(6))];
  }
}

class _ChartPainter extends CustomPainter {
  _ChartPainter({
    required this.geo,
    required this.widget,
    required this.selected,
    required this.ink,
    required this.grid,
    required this.card,
    required this.goalColor,
  });

  final _Geometry geo;
  final DayChart widget;
  final int? selected;
  final Color ink, grid, card, goalColor;

  void _text(Canvas c, String s, Offset at, {TextAlign align = TextAlign.left, Color? color, FontWeight? weight}) {
    final tp = TextPainter(
      text: TextSpan(text: s, style: TextStyle(fontSize: 11, color: color ?? ink, fontWeight: weight)),
      textDirection: TextDirection.ltr,
    )..layout();
    final dx = switch (align) {
      TextAlign.right || TextAlign.end => at.dx - tp.width,
      TextAlign.center => at.dx - tp.width / 2,
      _ => at.dx,
    };
    tp.paint(c, Offset(dx, at.dy - tp.height / 2));
  }

  @override
  void paint(Canvas canvas, Size size) {
    const l = _Geometry.padL, r = _Geometry.padR;
    final g = geo;
    final gridPaint = Paint()
      ..color = grid
      ..strokeWidth = 1;
    for (final t in g.ticks) {
      final yy = g.y(t);
      canvas.drawLine(Offset(l, yy), Offset(size.width - r, yy), gridPaint);
      _text(canvas, widget.yLabel(t), Offset(l - 8, yy), align: TextAlign.right);
    }
    // x labels: first, middle, last
    final span = g.t1.difference(g.t0);
    for (var i = 0; i < 3; i++) {
      final d = g.t0.add(span * (i / 2));
      final key = dayKey(d);
      final align = i == 0 ? TextAlign.left : (i == 2 ? TextAlign.right : TextAlign.center);
      final xx = i == 0 ? l : (i == 2 ? size.width - r : g.x(d));
      _text(canvas, fmtDayShort(key), Offset(xx, size.height - 8), align: align);
    }

    final pts = widget.points;
    if (widget.kind == ChartKind.line) {
      final path = Path();
      for (var i = 0; i < pts.length; i++) {
        final o = Offset(g.xs[i], g.ys[i]);
        i == 0 ? path.moveTo(o.dx, o.dy) : path.lineTo(o.dx, o.dy);
      }
      final base = size.height - _Geometry.padB;
      final area = Path.from(path)
        ..lineTo(g.xs.last, base)
        ..lineTo(g.xs.first, base)
        ..close();
      canvas.drawPath(area, Paint()..color = widget.color.withValues(alpha: 0.10));
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..strokeJoin = StrokeJoin.round
          ..strokeCap = StrokeCap.round
          ..color = widget.color,
      );
      final dots = pts.length <= 45;
      for (var i = 0; i < pts.length; i++) {
        final isSel = i == selected;
        final isLast = i == pts.length - 1;
        if (!dots && !isSel && !isLast) continue;
        final rad = isSel ? 6.0 : (isLast ? 5.0 : 4.0);
        canvas.drawCircle(Offset(g.xs[i], g.ys[i]), rad + 2, Paint()..color = card);
        canvas.drawCircle(Offset(g.xs[i], g.ys[i]), rad, Paint()..color = widget.color);
      }
    } else {
      final bw = math.max(1.0, math.min(g.slot - 2, 28.0));
      final base = g.y(0);
      for (var i = 0; i < pts.length; i++) {
        final top = math.min(g.ys[i], base - 1);
        final under = widget.goal != null && pts[i].value < widget.goal!;
        final paint = Paint()
          ..color = widget.color.withValues(alpha: (under && i != selected) ? 0.55 : 1);
        final rad = math.min(4.0, bw / 2);
        canvas.drawRRect(
          RRect.fromRectAndCorners(
            Rect.fromLTRB(g.xs[i] - bw / 2, top, g.xs[i] + bw / 2, base),
            topLeft: Radius.circular(rad),
            topRight: Radius.circular(rad),
          ),
          paint,
        );
      }
    }

    final goal = widget.goal;
    if (goal != null) {
      final gy = g.y(goal);
      final dash = Paint()
        ..color = goalColor
        ..strokeWidth = 1.5;
      for (var xx = l; xx < size.width - r; xx += 9) {
        canvas.drawLine(Offset(xx, gy), Offset(math.min(xx + 5, size.width - r), gy), dash);
      }
      final tp = TextPainter(
        text: TextSpan(text: 'Goal', style: TextStyle(fontSize: 11, color: ink, fontWeight: FontWeight.w600)),
        textDirection: TextDirection.ltr,
      )..layout();
      final box = Rect.fromLTWH(size.width - r - tp.width - 4, gy - tp.height - 3, tp.width + 4, tp.height);
      canvas.drawRect(box, Paint()..color = card);
      tp.paint(canvas, box.topLeft + const Offset(2, 0));
    }

    if (selected != null && selected! < pts.length) {
      final xx = g.xs[selected!];
      final p = Paint()
        ..color = ink.withValues(alpha: 0.6)
        ..strokeWidth = 1;
      for (var yy = _Geometry.padT; yy < size.height - _Geometry.padB; yy += 6) {
        canvas.drawLine(Offset(xx, yy), Offset(xx, yy + 3), p);
      }
    }
  }

  @override
  bool shouldRepaint(_ChartPainter old) => true;
}

/// Small trend line for cards.
class Sparkline extends StatelessWidget {
  const Sparkline({super.key, required this.values, required this.color, this.height = 36});

  final List<double> values;
  final Color color;
  final double height;

  @override
  Widget build(BuildContext context) =>
      SizedBox(height: height, width: double.infinity, child: CustomPaint(painter: _SparkPainter(values, color)));
}

class _SparkPainter extends CustomPainter {
  _SparkPainter(this.values, this.color);
  final List<double> values;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (values.length < 2) return;
    final lo = values.reduce(math.min), hi = values.reduce(math.max);
    final span = (hi - lo) == 0 ? 1 : hi - lo;
    final path = Path();
    for (var i = 0; i < values.length; i++) {
      final x = i / (values.length - 1) * (size.width - 4) + 2;
      final y = size.height - 3 - (values[i] - lo) / span * (size.height - 6);
      i == 0 ? path.moveTo(x, y) : path.lineTo(x, y);
    }
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = color,
    );
  }

  @override
  bool shouldRepaint(_SparkPainter old) => old.values != values || old.color != color;
}
