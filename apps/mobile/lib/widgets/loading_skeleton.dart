import 'package:flutter/material.dart';

/// Pulsa piano tutto ciò che contiene (opacità 0,55 ↔ 1,0). Con «riduci animazioni» attive resta fermo.
class SkeletonPulse extends StatefulWidget {
  const SkeletonPulse({super.key, required this.child});

  final Widget child;

  @override
  State<SkeletonPulse> createState() => _SkeletonPulseState();
}

class _SkeletonPulseState extends State<SkeletonPulse>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  );
  late final Animation<double> _opacity = Tween<double>(
    begin: 0.55,
    end: 1.0,
  ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeInOut));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.stop();
      _controller.value = 1;
    } else if (!_controller.isAnimating) {
      _controller.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      FadeTransition(opacity: _opacity, child: widget.child);
}

/// Una sagoma di caricamento annunciata una sola volta dallo screen reader, con le forme che pulsano.
class LoadingSkeleton extends StatelessWidget {
  const LoadingSkeleton({super.key, required this.label, required this.child});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) => Semantics(
    label: label,
    liveRegion: true,
    child: ExcludeSemantics(child: SkeletonPulse(child: child)),
  );
}

/// Un blocco grigio della sagoma. Senza [color] usa il colore di riempimento del tema.
class SkeletonBlock extends StatelessWidget {
  const SkeletonBlock({
    super.key,
    this.width,
    this.height,
    this.radius = 8,
    this.circle = false,
    this.color,
  });

  final double? width;

  /// null: occupa l'altezza che gli dà il genitore (per esempio dentro Expanded).
  final double? height;
  final double radius;
  final bool circle;
  final Color? color;

  @override
  Widget build(BuildContext context) => Container(
    width: width,
    height: height,
    decoration: BoxDecoration(
      color: color ?? Theme.of(context).colorScheme.surfaceContainerHighest,
      shape: circle ? BoxShape.circle : BoxShape.rectangle,
      borderRadius: circle ? null : BorderRadius.circular(radius),
    ),
  );
}

/// Sagoma dell'armadio: la scheda ha la stessa forma di quelle vere.
class WardrobeLoadingSkeleton extends StatelessWidget {
  const WardrobeLoadingSkeleton({super.key, this.cardCount = 6});

  final int cardCount;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fill = theme.colorScheme.surfaceContainerHighest;
    final outline = theme.colorScheme.outline.withValues(alpha: 0.35);
    return LoadingSkeleton(
      label: 'Caricamento armadio',
      child: CustomScrollView(
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 24, 16, 16),
            sliver: SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SkeletonBlock(width: 120, height: 14, color: fill),
                  const SizedBox(height: 10),
                  SkeletonBlock(width: 190, height: 28, color: fill),
                  const SizedBox(height: 20),
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final width in [86.0, 68.0, 82.0])
                        SkeletonBlock(
                          width: width,
                          height: 34,
                          radius: 20,
                          color: fill,
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.all(16),
            sliver: SliverGrid(
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 220,
                mainAxisSpacing: 12,
                crossAxisSpacing: 12,
                childAspectRatio: 0.62,
              ),
              delegate: SliverChildBuilderDelegate(
                (context, index) => _SkeletonCard(fill: fill, outline: outline),
                childCount: cardCount,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SkeletonCard extends StatelessWidget {
  const _SkeletonCard({required this.fill, required this.outline});

  final Color fill;
  final Color outline;

  @override
  Widget build(BuildContext context) => Card(
    margin: EdgeInsets.zero,
    clipBehavior: Clip.antiAlias,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(12),
      side: BorderSide(color: outline),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(child: SkeletonBlock(color: fill)),
        Padding(
          padding: const EdgeInsets.all(10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SkeletonBlock(width: 105, height: 13, color: fill),
              const SizedBox(height: 8),
              SkeletonBlock(width: 68, height: 11, color: fill),
            ],
          ),
        ),
      ],
    ),
  );
}

const _noScroll = NeverScrollableScrollPhysics();

/// Una riga della sagoma: un quadrato (la foto) e due linee di testo.
class _SkeletonRow extends StatelessWidget {
  const _SkeletonRow({required this.size});

  final double size;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(
      children: [
        SkeletonBlock(width: size, height: size),
        const SizedBox(width: 16),
        const Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SkeletonBlock(width: 150, height: 14),
              SizedBox(height: 8),
              SkeletonBlock(width: 90, height: 11),
            ],
          ),
        ),
      ],
    ),
  );
}

/// Sagoma delle statistiche: tre sezioni con titolo, barra e tre righe.
class StatsLoadingSkeleton extends StatelessWidget {
  const StatsLoadingSkeleton({super.key});

  @override
  Widget build(BuildContext context) => LoadingSkeleton(
    label: 'Caricamento statistiche',
    child: ListView(
      physics: _noScroll,
      padding: const EdgeInsets.all(16),
      children: [
        for (var i = 0; i < 3; i++) ...[
          const SkeletonBlock(width: 140, height: 18),
          const SizedBox(height: 12),
          const SkeletonBlock(height: 8, radius: 4),
          const SizedBox(height: 12),
          for (var j = 0; j < 3; j++) ...[
            const SkeletonBlock(height: 14),
            const SizedBox(height: 10),
          ],
          const SizedBox(height: 14),
        ],
      ],
    ),
  );
}

/// Sagoma di «Oggi ho indossato»: sei righe con foto quadrata e due linee.
class WornTodayLoadingSkeleton extends StatelessWidget {
  const WornTodayLoadingSkeleton({super.key});

  @override
  Widget build(BuildContext context) => LoadingSkeleton(
    label: 'Caricamento capi',
    child: ListView(
      physics: _noScroll,
      padding: const EdgeInsets.all(16),
      children: [for (var i = 0; i < 6; i++) const _SkeletonRow(size: 48)],
    ),
  );
}

/// Sagoma della lista dei desideri: quattro righe con un quadrato e due linee.
class WishlistLoadingSkeleton extends StatelessWidget {
  const WishlistLoadingSkeleton({super.key});

  @override
  Widget build(BuildContext context) => LoadingSkeleton(
    label: 'Caricamento lista dei desideri',
    child: ListView(
      physics: _noScroll,
      padding: const EdgeInsets.all(16),
      children: [for (var i = 0; i < 4; i++) const _SkeletonRow(size: 48)],
    ),
  );
}

/// Sagoma della scheda del capo: foto, due linee e quattro campi.
class ItemLoadingSkeleton extends StatelessWidget {
  const ItemLoadingSkeleton({super.key});

  @override
  Widget build(BuildContext context) => LoadingSkeleton(
    label: 'Caricamento capo',
    child: ListView(
      physics: _noScroll,
      padding: const EdgeInsets.all(16),
      children: [
        SkeletonBlock(
          height: MediaQuery.sizeOf(context).height * 0.45,
          radius: 16,
        ),
        const SizedBox(height: 12),
        const SkeletonBlock(width: 220, height: 14),
        const SizedBox(height: 8),
        const SkeletonBlock(width: 140, height: 14),
        const SizedBox(height: 16),
        for (var i = 0; i < 4; i++) ...[
          const SkeletonBlock(height: 48),
          const SizedBox(height: 12),
        ],
      ],
    ),
  );
}

/// Sagoma della settimana: sette schede con giorno, titolo e pillola.
class WeekPlanLoadingSkeleton extends StatelessWidget {
  const WeekPlanLoadingSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    final outline = Theme.of(
      context,
    ).colorScheme.outline.withValues(alpha: 0.35);
    return LoadingSkeleton(
      label: 'Caricamento settimana',
      child: ListView(
        physics: _noScroll,
        padding: const EdgeInsets.all(16),
        children: [
          for (var i = 0; i < 7; i++)
            Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                border: Border.all(color: outline),
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SkeletonBlock(width: 80, height: 12),
                  SizedBox(height: 8),
                  SkeletonBlock(width: 180, height: 16),
                  SizedBox(height: 10),
                  SkeletonBlock(width: 96, height: 28, radius: 14),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Sagoma dell'elenco dei look: quattro schede con icona tonda e due linee. Non scorre: sta già in una lista.
class LooksLoadingSkeleton extends StatelessWidget {
  const LooksLoadingSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    final outline = Theme.of(
      context,
    ).colorScheme.outline.withValues(alpha: 0.35);
    return LoadingSkeleton(
      label: 'Caricamento dei look',
      child: Column(
        children: [
          for (var i = 0; i < 4; i++)
            Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                border: Border.all(color: outline),
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Row(
                children: [
                  SkeletonBlock(width: 40, height: 40, circle: true),
                  SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SkeletonBlock(width: 160, height: 14),
                        SizedBox(height: 8),
                        SkeletonBlock(width: 100, height: 11),
                      ],
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Sagoma di un look: una linea, tre righe con foto 72×72 e due linee.
class LookLoadingSkeleton extends StatelessWidget {
  const LookLoadingSkeleton({super.key});

  @override
  Widget build(BuildContext context) => LoadingSkeleton(
    label: 'Caricamento del look',
    child: ListView(
      physics: _noScroll,
      padding: const EdgeInsets.all(16),
      children: [
        const SkeletonBlock(width: 160, height: 14),
        const SizedBox(height: 12),
        for (var i = 0; i < 3; i++) const _SkeletonRow(size: 72),
        const SizedBox(height: 12),
        const SkeletonBlock(width: 200, height: 14),
        const SizedBox(height: 8),
        const SkeletonBlock(width: 130, height: 14),
      ],
    ),
  );
}

/// Sagoma della proposta dello stylist: titolo, riga del meteo usato, tre capi e il pulsante.
/// Non scorre: sta già in una lista.
class StylistProposalSkeleton extends StatelessWidget {
  const StylistProposalSkeleton({super.key});

  @override
  Widget build(BuildContext context) => const LoadingSkeleton(
    label: 'Caricamento proposta',
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SkeletonBlock(width: 180, height: 20),
        SizedBox(height: 10),
        SkeletonBlock(width: 140, height: 12),
        SizedBox(height: 12),
        _SkeletonRow(size: 72),
        _SkeletonRow(size: 72),
        _SkeletonRow(size: 72),
        SizedBox(height: 12),
        SkeletonBlock(height: 48, radius: 24),
      ],
    ),
  );
}
