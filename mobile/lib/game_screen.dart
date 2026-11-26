import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import 'api.dart';
import 'design.dart';

class GameScreen extends StatefulWidget {
  final Api api;
  final String mode;
  const GameScreen(this.api, this.mode, {super.key});
  @override
  State<GameScreen> createState() => _GameState();
}

class _GameState extends State<GameScreen> {
  Map<String, dynamic>? game;
  String? id, error;
  bool busy = false, fetching = false;
  bool matchComplete = false;
  int acknowledged = 0;
  Timer? timer, matchTimer;
  DateTime? roundEndsAt;
  WebSocketChannel? socket;
  StreamSubscription? subscription;
  final random = Random();
  List<Map<String, dynamic>> practice = [];
  bool get local => widget.mode == 'PRACTICE';
  bool get ended =>
      game != null && !['PLAYING', 'QUEUED', 'IDLE'].contains(game!['status']);
  List get history => local ? practice : game?['history'] ?? [];
  @override
  void initState() {
    super.initState();
    if (!local) {
      start();
    }
  }

  Future<void> start() async {
    try {
      final result = await widget.api.call(
        widget.mode == 'PVP' ? '/queue' : '/survival',
        method: 'POST',
      );
      if (!mounted) return;
      applyGame(result);
    } catch (e) {
      if (mounted) {
        setState(() => error = e.toString().replaceFirst('Exception: ', ''));
      }
    }
    // Polling is the source of truth; start it before the socket so a hanging socket cannot stall updates.
    if (mounted && timer == null) {
      timer = Timer.periodic(const Duration(seconds: 1), (_) => refresh());
    }
    if (mounted && socket == null) unawaited(connectSocket());
  }

  /// Optional push channel that only speeds up refreshes; failures fall back to polling silently.
  Future<void> connectSocket() async {
    try {
      socket = WebSocketChannel.connect(
        Uri.parse('${Api.base.replaceFirst('http', 'ws')}/events'),
      );
      subscription = socket!.stream.listen(
        (_) => refresh(),
        onError: (_) {},
        onDone: () {},
      );
      await socket!.ready;
      final token = widget.api.token;
      if (token != null) socket!.sink.add(token);
    } catch (_) {}
  }

  void applyGame(dynamic next) {
    final updated = Map<String, dynamic>.from(next);
    final wasPlaying =
        game?['status'] == 'PLAYING' && game?['id'] == updated['id'];
    final showIntro =
        widget.mode == 'PVP' && updated['status'] == 'PLAYING' && !wasPlaying;
    final remaining = updated['remainingMillis'];
    setState(() {
      game = updated;
      id = game!['id'];
      // Count down from the server's remaining time, not its timestamp, so a wrong device clock does not matter.
      roundEndsAt = remaining is num && updated['status'] == 'PLAYING'
          ? DateTime.now().add(Duration(milliseconds: remaining.toInt()))
          : null;
      error = null;
      if (showIntro) matchComplete = true;
    });
    if (showIntro) {
      matchTimer?.cancel();
      matchTimer = Timer(const Duration(seconds: 2), () {
        if (mounted) setState(() => matchComplete = false);
      });
    }
  }

  Future<void> retryConnection() async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      if (id == null) {
        await start();
      } else {
        await refresh();
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> refresh() async {
    if (fetching || ended) return;
    fetching = true;
    try {
      final next = await widget.api.call(
        id == null ? '/games/current' : '/games/$id',
      );
      if (mounted) {
        applyGame(next);
      }
    } catch (e) {
      if (!mounted) return;
      if (e is ApiException && e.status == 404 && id != null) {
        // The server no longer knows this game. A 404 cannot tell a restart (unsaved) from a finished game
        // cleaned up after its retention period (saved), so the note stays neutral and points to the records.
        setState(() {
          game = {...?game, 'status': 'LOST'};
          error = null;
        });
      } else {
        setState(() => error = e.toString().replaceFirst('Exception: ', ''));
      }
    } finally {
      fetching = false;
    }
  }

  Future<void> submit(int choice) async {
    if (busy || ended) return;
    if (local) {
      final other = random.nextInt(3);
      int result = choice == other
          ? 0
          : ((choice - other + 3) % 3 == 1 ? 1 : -1);
      setState(
        () => practice.add({
          'mine': moveCodes[choice],
          'theirs': moveCodes[other],
          'result': result,
        }),
      );
      return;
    }
    setState(() => busy = true);
    try {
      final next = await widget.api.call(
        '/games/$id/moves',
        method: 'POST',
        data: {'round': game!['round'], 'move': moveCodes[choice]},
      );
      if (mounted) applyGame(next);
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  /// Why the game ended, when the headline alone does not explain it.
  String? endNote() {
    final status = game?['status'];
    final reason = game?['endReason'];
    final won = game?['won'] == true;
    if (status == 'LOST') {
      return "서버에서 이 경기 정보를 더 이상 찾을 수 없어요. 끝난 경기라면 결과는 '내 기록'에서 확인할 수 있어요.";
    }
    if (status == 'VOID') return '두 사람 모두 시간 안에 내지 않아 기록에 남지 않아요.';
    if (widget.mode == 'SURVIVAL') {
      return reason == 'TIMEOUT'
          ? '시간 안에 내지 않아 도전이 끝났어요. 직전까지의 기록이 저장돼요.'
          : null;
    }
    if (reason == 'LEFT') {
      return won ? '상대방이 나갔어요. 승리로 기록돼요.' : '경기를 나가 기권패로 기록됐어요.';
    }
    if (reason == 'TIMEOUT') {
      return won ? '상대가 시간 안에 내지 않아 승리했어요.' : '시간 안에 내지 않아 기권패로 기록됐어요.';
    }
    return null;
  }

  Future<void> exitGame() async {
    if (!local && !ended) {
      final queued = widget.mode == 'PVP' && game?['status'] == 'QUEUED';
      final leave = queued
          ? await showCancelMatchSheet()
          : await showLeaveGameSheet();
      if (leave != true) return;
      try {
        if (id != null) {
          await widget.api.call('/games/$id/leave', method: 'POST');
        } else {
          await widget.api.call('/queue', method: 'DELETE');
          final current = await widget.api.call('/games/current');
          if (current['id'] != null) {
            await widget.api.call(
              '/games/${current['id']}/leave',
              method: 'POST',
            );
          }
        }
      } catch (e) {
        if (mounted) showError(context, e);
        return;
      }
    }
    if (mounted) Navigator.pop(context);
  }

  Future<bool?> showCancelMatchSheet() => showModalBottomSheet<bool>(
    context: context,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (context) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 16, 24, 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: const Color(0xFFE1E4E8),
                borderRadius: BorderRadius.circular(4),
              ),
            ),
            const SizedBox(height: 12),
            const Mogu(size: 104, mood: MoguMood.draw),
            const Text(
              '매칭을 그만 찾을까?',
              style: TextStyle(fontSize: 23, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 8),
            const Text(
              '대기열에서 바로 나가요. 전적에는 남지 않아요.',
              textAlign: TextAlign.center,
              style: TextStyle(color: muted),
            ),
            const SizedBox(height: 24),
            SolidButton(
              '매칭 취소하기',
              icon: Icons.close_rounded,
              onTap: () => Navigator.pop(context, true),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('조금 더 기다릴게요'),
            ),
          ],
        ),
      ),
    ),
  );

  Future<bool?> showLeaveGameSheet() => showModalBottomSheet<bool>(
    context: context,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (context) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 16, 24, 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: const Color(0xFFE1E4E8),
                borderRadius: BorderRadius.circular(4),
              ),
            ),
            const SizedBox(height: 12),
            Mogu(
              size: 104,
              mood: widget.mode == 'PVP' ? MoguMood.loss : MoguMood.draw,
            ),
            Text(
              widget.mode == 'PVP' ? '정말 경기를 나갈까?' : '이번 도전을 그만둘까?',
              style: const TextStyle(fontSize: 23, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 8),
            Text(
              widget.mode == 'PVP'
                  ? '지금 나가면 이번 경기는 기권패로 기록돼요.'
                  : '진행 중인 서바이벌 기록은 저장되지 않아요.',
              textAlign: TextAlign.center,
              style: const TextStyle(color: muted),
            ),
            const SizedBox(height: 24),
            SolidButton(
              widget.mode == 'PVP' ? '기권하고 나가기' : '나가기',
              icon: Icons.exit_to_app_rounded,
              onTap: () => Navigator.pop(context, true),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(widget.mode == 'PVP' ? '계속 플레이할게요' : '계속 도전할게요'),
            ),
          ],
        ),
      ),
    ),
  );

  Future<void> retrySurvival() async {
    if (busy) return;
    setState(() => busy = true);
    try {
      final next = await widget.api.call('/survival', method: 'POST');
      if (!mounted) return;
      acknowledged = 0;
      applyGame(next);
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  void dispose() {
    timer?.cancel();
    matchTimer?.cancel();
    subscription?.cancel();
    socket?.sink.close();
    super.dispose();
  }

  Widget hand(String code) {
    final i = moveCodes.indexOf(code);
    return Column(
      children: [
        Icon(moveIcons[i], color: moveColors[i], size: 42),
        const SizedBox(height: 8),
        Text(moveNames[i], style: const TextStyle(fontWeight: FontWeight.w700)),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final result = history.length > acknowledged ? history.last : null;
    final mood = result == null
        ? MoguMood.neutral
        : result['result'] == 1
        ? MoguMood.win
        : result['result'] == 0
        ? MoguMood.draw
        : MoguMood.loss;
    final wins = local
        ? practice.where((r) => r['result'] == 1).length
        : game?['wins'] ?? 0;
    final draws = local
        ? practice.where((r) => r['result'] == 0).length
        : game?['draws'] ?? 0;
    final score = local ? wins * 2 + draws : game?['score'] ?? 0;
    final waiting = !local && (game == null || id == null);
    int? seconds;
    if (!local && roundEndsAt != null && !ended) {
      seconds = roundEndsAt!.difference(DateTime.now()).inSeconds.clamp(0, 30);
    }
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) exitGame();
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            tooltip: '나가기',
            onPressed: exitGame,
            icon: const Icon(Icons.close_rounded),
          ),
          title: Text(
            local
                ? '연습 모드'
                : widget.mode == 'PVP'
                ? '실시간 PVP'
                : '서바이벌',
          ),
          actions: [
            if (seconds != null)
              Padding(
                padding: const EdgeInsets.only(right: 24),
                child: Center(
                  child: Text(
                    '${seconds}s',
                    style: TextStyle(
                      color: seconds < 10 ? fiesta : muted,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),
          ],
        ),
        body: SafeArea(
          child: matchComplete
              ? const _MatchComplete()
              : ListView(
                  padding: const EdgeInsets.all(24),
                  children: [
                    if (error != null)
                      Container(
                        margin: const EdgeInsets.only(bottom: 16),
                        padding: const EdgeInsets.fromLTRB(16, 10, 10, 10),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFFF1EE),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.wifi_off_rounded,
                              color: fiesta,
                              size: 18,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                error!,
                                style: const TextStyle(
                                  color: fiesta,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                            TextButton(
                              onPressed: busy ? null : retryConnection,
                              child: const Text('다시 연결'),
                            ),
                          ],
                        ),
                      ),
                    Center(
                      child: Text(
                        waiting
                            ? '상대를 찾고 있어요'
                            : ended
                            ? '이번 도전 끝!'
                            : widget.mode == 'PVP' && (game?['round'] ?? 1) > 5
                            ? '서든데스'
                            : 'ROUND ${history.length + 1}',
                        style: const TextStyle(
                          color: fiesta,
                          fontWeight: FontWeight.w800,
                          fontSize: 15,
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      waiting
                          ? '모구랑 잠깐 기다려줘'
                          : ended
                          ? (game?['status'] == 'LOST'
                                ? '경기 정보를 찾을 수 없어요'
                                : widget.mode == 'SURVIVAL'
                                ? '${game?['survivalRounds'] ?? 0}라운드 생존 · $score점!'
                                : game?['status'] == 'VOID'
                                ? '이번 경기는 무효예요'
                                : game?['won'] == true
                                ? '이겼다! 잘했어.'
                                : '아쉽다... 한 번 더?')
                          : result != null
                          ? (result['result'] == 0
                                ? '같은 생각이었네!'
                                : result['result'] == 1
                                ? '이번 판은 내 승리!'
                                : '앗, 한 수 배웠다!')
                          : '이번엔 뭘 낼까?',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 27,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    if (ended && endNote() != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                          endNote()!,
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: muted),
                        ),
                      ),
                    Center(child: Mogu(size: 210, mood: mood)),
                    if (waiting) ...[
                      const Center(child: CircularProgressIndicator()),
                      const SizedBox(height: 20),
                      const Text(
                        '두 명이 모이면 바로 시작해요.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: muted),
                      ),
                    ] else ...[
                      Panel(
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceAround,
                          children: [
                            _score(widget.mode == 'PVP' ? '나' : '승리', '$wins'),
                            _score('무승부', '$draws'),
                            _score(
                              local
                                  ? '플레이'
                                  : widget.mode == 'SURVIVAL'
                                  ? '점수'
                                  : '상대',
                              local
                                  ? '${history.length}'
                                  : widget.mode == 'PVP'
                                  ? '${game?['losses'] ?? 0}'
                                  : '$score',
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 24),
                      if (result != null) ...[
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                          children: [
                            hand(result['mine']),
                            const Text(
                              'VS',
                              style: TextStyle(
                                color: muted,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            hand(result['theirs']),
                          ],
                        ),
                        const SizedBox(height: 28),
                      ],
                      if (ended)
                        Column(
                          children: [
                            if (widget.mode == 'SURVIVAL') ...[
                              SolidButton(
                                '다시 도전하기',
                                icon: Icons.replay_rounded,
                                onTap: busy ? null : retrySurvival,
                              ),
                              const SizedBox(height: 12),
                            ],
                            OutlinedButton(
                              onPressed: exitGame,
                              style: OutlinedButton.styleFrom(
                                minimumSize: const Size(double.infinity, 52),
                              ),
                              child: const Text('홈으로 돌아가기'),
                            ),
                          ],
                        )
                      else if (result != null)
                        SolidButton(
                          '다음 라운드',
                          onTap: () =>
                              setState(() => acknowledged = history.length),
                        )
                      else ...[
                        Row(
                          children: List.generate(
                            3,
                            (i) => Expanded(
                              child: Padding(
                                padding: EdgeInsets.only(right: i < 2 ? 10 : 0),
                                child: OutlinedButton(
                                  onPressed: busy || game?['submitted'] == true
                                      ? null
                                      : () => submit(i),
                                  style: OutlinedButton.styleFrom(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 22,
                                    ),
                                    side: BorderSide(
                                      color: moveColors[i].withValues(
                                        alpha: .5,
                                      ),
                                    ),
                                    backgroundColor: moveColors[i].withValues(
                                      alpha: .06,
                                    ),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(16),
                                    ),
                                  ),
                                  child: Column(
                                    children: [
                                      Icon(
                                        moveIcons[i],
                                        size: 32,
                                        color: moveColors[i],
                                      ),
                                      const SizedBox(height: 12),
                                      Text(
                                        moveNames[i],
                                        style: TextStyle(
                                          color: moveColors[i],
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 20),
                        Text(
                          game?['submitted'] == true
                              ? '선택 완료! 상대를 기다리고 있어요.'
                              : local
                              ? '공식 전적에 반영되지 않아요.'
                              : '선택한 패는 바꿀 수 없어요.',
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: muted, fontSize: 13),
                        ),
                      ],
                    ],
                  ],
                ),
        ),
      ),
    );
  }

  Widget _score(String name, String value) => Column(
    children: [
      Text(
        value,
        style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800),
      ),
      const SizedBox(height: 4),
      Text(name, style: const TextStyle(color: muted, fontSize: 12)),
    ],
  );
}

class _MatchComplete extends StatelessWidget {
  const _MatchComplete();

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Mogu(size: 190, mood: MoguMood.win),
          const SizedBox(height: 10),
          Container(
            width: 48,
            height: 48,
            decoration: const BoxDecoration(
              color: fiesta,
              shape: BoxShape.circle,
            ),
            child: const Icon(Icons.check_rounded, color: Colors.white),
          ),
          const SizedBox(height: 16),
          const Text(
            '매칭 완료!',
            style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          const Text('상대와 연결됐어요. 곧 시작할게요.', style: TextStyle(color: muted)),
          const SizedBox(height: 28),
          const SizedBox(
            width: 120,
            child: LinearProgressIndicator(minHeight: 6),
          ),
        ],
      ),
    ),
  );
}
