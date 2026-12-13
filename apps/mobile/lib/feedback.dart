import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show PathMetric;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'storage/settings_repository.dart';

/// Se animazioni di riscontro e vibrazione leggera sono attive («Animazioni e vibrazione» nelle impostazioni).
/// Vive in memoria; il valore si legge dal database all'avvio ([load]) e si salva dalla schermata delle
/// impostazioni. Finché non è letto vale l'impostazione di partenza: acceso.
class FeedbackPrefs extends ChangeNotifier {
  FeedbackPrefs([bool enabled = true]) : _enabled = enabled;

  bool _enabled;
  bool get enabled => _enabled;

  /// Legge la scelta salvata; se non si riesce a leggere resta acceso.
  Future<void> load(SettingsRepository settings) async {
    bool value;
    try {
      value = await settings.feedbackEnabled();
    } catch (_) {
      value = true;
    }
    set(value);
  }

  void set(bool value) {
    if (value == _enabled) return;
    _enabled = value;
    notifyListeners();
  }
}

/// Le preferenze di riscontro per le schermate. Senza questo widget sopra (per esempio in un test che prova
/// una schermata da sola) il riscontro è attivo.
class FeedbackScope extends InheritedNotifier<FeedbackPrefs> {
  const FeedbackScope({super.key, required FeedbackPrefs notifier, required super.child}) : super(notifier: notifier);
}

/// L'interruttore «Animazioni e vibrazione»: true se manca lo [FeedbackScope].
bool feedbackOn(BuildContext context) =>
    context.getInheritedWidgetOfExactType<FeedbackScope>()?.notifier?.enabled ?? true;

/// Le animazioni di riscontro partono solo con l'interruttore acceso e senza «Rimuovi animazioni» di Android.
/// (La vibrazione dipende solo dall'interruttore.)
bool motionOn(BuildContext context) =>
    feedbackOn(context) && !(MediaQuery.maybeOf(context)?.disableAnimations ?? false);

/// Una vibrazione leggera, solo con l'interruttore acceso. Non serve nessun permesso Android.
void lightHaptic(BuildContext context) {
  if (!feedbackOn(context)) return;
  unawaited(HapticFeedback.lightImpact().catchError((Object _) {}));
}

/// Mette sopra a tutto un effetto che si toglie da solo a fine animazione.
void _showEffect(
  BuildContext context, {
  required Key key,
  required Duration duration,
  required CustomPainter Function(Animation<double> progress, ThemeData theme) painter,
  double? size,
}) {
  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  if (overlay == null) return;
  final theme = Theme.of(context);
  late final OverlayEntry entry;
  var released = false;
  // Toglie l'effetto una volta sola: a fine animazione o se la schermata viene chiusa prima.
  void release() {
    if (released) return;
    released = true;
    // remove() è sicuro anche se l'overlay non esiste più; il flag evita la doppia rimozione.
    entry.remove();
    entry.dispose();
  }

  entry = OverlayEntry(
    builder: (_) => _EffectLayer(
      key: key,
      duration: duration,
      size: size,
      painterFor: (progress) => painter(progress, theme),
      onDone: release,
    ),
  );
  overlay.insert(entry);
}

/// Cerchio con una spunta che si traccia e poi sfuma: dopo un salvataggio riuscito. Niente con
/// l'interruttore spento o con le animazioni ridotte.
void showSuccessCheck(BuildContext context) {
  if (!motionOn(context)) return;
  _showEffect(
    context,
    key: const ValueKey('spunta-ok'),
    duration: const Duration(milliseconds: 650),
    size: 96,
    painter: (progress, theme) => _CheckPainter(progress, theme.colorScheme.primary, theme.colorScheme.onPrimary),
  );
}

/// Qualche coriandolo che cade: per il primo capo aggiunto all'armadio. Posizioni e colori sono fissi.
void showFirstItemParty(BuildContext context) {
  if (!motionOn(context)) return;
  _showEffect(
    context,
    key: const ValueKey('festa-primo-capo'),
    duration: const Duration(milliseconds: 1200),
    painter: (progress, theme) => _ConfettiPainter(progress, [
      theme.colorScheme.primary,
      theme.colorScheme.secondary,
      theme.colorScheme.tertiary,
      theme.colorScheme.error,
    ]),
  );
}

class _EffectLayer extends StatefulWidget {
  const _EffectLayer({
    super.key,
    required this.duration,
    required this.painterFor,
    required this.onDone,
    this.size,
  });
  final Duration duration;
  final double? size;
  final CustomPainter Function(Animation<double> progress) painterFor;
  final VoidCallback onDone;

  @override
  State<_EffectLayer> createState() => _EffectLayerState();
}

class _EffectLayerState extends State<_EffectLayer> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(vsync: this, duration: widget.duration);

  @override
  void initState() {
    super.initState();
    _controller.addStatusListener((status) {
      if (status == AnimationStatus.completed) widget.onDone();
    });
    _controller.forward();
  }

  @override
  void dispose() {
    final interrupted = _controller.status != AnimationStatus.completed;
    _controller.dispose();
    super.dispose();
    // Schermata chiusa prima della fine: l'effetto non deve restare nell'overlay (dopo il frame in corso).
    if (interrupted) scheduleMicrotask(widget.onDone);
  }

  @override
  Widget build(BuildContext context) {
    final painter = CustomPaint(painter: widget.painterFor(_controller), size: Size.infinite);
    final size = widget.size;
    return Positioned.fill(
      child: IgnorePointer(
        child: ExcludeSemantics(
          child: size == null
              ? painter
              : Center(child: SizedBox(width: size, height: size, child: painter)),
        ),
      ),
    );
  }
}

class _CheckPainter extends CustomPainter {
  _CheckPainter(this.progress, this.fill, this.mark) : super(repaint: progress);
  final Animation<double> progress;
  final Color fill;
  final Color mark;

  @override
  void paint(Canvas canvas, Size size) {
    final t = progress.value;
    // Compare subito, la spunta si traccia nella prima metà, nell'ultimo terzo tutto sfuma.
    final opacity = t < 0.7 ? 1.0 : (1 - (t - 0.7) / 0.3).clamp(0.0, 1.0);
    final scale = 0.8 + 0.2 * Curves.easeOut.transform((t / 0.3).clamp(0.0, 1.0));
    final c = size.center(Offset.zero);
    canvas.save();
    canvas.translate(c.dx, c.dy);
    canvas.scale(scale);
    canvas.translate(-c.dx, -c.dy);
    canvas.drawCircle(c, size.shortestSide / 2, Paint()..color = fill.withValues(alpha: opacity));
    final w = size.width;
    final h = size.height;
    final check = Path()
      ..moveTo(w * 0.28, h * 0.52)
      ..lineTo(w * 0.44, h * 0.68)
      ..lineTo(w * 0.72, h * 0.36);
    final draw = Curves.easeInOut.transform((t / 0.5).clamp(0.0, 1.0));
    final paint = Paint()
      ..color = mark.withValues(alpha: opacity)
      ..style = PaintingStyle.stroke
      ..strokeWidth = w * 0.08
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    for (final PathMetric metric in check.computeMetrics()) {
      canvas.drawPath(metric.extractPath(0, metric.length * draw), paint);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_CheckPainter old) => old.fill != fill || old.mark != mark;
}

/// Un coriandolo: posizione di partenza (0..1 della larghezza), velocità, ondeggiamento, misura, colore.
typedef _Piece = ({double x, double speed, double sway, double size, int color});

/// ~20 coriandoli con valori fissi (niente casualità: l'effetto è sempre lo stesso).
const List<_Piece> _confetti = [
  (x: 0.05, speed: 0.85, sway: 0.030, size: 9, color: 0),
  (x: 0.12, speed: 1.00, sway: 0.020, size: 7, color: 1),
  (x: 0.18, speed: 0.75, sway: 0.040, size: 10, color: 2),
  (x: 0.24, speed: 0.95, sway: 0.025, size: 8, color: 3),
  (x: 0.30, speed: 0.80, sway: 0.035, size: 9, color: 1),
  (x: 0.36, speed: 1.05, sway: 0.020, size: 7, color: 0),
  (x: 0.41, speed: 0.90, sway: 0.030, size: 10, color: 3),
  (x: 0.47, speed: 0.78, sway: 0.040, size: 8, color: 2),
  (x: 0.52, speed: 1.00, sway: 0.025, size: 9, color: 0),
  (x: 0.57, speed: 0.88, sway: 0.035, size: 7, color: 1),
  (x: 0.62, speed: 0.82, sway: 0.030, size: 10, color: 2),
  (x: 0.67, speed: 1.02, sway: 0.020, size: 8, color: 3),
  (x: 0.72, speed: 0.92, sway: 0.040, size: 9, color: 0),
  (x: 0.77, speed: 0.76, sway: 0.025, size: 7, color: 1),
  (x: 0.82, speed: 0.98, sway: 0.035, size: 10, color: 3),
  (x: 0.87, speed: 0.86, sway: 0.030, size: 8, color: 2),
  (x: 0.91, speed: 1.04, sway: 0.020, size: 9, color: 0),
  (x: 0.95, speed: 0.80, sway: 0.040, size: 7, color: 1),
  (x: 0.09, speed: 0.70, sway: 0.030, size: 8, color: 2),
  (x: 0.50, speed: 0.72, sway: 0.035, size: 10, color: 3),
];

class _ConfettiPainter extends CustomPainter {
  _ConfettiPainter(this.progress, this.colors) : super(repaint: progress);
  final Animation<double> progress;
  final List<Color> colors;

  @override
  void paint(Canvas canvas, Size size) {
    final t = progress.value;
    final opacity = t < 0.75 ? 1.0 : (1 - (t - 0.75) / 0.25).clamp(0.0, 1.0);
    for (var i = 0; i < _confetti.length; i++) {
      final p = _confetti[i];
      final x = size.width * (p.x + p.sway * math.sin(t * 2 * math.pi * 2 + i));
      final y = -20 + (size.height * 0.7 + 20) * t * p.speed;
      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(t * math.pi * (i.isEven ? 3 : -3));
      canvas.drawRect(
        Rect.fromCenter(center: Offset.zero, width: p.size, height: p.size * 0.5),
        Paint()..color = colors[p.color].withValues(alpha: opacity),
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_ConfettiPainter old) => old.colors != colors;
}

/// La stella dei preferiti: quando diventa piena fa un piccolo rimbalzo (scala 1, 1,35, 1). Non si muove al
/// primo disegno, quando si toglie, né con l'interruttore spento o le animazioni ridotte.
class FavouriteStarIcon extends StatefulWidget {
  const FavouriteStarIcon({super.key, required this.on});
  final bool on;

  @override
  State<FavouriteStarIcon> createState() => _FavouriteStarIconState();
}

class _FavouriteStarIconState extends State<FavouriteStarIcon> with SingleTickerProviderStateMixin {
  late final AnimationController _controller =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 300));
  late final Animation<double> _scale = TweenSequence<double>([
    TweenSequenceItem(tween: Tween(begin: 1.0, end: 1.35).chain(CurveTween(curve: Curves.easeOut)), weight: 1),
    TweenSequenceItem(tween: Tween(begin: 1.35, end: 1.0).chain(CurveTween(curve: Curves.easeIn)), weight: 1),
  ]).animate(_controller);

  @override
  void didUpdateWidget(FavouriteStarIcon oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.on && widget.on && motionOn(context)) _controller.forward(from: 0);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      ScaleTransition(scale: _scale, child: Icon(widget.on ? Icons.star : Icons.star_border));
}
