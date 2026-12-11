import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mogu/api.dart';
import 'package:mogu/game_screen.dart';

import 'fake_api.dart';

Map<String, dynamic> game({
  String mode = 'PVP',
  String status = 'PLAYING',
  List<Map<String, dynamic>> emotes = const [],
}) => {
  'id': 'g1',
  'status': status,
  'mode': mode,
  'wins': 0,
  'losses': 0,
  'draws': 0,
  'score': 0,
  'round': 1,
  'submitted': false,
  'history': [],
  'won': false,
  'remainingMillis': 30000,
  'endReason': '',
  'survivalRounds': 0,
  'emotes': emotes,
};

/// Scripted server that also remembers what the screen sent.
class EmoteApi extends FakeApi {
  final List<(String, Object?)> sent = [];
  Map<String, dynamic> state;
  Object? failure;
  EmoteApi(this.state) : super((_) => null);

  @override
  Future<dynamic> call(
    String path, {
    String method = 'GET',
    Object? data,
  }) async {
    if (method == 'POST' && path.endsWith('/emotes')) {
      sent.add((path, data));
      if (failure != null) throw failure!;
      final emotes = [...state['emotes'] as List];
      emotes.add({
        'seq': emotes.length + 1,
        'mine': true,
        'emote': (data as Map)['emote'],
      });
      state = {...state, 'emotes': emotes};
    }
    return state;
  }
}

Future<void> open(
  WidgetTester tester,
  Api api,
  String mode, {
  Size? size,
}) async {
  if (size != null) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }
  await tester.pumpWidget(MaterialApp(home: GameScreen(api, mode)));
  await tester.pump();
  await tester.pump(const Duration(seconds: 3)); // past the match intro
}

Future<void> unmount(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 3));
}

void main() {
  testWidgets('sending a reaction posts its code and shows it as mine', (
    tester,
  ) async {
    final api = EmoteApi(game());
    await open(tester, api, 'PVP');
    await tester.tap(find.text('ㅋㅋ'));
    await tester.pump();
    expect(api.sent.single.$1, '/games/g1/emotes');
    expect(api.sent.single.$2, {'emote': 'LOL'});
    expect(find.text('나 · ㅋㅋ'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    expect(find.text('나 · ㅋㅋ'), findsNothing);
    await unmount(tester);
  });

  testWidgets(
    'a new reaction from the opponent pops up, old ones are not replayed',
    (tester) async {
      final api = EmoteApi(
        game(
          mode: 'FRIEND',
          emotes: [
            {'seq': 1, 'mine': false, 'emote': 'GG'},
          ],
        ),
      );
      await open(tester, api, 'FRIEND');
      expect(find.text('상대 · GG'), findsNothing);
      api.state = game(
        mode: 'FRIEND',
        emotes: [
          {'seq': 1, 'mine': false, 'emote': 'GG'},
          {'seq': 2, 'mine': false, 'emote': 'WOW'},
        ],
      );
      await tester.pump(const Duration(seconds: 1)); // next poll
      await tester.pump();
      expect(find.text('상대 · 헉!'), findsOneWidget);
      await unmount(tester);
    },
  );

  testWidgets('muting hides the bar and the opponent, and is remembered', (
    tester,
  ) async {
    final api = EmoteApi(game());
    await open(tester, api, 'PVP');
    await tester.tap(find.byTooltip('리액션 끄기'));
    await tester.pump();
    expect(api.emotesMuted, isTrue);
    expect(find.text('리액션을 껐어요.'), findsOneWidget);
    expect(find.text('ㅋㅋ'), findsNothing);
    api.state = game(
      emotes: [
        {'seq': 1, 'mine': false, 'emote': 'LOL'},
      ],
    );
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(find.text('상대 · ㅋㅋ'), findsNothing);
    await tester.tap(find.byTooltip('리액션 켜기'));
    await tester.pump();
    expect(api.emotesMuted, isFalse);
    expect(find.text('ㅋㅋ'), findsOneWidget);
    expect(
      find.text('상대 · ㅋㅋ'),
      findsNothing,
    ); // what arrived while muted stays hidden
    await unmount(tester);
  });

  testWidgets('a muted player starts with the bar off', (tester) async {
    final api = EmoteApi(game())..emotesMuted = true;
    await open(tester, api, 'PVP');
    expect(find.text('리액션을 껐어요.'), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('sending too fast shows the server reason', (tester) async {
    final api = EmoteApi(game())
      ..failure = const ApiException(429, '리액션을 너무 빨리 보냈어요. 잠시 후 다시 보내주세요.');
    await open(tester, api, 'PVP');
    await tester.tap(find.text('GG'));
    await tester.pump();
    expect(find.textContaining('너무 빨리'), findsOneWidget);
    expect(find.text('나 · GG'), findsNothing);
    await unmount(tester);
  });

  testWidgets('survival and finished games have no reaction bar', (
    tester,
  ) async {
    await open(tester, EmoteApi(game(mode: 'SURVIVAL')), 'SURVIVAL');
    expect(find.byTooltip('리액션 끄기'), findsNothing);
    await unmount(tester);
    await open(tester, EmoteApi(game(status: 'FINISHED')), 'PVP');
    expect(find.byTooltip('리액션 끄기'), findsNothing);
    await unmount(tester);
  });

  testWidgets('the reaction bar fits a 320x568 screen', (tester) async {
    await open(tester, EmoteApi(game()), 'PVP', size: const Size(320, 568));
    expect(tester.takeException(), isNull);
    await tester.scrollUntilVisible(find.text('GG'), 100);
    expect(find.text('GG'), findsOneWidget);
    await unmount(tester);
  });
}
