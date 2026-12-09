import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mogu/design.dart';
import 'package:mogu/game_screen.dart';
import 'package:mogu/main.dart';
import 'package:mogu/records_screen.dart';
import 'package:mogu/settings_screen.dart';

import 'fake_api.dart';

Map<String, dynamic> pvpRanking({Map<String, dynamic>? me, int myGames = 12}) =>
    {
      'mode': 'PVP',
      'limit': 50,
      'minGames': 10,
      'myGames': myGames,
      'me': me,
      'entries': [
        for (var i = 1; i <= 3; i++)
          {
            'nickname': i == 2 ? '아주아주아주긴닉네임을가진모구친구입니다' : '플레이어$i',
            'games': 20,
            'wins': 15 - i,
            'rate': 75.0 - i,
            'rank': i,
            'mine': false,
          },
      ],
    };

final profile = {
  'games': 4,
  'wins': 3,
  'losses': 1,
  'bestSurvival': {'rounds': 9, 'wins': 1, 'draws': 8, 'score': 10},
  'distribution': {'SCISSORS': 2, 'ROCK': 5, 'PAPER': 3},
};

/// A small phone (iPhone SE 1st gen size) to catch overflowing layouts.
void useSmallScreen(WidgetTester tester) {
  tester.view.physicalSize = const Size(320, 568);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

Future<void> pumpScaffold(WidgetTester tester, Widget body) async {
  await tester.pumpWidget(MaterialApp(home: Scaffold(body: body)));
  await tester.pump();
}

void main() {
  testWidgets('ranking shows my rank and puts the rule above the list', (
    tester,
  ) async {
    final me = {
      'nickname': '테스터',
      'games': 12,
      'wins': 7,
      'rate': 58.3,
      'rank': 72,
      'mine': true,
    };
    await pumpScaffold(
      tester,
      RecordsScreen(FakeApi((_) => pvpRanking(me: me)), ranking: true),
    );
    expect(find.text('내 순위 72위'), findsOneWidget);
    final rule = find.textContaining(keepWords('10경기 이상 참여하면'));
    expect(rule, findsOneWidget);
    expect(
      tester.getTopLeft(rule).dy,
      lessThan(tester.getTopLeft(find.text('플레이어1')).dy),
    );
  });

  testWidgets('ranking tells how many games are left before I am ranked', (
    tester,
  ) async {
    await pumpScaffold(
      tester,
      RecordsScreen(FakeApi((_) => pvpRanking(myGames: 7)), ranking: true),
    );
    expect(find.text('3경기 더 하면 랭킹에 올라요'), findsOneWidget);
  });

  testWidgets('my records show one real best survival game', (tester) async {
    await pumpScaffold(
      tester,
      RecordsScreen(FakeApi((_) => profile), ranking: false),
    );
    expect(find.text('9R · 10점'), findsOneWidget);
  });

  testWidgets('my records show a dash before any survival game', (
    tester,
  ) async {
    await pumpScaffold(
      tester,
      RecordsScreen(
        FakeApi((_) => {...profile, 'bestSurvival': null}),
        ranking: false,
      ),
    );
    expect(find.text('—'), findsOneWidget);
  });

  testWidgets('settings open from my records and offer logout', (tester) async {
    await pumpScaffold(
      tester,
      RecordsScreen(FakeApi((_) => profile), ranking: false),
    );
    await tester.tap(find.byTooltip('설정'));
    await tester.pumpAndSettle();
    expect(find.byType(SettingsScreen), findsOneWidget);
    expect(find.text('로그아웃'), findsOneWidget);
    expect(find.text('mogu.support.app@gmail.com'), findsOneWidget);
  });

  testWidgets('home offers to resume a running survival game', (tester) async {
    final api = FakeApi(
      (_) => {'id': 'g1', 'status': 'PLAYING', 'mode': 'SURVIVAL'},
    );
    await tester.pumpWidget(MaterialApp(home: HomeShell(api)));
    await tester.pump();
    expect(find.text('진행 중인 서바이벌이 있어요'), findsOneWidget);
  });

  testWidgets('home shows no banner when nothing is running', (tester) async {
    await tester.pumpWidget(
      MaterialApp(home: HomeShell(FakeApi((_) => {'status': 'IDLE'}))),
    );
    await tester.pump();
    expect(find.textContaining('진행 중인'), findsNothing);
  });

  testWidgets('a banner reply that arrives after logout is ignored', (
    tester,
  ) async {
    final reply = Completer<dynamic>();
    final api = FakeApi((_) => reply.future);
    await tester.pumpWidget(MaterialApp(home: HomeShell(api)));
    await tester.pump();
    await api.logout();
    reply.complete({'id': 'g1', 'status': 'PLAYING', 'mode': 'PVP'});
    await tester.pump();
    expect(find.textContaining('진행 중인'), findsNothing);
  });

  group('small screen 320x568 has no overflow', () {
    testWidgets('home', (tester) async {
      useSmallScreen(tester);
      await tester.pumpWidget(
        MaterialApp(
          home: HomeShell(
            FakeApi((_) => {'id': 'g1', 'status': 'PLAYING', 'mode': 'PVP'}),
          ),
        ),
      );
      await tester.pump();
    });
    testWidgets('ranking', (tester) async {
      useSmallScreen(tester);
      final me = {
        'nickname': '테스터',
        'games': 1234,
        'wins': 999,
        'rate': 80.9,
        'rank': 1234,
        'mine': true,
      };
      await pumpScaffold(
        tester,
        RecordsScreen(FakeApi((_) => pvpRanking(me: me)), ranking: true),
      );
    });
    testWidgets('my records', (tester) async {
      useSmallScreen(tester);
      await pumpScaffold(
        tester,
        RecordsScreen(FakeApi((_) => profile), ranking: false),
      );
    });
    testWidgets('settings', (tester) async {
      useSmallScreen(tester);
      await tester.pumpWidget(
        MaterialApp(home: SettingsScreen(FakeApi((_) => null))),
      );
    });
    testWidgets('pvp game', (tester) async {
      useSmallScreen(tester);
      final game = {
        'id': 'g1',
        'status': 'PLAYING',
        'mode': 'PVP',
        'wins': 2,
        'losses': 2,
        'draws': 1,
        'score': 5,
        'round': 6,
        'submitted': false,
        'history': [],
        'won': false,
        'remainingMillis': 30000,
        'endReason': '',
        'survivalRounds': 0,
      };
      await tester.pumpWidget(
        MaterialApp(home: GameScreen(FakeApi((_) => game), 'PVP')),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 3));
      expect(find.text('상대'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 2));
    });
  });
}
