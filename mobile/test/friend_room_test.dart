import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mogu/api.dart';
import 'package:mogu/design.dart';
import 'package:mogu/friend_room_screen.dart';
import 'package:mogu/game_screen.dart';
import 'package:mogu/main.dart';

import 'fake_api.dart';

const room = {'status': 'ROOM', 'code': '042917', 'expiresInMillis': 600000};
const idle = {'status': 'IDLE'};
final playing = {
  'id': 'g1',
  'status': 'PLAYING',
  'mode': 'FRIEND',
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
};

Future<void> open(WidgetTester tester, Api api, {Size? size}) async {
  if (size != null) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }
  await tester.pumpWidget(MaterialApp(home: FriendRoomScreen(api)));
  await tester.pump();
}

Future<void> unmount(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 3));
}

void main() {
  testWidgets(
    'making a room shows the code and the match opens when a friend joins',
    (tester) async {
      var joined = false;
      final api = FakeApi(
        (path) => path == '/rooms'
            ? room
            : joined
            ? playing
            : idle,
      );
      await open(tester, api, size: const Size(360, 756));
      await tester.tap(find.text('방 만들기'));
      await tester.pump();
      expect(find.text('042917'), findsOneWidget);
      expect(find.text('코드 복사'), findsOneWidget);

      joined = true;
      await tester.pump(const Duration(seconds: 1)); // next poll
      await tester.pump();
      await tester.pump(const Duration(seconds: 1)); // route transition
      expect(find.byType(GameScreen), findsOneWidget);
      await unmount(tester);
    },
  );

  testWidgets('the join button needs six digits and shows the server reason', (
    tester,
  ) async {
    final api = FakeApi(
      (path) => path == '/rooms/join'
          ? throw const ApiException(404, '그 코드의 방이 없어요. 코드를 다시 확인해주세요.')
          : idle,
    );
    await open(tester, api, size: const Size(360, 756));
    SolidButton join() =>
        tester.widget<SolidButton>(find.widgetWithText(SolidButton, '들어가기'));
    await tester.enterText(find.byType(TextField), '12a34');
    await tester.pump();
    expect(find.text('1234'), findsOneWidget); // letters are not accepted
    expect(join().onTap, isNull);
    await tester.enterText(find.byType(TextField), '123456');
    await tester.pump();
    await tester.ensureVisible(find.text('들어가기'));
    await tester.tap(find.text('들어가기'));
    await tester.pump();
    expect(
      find.text(keepWords('그 코드의 방이 없어요. 코드를 다시 확인해주세요.')),
      findsOneWidget,
    );
    await unmount(tester);
  });

  testWidgets('a room that closed on the server is explained', (tester) async {
    var stillOpen = true;
    final api = FakeApi((_) => stillOpen ? room : idle);
    await open(tester, api);
    expect(find.text('042917'), findsOneWidget);
    stillOpen = false;
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(find.text(keepWords('방이 닫혔어요. 다시 만들어 주세요.')), findsOneWidget);
    expect(find.text('방 만들기'), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('the room screen fits a small phone with the keyboard open', (
    tester,
  ) async {
    await open(tester, FakeApi((_) => idle), size: const Size(320, 568));
    tester.view.viewInsets = const FakeViewPadding(bottom: 260);
    await tester.pump();
    // The field and the button are reachable by scrolling above the keyboard.
    final page = find.byType(Scrollable).first; // the text field has its own
    await tester.scrollUntilVisible(
      find.byType(TextField),
      120,
      scrollable: page,
    );
    await tester.showKeyboard(find.byType(TextField));
    await tester.scrollUntilVisible(find.text('들어가기'), 80, scrollable: page);
    expect(tester.getBottomLeft(find.text('들어가기')).dy, lessThan(568 - 260));
    await unmount(tester);
  });

  testWidgets('a late status reply does not erase a room made meanwhile', (
    tester,
  ) async {
    final firstStatus = Completer<dynamic>();
    var statusCalls = 0;
    final api = RecordingApi((path, method) {
      if (path == '/rooms' && method == 'POST') return room;
      if (path == '/games/current') {
        return statusCalls++ == 0 ? firstStatus.future : room;
      }
      return idle;
    });
    await open(tester, api, size: const Size(360, 756));
    await tester.tap(find.text('방 만들기'));
    await tester.pump();
    expect(find.text('042917'), findsOneWidget);
    firstStatus.complete(idle); // the reply sent before the room existed
    await tester.pump();
    expect(find.text('042917'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(
      statusCalls,
      greaterThan(1),
      reason: 'still watching for the friend',
    );
    await unmount(tester);
  });

  testWidgets('closing while the room is being made still deletes it', (
    tester,
  ) async {
    final created = Completer<dynamic>();
    final api = RecordingApi((path, method) {
      if (path == '/rooms' && method == 'POST') return created.future;
      return idle;
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => FriendRoomScreen(api)),
            ),
            child: const Text('열기'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('열기'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('방 만들기'));
    await tester.pump();
    await tester.tap(find.byTooltip('나가기'));
    await tester.pump();
    expect(
      api.calls,
      isNot(contains('DELETE /rooms')),
      reason: 'waits for the create',
    );
    created.complete(room);
    await tester.pumpAndSettle();
    expect(api.calls, contains('DELETE /rooms'));
    expect(find.byType(FriendRoomScreen), findsNothing);
  });

  testWidgets('a friend who joins while the room closes is not abandoned', (
    tester,
  ) async {
    final deleted = Completer<dynamic>();
    final lateStatus = Completer<dynamic>();
    var statusCalls = 0;
    var joined = false;
    final api = RecordingApi((path, method) {
      if (path == '/rooms' && method == 'DELETE') return deleted.future;
      if (path == '/games/g1') return playing;
      if (path == '/games/current') {
        statusCalls++;
        if (joined) return playing;
        return statusCalls == 2 ? lateStatus.future : room;
      }
      return room;
    });
    await open(tester, api, size: const Size(360, 756));
    expect(find.text('042917'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1)); // a poll is now in flight
    await tester.tap(find.byTooltip('나가기'));
    await tester.pump();
    joined = true;
    lateStatus.complete(playing); // the poll answers during the close
    await tester.pump();
    expect(find.byType(GameScreen), findsNothing, reason: 'close decides');
    deleted.complete(null);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(GameScreen), findsOneWidget);
    await unmount(tester);
  });

  testWidgets(
    'a join that worked on the server but lost its reply still opens the match',
    (tester) async {
      var joinedOnServer = false;
      final api = RecordingApi((path, method) {
        if (path == '/rooms/join') {
          joinedOnServer = true;
          throw Exception('연결이 끊겼어요.');
        }
        if (path == '/games/g1') return playing;
        if (path == '/games/current') return joinedOnServer ? playing : idle;
        return idle;
      });
      await open(tester, api, size: const Size(360, 756));
      await tester.enterText(find.byType(TextField), '042917');
      await tester.pump();
      await tester.ensureVisible(find.text('들어가기'));
      await tester.tap(find.text('들어가기'));
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(seconds: 1)); // route transition
      expect(find.byType(GameScreen), findsOneWidget);
      expect(api.calls, contains('GET /games/g1'));
      await unmount(tester);
    },
  );

  testWidgets(
    'a friend match that ends before the game screen loads shows its result',
    (tester) async {
      final finished = {
        ...playing,
        'status': 'FINISHED',
        'won': true,
        'endReason': 'LEFT',
        'remainingMillis': 0,
      };
      var started = false;
      final api = RecordingApi((path, method) {
        if (path == '/games/g1') return finished; // the friend already left
        if (path == '/games/current') return started ? idle : playing;
        return idle;
      });
      await open(tester, api, size: const Size(360, 756));
      started = true;
      await tester.pump();
      await tester.pump(const Duration(seconds: 1)); // route transition
      await tester.pump();
      expect(
        find.byType(GameScreen),
        findsOneWidget,
        reason: 'not closed as gone',
      );
      expect(find.text('이미 끝난 대결이에요.'), findsNothing);
      expect(api.calls, contains('GET /games/g1'));
      await unmount(tester);
    },
  );

  testWidgets(
    'a match the host never saw running still opens with its result',
    (tester) async {
      final finished = {
        ...playing,
        'status': 'FINISHED',
        'won': true,
        'endReason': 'LEFT',
        'remainingMillis': 0,
      };
      var handedOver = false;
      final api = RecordingApi((path, method) {
        if (path == '/games/g1') return finished;
        if (path == '/games/current') {
          if (!handedOver) return room;
          return finished; // the friend joined and left between two polls
        }
        return idle;
      });
      await open(tester, api, size: const Size(360, 756));
      expect(find.text('042917'), findsOneWidget);
      handedOver = true;
      await tester.pump(const Duration(seconds: 1)); // next poll
      await tester.pump();
      await tester.pump(const Duration(seconds: 1)); // route transition
      expect(find.byType(GameScreen), findsOneWidget);
      expect(find.text(keepWords('방이 닫혔어요. 다시 만들어 주세요.')), findsNothing);
      await unmount(tester);
    },
  );

  testWidgets('move buttons can be pressed with a screen reader', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    var taps = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ChunkyButton(
            color: Colors.red,
            semanticLabel: '바위',
            onTap: () => taps++,
            child: const Text('바위'),
          ),
        ),
      ),
    );
    expect(
      tester.getSemantics(find.byType(ChunkyButton)),
      isSemantics(label: '바위', isButton: true, hasTapAction: true),
    );
    tester.semantics.tap(find.semantics.byLabel('바위'));
    expect(taps, 1);
    semantics.dispose();
  });

  testWidgets('resuming a friend match that ends meanwhile shows its result', (
    tester,
  ) async {
    final finished = {
      ...playing,
      'status': 'FINISHED',
      'won': true,
      'endReason': 'LEFT',
      'remainingMillis': 0,
    };
    var over = false;
    final api = RecordingApi((path, method) {
      if (path == '/games/g1') return finished;
      if (path == '/games/current') return over ? idle : playing;
      return idle;
    });
    await tester.pumpWidget(MaterialApp(home: HomeShell(api)));
    await tester.pump();
    await tester.pump();
    expect(find.text('진행 중인 친구 대전이 있어요'), findsOneWidget);
    over = true; // the friend leaves before the banner is tapped
    await tester.tap(find.text('진행 중인 친구 대전이 있어요'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1)); // route transition
    await tester.pump();
    expect(find.byType(GameScreen), findsOneWidget);
    expect(find.text('이미 끝난 대결이에요.'), findsNothing);
    expect(api.calls, contains('GET /games/g1'));
    await unmount(tester);
  });

  testWidgets('a room that could not be closed stays watched', (tester) async {
    var joined = false;
    final api = RecordingApi((path, method) {
      if (path == '/rooms' && method == 'DELETE') {
        throw Exception('연결이 끊겼어요.');
      }
      if (path == '/games/g1') return playing;
      if (path == '/games/current') return joined ? playing : room;
      return room;
    });
    await open(tester, api, size: const Size(360, 756));
    expect(find.text('042917'), findsOneWidget);
    await tester.tap(find.byTooltip('나가기'));
    await tester.pump();
    await tester.pump();
    expect(
      find.byType(FriendRoomScreen),
      findsOneWidget,
      reason: 'room may be open',
    );
    expect(
      find.text(keepWords('방을 닫지 못했어요. 연결을 확인하고 다시 닫아 주세요.')),
      findsOneWidget,
    );
    joined = true; // a friend joins the room that is still open
    await tester.pump(const Duration(seconds: 1)); // next poll
    await tester.pump();
    await tester.pump(const Duration(seconds: 1)); // route transition
    expect(find.byType(GameScreen), findsOneWidget);
    await unmount(tester);
  });

  testWidgets(
    'a room from an earlier visit is not abandoned when nothing loads',
    (tester) async {
      var online = false;
      final api = RecordingApi((path, method) {
        if (!online) throw Exception('연결이 끊겼어요.');
        if (path == '/games/current') return room;
        return room;
      });
      await open(tester, api, size: const Size(360, 756));
      await tester.tap(find.byTooltip('나가기'));
      await tester.pump();
      await tester.pump();
      expect(find.byType(FriendRoomScreen), findsOneWidget);
      online = true; // the connection returns and shows the old room
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(find.text('042917'), findsOneWidget);
      await unmount(tester);
    },
  );

  testWidgets('a failed first status check keeps retrying', (tester) async {
    var online = false;
    final api = RecordingApi((path, method) {
      if (!online) throw Exception('연결이 끊겼어요.');
      if (path == '/games/g1') return playing;
      return playing; // a friend joined the room from an earlier visit
    });
    await open(tester, api, size: const Size(360, 756));
    expect(find.text(keepWords('연결이 끊겼어요.')), findsOneWidget);
    online = true;
    await tester.pump(const Duration(seconds: 1)); // retry without any tap
    await tester.pump();
    await tester.pump(const Duration(seconds: 1)); // route transition
    expect(find.byType(GameScreen), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('home opens the friend room screen', (tester) async {
    await tester.pumpWidget(MaterialApp(home: HomeShell(FakeApi((_) => idle))));
    await tester.pump();
    await tester.ensureVisible(find.text('친구랑 대결하기'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('친구랑 대결하기'));
    await tester.pumpAndSettle();
    expect(find.byType(FriendRoomScreen), findsOneWidget);
  });
}

/// Like FakeApi, but the answer sees the method and every call is recorded.
class RecordingApi extends Api {
  final dynamic Function(String path, String method) answer;
  final calls = <String>[];
  RecordingApi(this.answer) {
    token = 'test-token';
  }
  @override
  Future<dynamic> call(
    String path, {
    String method = 'GET',
    Object? data,
  }) async {
    calls.add('$method $path');
    return answer(path, method);
  }
}
