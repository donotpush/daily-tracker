import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../state.dart';

class Palette {
  static const fastSeed = Color(0xFFF2600C);

  static bool _dark(BuildContext c) => Theme.of(c).brightness == Brightness.dark;
  static Color fast(BuildContext c) => _dark(c) ? const Color(0xFFFF7A2E) : const Color(0xFFF2600C);
  static Color fastSoft(BuildContext c) => _dark(c) ? const Color(0xFF3A2316) : const Color(0xFFFDE7DA);
  static Color weight(BuildContext c) => _dark(c) ? const Color(0xFF9D94FF) : const Color(0xFF5A4FCF);
  static Color weightSoft(BuildContext c) => _dark(c) ? const Color(0xFF26233F) : const Color(0xFFE9E7FB);
  static Color steps(BuildContext c) => _dark(c) ? const Color(0xFF2FC4B2) : const Color(0xFF0B8F80);
  static Color stepsSoft(BuildContext c) => _dark(c) ? const Color(0xFF13302D) : const Color(0xFFDCF2EF);
  static Color muted(BuildContext c) => _dark(c) ? const Color(0xFF9AA0A8) : const Color(0xFF6B6F76);
  static Color line(BuildContext c) => _dark(c) ? const Color(0xFF262A31) : const Color(0xFFE7E6E1);
  static Color card(BuildContext c) => _dark(c) ? const Color(0xFF171A1F) : Colors.white;
}

class AppScope extends InheritedNotifier<AppState> {
  const AppScope({super.key, required AppState state, required super.child}) : super(notifier: state);

  static AppState of(BuildContext context, {bool listen = true}) {
    final scope = listen
        ? context.dependOnInheritedWidgetOfExactType<AppScope>()
        : context.getInheritedWidgetOfExactType<AppScope>();
    return scope!.notifier!;
  }
}

/// Rebuilds its child every second (for running timers).
class Ticker1s extends StatefulWidget {
  const Ticker1s({super.key, required this.builder});

  final WidgetBuilder builder;

  @override
  State<Ticker1s> createState() => _Ticker1sState();
}

class _Ticker1sState extends State<Ticker1s> {
  Timer? _t;

  @override
  void initState() {
    super.initState();
    _t = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context);
}

class PageHeader extends StatelessWidget {
  const PageHeader({super.key, required this.title, this.eyebrow, this.trailing});

  final String title;
  final String? eyebrow;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 12, 4, 16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (eyebrow != null)
                  Text(eyebrow!, style: TextStyle(color: Palette.muted(context), fontSize: 15, fontWeight: FontWeight.w500)),
                Text(title, style: const TextStyle(fontSize: 34, fontWeight: FontWeight.w800, height: 1.1, letterSpacing: -0.6)),
              ],
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

class SectionHeader extends StatelessWidget {
  const SectionHeader({super.key, required this.title, this.action, this.onAction});

  final String title;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 24, 0, 6),
      child: Row(
        children: [
          Expanded(child: Text(title, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700))),
          if (action != null) TextButton(onPressed: onAction, child: Text(action!)),
        ],
      ),
    );
  }
}

class Stat extends StatelessWidget {
  const Stat(this.value, this.label, {super.key});

  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(value, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700, fontFeatures: [FontFeature.tabularFigures()])),
        ),
        Text(label, style: TextStyle(fontSize: 13, color: Palette.muted(context))),
      ],
    );
  }
}

class StatRow extends StatelessWidget {
  const StatRow(this.stats, {super.key});

  final List<Stat> stats;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [for (final s in stats) Expanded(child: s)],
    );
  }
}

/// Progress ring used by the fasting views.
class RingPainter extends CustomPainter {
  RingPainter({required this.progress, required this.color, required this.track, this.stroke = 20, this.knob = false, this.knobFill});

  final double progress; // 0..1
  final Color color;
  final Color track;
  final double stroke;
  final bool knob;
  final Color? knobFill;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = (math.min(size.width, size.height) - stroke) / 2;
    final base = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..color = track;
    canvas.drawCircle(c, r, base);
    final p = progress.clamp(0.0, 1.0);
    if (p > 0) {
      final arc = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.round
        ..color = color;
      canvas.drawArc(Rect.fromCircle(center: c, radius: r), -math.pi / 2, 2 * math.pi * p, false, arc);
      if (knob) {
        final a = -math.pi / 2 + 2 * math.pi * p;
        final k = c + Offset(math.cos(a) * r, math.sin(a) * r);
        canvas.drawCircle(k, stroke * 0.45, Paint()..color = knobFill ?? Colors.white);
        canvas.drawCircle(k, stroke * 0.45, Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4
          ..color = color);
      }
    }
  }

  @override
  bool shouldRepaint(RingPainter old) =>
      old.progress != progress || old.color != color || old.track != track || old.knob != knob;
}

void toast(BuildContext context, String msg) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(msg), behavior: SnackBarBehavior.floating, duration: const Duration(seconds: 2)));
}

Future<bool> confirm(BuildContext context, String title, String message, String ok) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(ok)),
      ],
    ),
  );
  return r ?? false;
}
