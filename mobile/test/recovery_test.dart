import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mogu/api.dart';
import 'package:mogu/game_screen.dart';

/// Answers API calls from a script instead of the network.
class FakeApi extends Api {
  final dynamic Function(String path) answer;
  FakeApi(this.answer) {
    token = 'test-token';
  }
  @override
  Future<dynamic> call(
    String path, {
    String method = 'GET',
    Object? data,
  }) async => answer(path);
}

Map<String, dynamic> game(
  String status, {
  String reason = '',
  bool won = false,
}) => {
  'id': 'g1',
  'status': status,
  'mode': 'PVP',
  'wins': 1,
  'losses': 0,
  'draws': 0,
  'score': 2,
  'round': 2,
  'submitted': false,
  'history': [],
  'won': won,
  'remainingMillis': status == 'PLAYING' ? 30000 : 0,
  'endReason': reason,
  'survivalRounds': 1,
};

Future<void> open(WidgetTester tester, Api api, String mode) async {
  await tester.pumpWidget(MaterialApp(home: GameScreen(api, mode)));
  await tester.pump();
  await tester.pump(const Duration(seconds: 3)); // match intro + one poll
  await tester.pump(); // let the poll's response rebuild the screen
}

Future<void> close(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 2));
}

void main() {
  testWidgets('explains a win after the opponent left', (tester) async {
    await open(
      tester,
      FakeApi((_) => game('FINISHED', reason: 'LEFT', won: true)),
      'PVP',
    );
    expect(find.text('상대방이 나갔어요. 승리로 기록돼요.'), findsOneWidget);
    await close(tester);
  });

  testWidgets('explains a forfeit by timeout', (tester) async {
    await open(
      tester,
      FakeApi((_) => game('FINISHED', reason: 'TIMEOUT')),
      'PVP',
    );
    expect(find.text('시간 안에 내지 않아 기권패로 기록됐어요.'), findsOneWidget);
    await close(tester);
  });

  testWidgets('ends the game with an explanation when the server forgot it', (
    tester,
  ) async {
    await open(
      tester,
      FakeApi(
        (path) => path == '/queue'
            ? game('PLAYING')
            : throw const ApiException(404, 'gone'),
      ),
      'PVP',
    );
    expect(find.text('경기 정보를 찾을 수 없어요'), findsOneWidget);
    // A 404 may also mean a finished, already-saved game was cleaned up, so the note must not claim it was unrecorded.
    expect(find.textContaining('내 기록'), findsOneWidget);
    expect(find.textContaining('기록에 남지 않아요'), findsNothing);
    await close(tester);
  });

  testWidgets('shows the survival countdown from the server time', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: GameScreen(FakeApi((_) => game('PLAYING')), 'SURVIVAL'),
      ),
    );
    await tester.pump();
    expect(find.textContaining(RegExp(r'^(29|30)s$')), findsOneWidget);
    await close(tester);
  });
}
