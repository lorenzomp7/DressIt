import 'package:dressit/widgets/loading_skeleton.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'skeleton_list.dart';

const _skeletons = allSkeletons;

Widget _app(Widget child, {bool reduceMotion = false}) => MaterialApp(
      builder: (context, home) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: reduceMotion),
        child: home!,
      ),
      home: Scaffold(body: SingleChildScrollView(child: SizedBox(height: 900, child: child))),
    );

void main() {
  testWidgets('la sagoma dell’armadio è annunciata come caricamento e non usa spinner', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: WardrobeLoadingSkeleton()));

    expect(find.bySemanticsLabel('Caricamento armadio'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.byType(SliverGrid), findsOneWidget);
  });

  for (final (label, skeleton) in _skeletons) {
    testWidgets('$label: etichetta, niente spinner né testo, pulsa', (tester) async {
      await tester.pumpWidget(_app(skeleton));
      await tester.pump();

      expect(find.bySemanticsLabel(label), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.byType(LinearProgressIndicator), findsNothing);
      expect(find.byType(Text), findsNothing);
      expect(tester.binding.hasScheduledFrame, isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets('$label: con «riduci animazioni» resta ferma', (tester) async {
      await tester.pumpWidget(_app(skeleton, reduceMotion: true));
      await tester.pump();

      expect(find.bySemanticsLabel(label), findsOneWidget);
      expect(tester.binding.hasScheduledFrame, isFalse);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('SkeletonPulse riparte se «riduci animazioni» viene tolto', (tester) async {
    await tester.pumpWidget(_app(const SkeletonPulse(child: SkeletonBlock(width: 20, height: 20)), reduceMotion: true));
    await tester.pump();
    expect(tester.binding.hasScheduledFrame, isFalse);

    await tester.pumpWidget(_app(const SkeletonPulse(child: SkeletonBlock(width: 20, height: 20))));
    await tester.pump();
    expect(tester.binding.hasScheduledFrame, isTrue);
  });
}
