import 'package:flutter/material.dart';

/// Sagome statiche e accessibili mostrate mentre l'armadio viene caricato.
/// Non animandole, rispettano automaticamente le preferenze di movimento ridotto.
class WardrobeLoadingSkeleton extends StatelessWidget {
  const WardrobeLoadingSkeleton({super.key, this.cardCount = 6});

  final int cardCount;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fill = theme.colorScheme.surfaceContainerHighest;
    final outline = theme.colorScheme.outline.withValues(alpha: 0.35);
    return Semantics(
      label: 'Caricamento armadio',
      liveRegion: true,
      child: ExcludeSemantics(
        child: CustomScrollView(
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 24, 16, 16),
              sliver: SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _SkeletonBlock(width: 120, height: 14, color: fill),
                    const SizedBox(height: 10),
                    _SkeletonBlock(width: 190, height: 28, color: fill),
                    const SizedBox(height: 20),
                    Wrap(
                      spacing: 8,
                      children: [
                        for (final width in [86.0, 68.0, 82.0])
                          _SkeletonBlock(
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
            Expanded(child: _SkeletonBlock(color: fill)),
            Padding(
              padding: const EdgeInsets.all(10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _SkeletonBlock(width: 105, height: 13, color: fill),
                  const SizedBox(height: 8),
                  _SkeletonBlock(width: 68, height: 11, color: fill),
                ],
              ),
            ),
          ],
        ),
      );
}

class _SkeletonBlock extends StatelessWidget {
  const _SkeletonBlock({
    this.width,
    this.height,
    this.radius = 8,
    required this.color,
  });

  final double? width;
  /// null: occupa l'altezza che gli dà il genitore (per esempio dentro Expanded).
  final double? height;
  final double radius;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
        width: width,
        height: height,
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(radius),
        ),
      );
}
