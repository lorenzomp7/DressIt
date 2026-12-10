import 'package:dressit/widgets/loading_skeleton.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('la sagoma dell’armadio è annunciata come caricamento e non usa spinner', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: WardrobeLoadingSkeleton()));

    expect(find.bySemanticsLabel('Caricamento armadio'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.byType(SliverGrid), findsOneWidget);
  });
}
