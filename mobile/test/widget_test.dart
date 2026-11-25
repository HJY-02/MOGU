import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mogu/api.dart';
import 'package:mogu/game_screen.dart';

void main() {
  testWidgets('practice resolves a round without authentication', (
    tester,
  ) async {
    await tester.pumpWidget(MaterialApp(home: GameScreen(Api(), 'PRACTICE')));
    await tester.tap(find.text('가위'));
    await tester.pumpAndSettle();
    expect(find.text('다음 라운드'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, '다음 라운드'), findsOneWidget);
  });
}
