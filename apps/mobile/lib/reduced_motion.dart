import 'package:flutter/material.dart';

/// Cambio pagina che rispetta «riduci animazioni» di Android: con l'impostazione attiva la nuova pagina
/// compare subito, senza dissolvenza né scorrimento; altrimenti usa il passaggio predefinito [inner].
class ReducedMotionPageTransitionsBuilder extends PageTransitionsBuilder {
  const ReducedMotionPageTransitionsBuilder(this.inner);

  final PageTransitionsBuilder inner;

  @override
  DelegatedTransitionBuilder? get delegatedTransition => inner.delegatedTransition;

  @override
  Duration get transitionDuration => inner.transitionDuration;

  @override
  Duration get reverseTransitionDuration => inner.reverseTransitionDuration;

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    return inner.buildTransitions<T>(route, context, animation, secondaryAnimation, child);
  }
}

/// Stile di animazione per fogli dal basso e dialoghi: nessuna animazione se l'utente ha chiesto di
/// ridurle, altrimenti null (cioè l'animazione predefinita).
AnimationStyle? reducedMotionStyle(BuildContext context) =>
    MediaQuery.disableAnimationsOf(context) ? AnimationStyle.noAnimation : null;
