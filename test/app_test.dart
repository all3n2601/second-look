import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:second_look/app.dart';

void main() {
  testWidgets('app shows Scan and Impact tabs', (tester) async {
    await tester.pumpWidget(const ProviderScope(child: SecondLookApp()));
    await tester.pumpAndSettle();
    expect(find.text('Scan'), findsWidgets);
    expect(find.text('Impact'), findsOneWidget);
  });
}
