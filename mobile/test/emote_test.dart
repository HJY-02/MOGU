import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mogu/api.dart';
import 'package:mogu/design.dart';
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
  bool saveFails = false;

  /// While set, that kind of request is answered only once it completes, with the state from when it was sent.
  Completer<void>? emoteGate, pollGate;
  EmoteApi(this.state) : super((_) => null);

  @override
  Future<void> setEmotesMuted(bool muted) async {
    await super.setEmotesMuted(muted);
    if (saveFails) throw Exception('storage unavailable');
  }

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
    if (method == 'POST' && path.endsWith('/moves')) {
      state = {
        ...state,
        'round': 2,
        'wins': 1,
        'history': [
          {'mine': 'ROCK', 'theirs': 'SCISSORS', 'result': 1},
        ],
      };
      return state;
    }
    final answer = state;
    final gate = method == 'GET'
        ? pollGate
        : path.endsWith('/emotes')
        ? emoteGate
        : null;
    if (gate != null) await gate.future;
    return answer;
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

/// A reaction bubble on one side of Mogu; the bar's buttons use the same words.
Finder bubble(bool mine, String label) => find.descendant(
  of: find.byKey(Key(mine ? 'emote-mine' : 'emote-theirs')),
  matching: find.text(label),
);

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
    expect(bubble(true, 'ㅋㅋ'), findsOneWidget);
    expect(bubble(true, '나'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    await tester.pump(const Duration(milliseconds: 200));
    expect(bubble(true, 'ㅋㅋ'), findsNothing);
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
      expect(bubble(false, 'GG'), findsNothing);
      api.state = game(
        mode: 'FRIEND',
        emotes: [
          {'seq': 1, 'mine': false, 'emote': 'GG'},
          {'seq': 2, 'mine': false, 'emote': 'WOW'},
        ],
      );
      await tester.pump(const Duration(seconds: 1)); // next poll
      await tester.pump();
      expect(bubble(false, '헉!'), findsOneWidget);
      await unmount(tester);
    },
  );

  testWidgets('both reactions show at once, one on each side of Mogu', (
    tester,
  ) async {
    final api = EmoteApi(game());
    await open(tester, api, 'PVP');
    api.state = game(
      emotes: [
        {'seq': 1, 'mine': true, 'emote': 'NICE'},
        {'seq': 2, 'mine': false, 'emote': 'OOPS'},
      ],
    );
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(milliseconds: 200));
    final mogu = tester.getRect(find.byType(Mogu));
    expect(
      tester.getRect(bubble(true, '굿!')).right,
      lessThanOrEqualTo(mogu.left),
    );
    expect(
      tester.getRect(bubble(false, '아차')).left,
      greaterThanOrEqualTo(mogu.right),
    );
    await unmount(tester);
  });

  testWidgets('muting hides the bar and the opponent, and is remembered', (
    tester,
  ) async {
    final api = EmoteApi(game());
    await open(tester, api, 'PVP');
    await tester.tap(find.byTooltip('리액션 끄기'));
    await tester.pump();
    expect(api.emotesMuted, isTrue);
    expect(find.text('리액션 꺼짐'), findsOneWidget);
    expect(find.text('ㅋㅋ'), findsNothing);
    api.state = game(
      emotes: [
        {'seq': 1, 'mine': false, 'emote': 'LOL'},
      ],
    );
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(bubble(false, 'ㅋㅋ'), findsNothing);
    await tester.tap(find.byTooltip('리액션 켜기'));
    await tester.pump();
    expect(api.emotesMuted, isFalse);
    expect(find.text('ㅋㅋ'), findsOneWidget);
    expect(
      bubble(false, 'ㅋㅋ'),
      findsNothing,
    ); // what arrived while muted stays hidden
    await unmount(tester);
  });

  testWidgets('a mute choice that cannot be saved still applies and says so', (
    tester,
  ) async {
    final api = EmoteApi(game())..saveFails = true;
    await open(tester, api, 'PVP');
    await tester.tap(find.byTooltip('리액션 끄기'));
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.text('리액션 꺼짐'), findsOneWidget);
    expect(find.textContaining('저장하지 못했어요'), findsOneWidget);
    await unmount(tester);
  });

  test('the mute choice is written to the device and restored', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    FlutterSecureStorage.setMockInitialValues({});
    await Api().setEmotesMuted(true);
    final next = Api();
    await next.restore();
    expect(next.emotesMuted, isTrue);
    await next.setEmotesMuted(false);
    final last = Api();
    await last.restore();
    expect(last.emotesMuted, isFalse);
  });

  testWidgets('a late reaction reply does not undo a move made meanwhile', (
    tester,
  ) async {
    final api = EmoteApi(game());
    await open(tester, api, 'PVP');
    api.emoteGate = Completer();
    await tester.tap(find.text('GG'));
    await tester.tap(find.text('바위'));
    await tester.pump();
    expect(find.text('다음 라운드'), findsOneWidget);
    api.emoteGate!.complete();
    await tester.pump();
    expect(find.text('다음 라운드'), findsOneWidget);
    expect(bubble(true, 'GG'), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('a late poll does not undo a move made meanwhile', (
    tester,
  ) async {
    final api = EmoteApi(game());
    await open(tester, api, 'PVP');
    final gate = api.pollGate = Completer();
    await tester.pump(const Duration(seconds: 1)); // a poll is now waiting
    api.pollGate = null;
    await tester.tap(find.text('바위'));
    await tester.pump();
    gate.complete();
    await tester.pump();
    expect(find.text('다음 라운드'), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('a finished match shows no reaction, even a late one', (
    tester,
  ) async {
    final api = EmoteApi(game());
    await open(tester, api, 'PVP');
    api.emoteGate = Completer();
    await tester.tap(find.text('GG'));
    api.state = game(
      status: 'FINISHED',
      emotes: [
        {'seq': 2, 'mine': false, 'emote': 'WOW'},
      ],
    );
    await tester.pump(const Duration(seconds: 1)); // the poll sees the end
    api.emoteGate!.complete();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(bubble(true, 'GG'), findsNothing);
    expect(bubble(false, '헉!'), findsNothing);
    await unmount(tester);
  });

  testWidgets('a muted player starts with the bar off', (tester) async {
    final api = EmoteApi(game())..emotesMuted = true;
    await open(tester, api, 'PVP');
    expect(find.text('리액션 꺼짐'), findsOneWidget);
    expect(find.text('켜기'), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('sending too fast rests the reactions for a moment', (
    tester,
  ) async {
    final api = EmoteApi(game())
      ..failure = const ApiException(429, '리액션을 너무 빨리 보냈어요. 잠시 후 다시 보내주세요.');
    await open(tester, api, 'PVP');
    await tester.tap(find.text('GG'));
    await tester.pump();
    expect(find.text('잠깐 쉬었다 보내요'), findsOneWidget);
    expect(find.text('GG'), findsNothing);
    expect(find.byType(SnackBar), findsNothing);
    expect(find.byTooltip('리액션 끄기'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    expect(find.text('GG'), findsOneWidget);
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

  testWidgets('a 320x568 screen shows the moves and reactions together', (
    tester,
  ) async {
    await open(tester, EmoteApi(game()), 'PVP', size: const Size(320, 568));
    expect(tester.takeException(), isNull);
    // No scrolling: the last line of the game sits above the pinned bar.
    final bar = tester.getRect(find.byTooltip('리액션 끄기'));
    expect(
      tester.getRect(find.text('선택한 패는 바꿀 수 없어요.')).bottom,
      lessThanOrEqualTo(bar.top),
    );
    expect(bar.bottom, lessThanOrEqualTo(568));
    for (final label in emoteLabels) {
      final size = tester.getSize(find.byTooltip('리액션 $label 보내기'));
      expect(size.width, greaterThanOrEqualTo(44));
      expect(size.height, greaterThanOrEqualTo(44));
    }
    await unmount(tester);
  });

  // 360x640 with the system bars taken out, and the smallest supported size.
  for (final size in const [Size(320, 568), Size(360, 568)]) {
    for (final status in const ['PLAYING', 'FINISHED']) {
      testWidgets('a revealed round fits $size without scrolling ($status)', (
        tester,
      ) async {
        final state = game(status: status)
          ..['history'] = [
            {'mine': 'ROCK', 'theirs': 'SCISSORS', 'result': 1},
          ];
        await open(tester, EmoteApi(state), 'PVP', size: size);
        expect(tester.takeException(), isNull);
        expect(find.byType(Scrollable), findsNothing);
        // Both revealed hands are drawn at the same size.
        expect(
          tester.getSize(find.byIcon(Icons.sports_mma_rounded)),
          tester.getSize(find.byIcon(Icons.content_cut_rounded)),
        );
        final last = find.text(status == 'PLAYING' ? '다음 라운드' : '홈으로 돌아가기');
        expect(tester.getRect(last).bottom, lessThanOrEqualTo(size.height));
        if (status == 'PLAYING') {
          expect(
            tester.getRect(last).bottom,
            lessThanOrEqualTo(tester.getRect(find.byTooltip('리액션 끄기')).top),
          );
        }
        await unmount(tester);
      });
    }
  }
}
