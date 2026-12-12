import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import 'api.dart';
import 'design.dart';

class GameScreen extends StatefulWidget {
  final Api api;
  final String mode;

  /// The friend match the room screen saw start. Loading it by id still shows its result if it ended meanwhile.
  final String? gameId;
  const GameScreen(this.api, this.mode, {this.gameId, super.key});
  @override
  State<GameScreen> createState() => _GameState();
}

class _GameState extends State<GameScreen> {
  Map<String, dynamic>? game;
  String? id, error;
  bool busy = false, fetching = false;
  bool matchComplete = false;
  int acknowledged = 0;
  int? chosen;
  Timer? timer, matchTimer, mineTimer, theirTimer, restTimer;

  /// Highest reaction already handled; null until the first state arrives, so old reactions are not replayed.
  int? emoteSeen;

  /// The reaction on screen on each side of Mogu.
  ({String code, int seq})? mineEmote, theirEmote;
  bool sendingEmote = false;

  /// Counts requests that change the game, so a poll answered across one is dropped as possibly older.
  int changes = 0;

  /// Set for a moment after the server refuses a reaction for coming too fast.
  bool resting = false;
  DateTime? roundEndsAt;
  WebSocketChannel? socket;
  StreamSubscription? subscription;
  final random = Random();
  List<Map<String, dynamic>> practice = [];
  bool get local => widget.mode == 'PRACTICE';

  /// Two people play each other: random PVP or a friend room. Same rules and screen.
  bool get versus => widget.mode == 'PVP' || widget.mode == 'FRIEND';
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
      // A friend match already exists when this screen opens; it is only loaded, never created here.
      final friend = widget.mode == 'FRIEND';
      final known = friend ? widget.gameId ?? id : null;
      final result = await widget.api.call(
        known != null
            ? '/games/$known'
            : friend
            ? '/games/current'
            : widget.mode == 'PVP'
            ? '/queue'
            : '/survival',
        method: friend ? 'GET' : 'POST',
      );
      if (!mounted) return;
      // Without an id (resuming from home) only a running friend match can be found.
      if (friend && known == null && result['status'] != 'PLAYING') {
        showError(context, Exception('이미 끝난 대결이에요.'));
        Navigator.pop(context);
        return;
      }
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
    final showIntro = versus && updated['status'] == 'PLAYING' && !wasPlaying;
    final remaining = updated['remainingMillis'];
    final newRound =
        updated['id'] != game?['id'] || updated['round'] != game?['round'];
    if (updated['id'] != game?['id']) emoteSeen = null;
    applyEmotes(updated);
    setState(() {
      if (newRound) chosen = null;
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

  /// Shows reactions that are new since the last state.
  void applyEmotes(Map<String, dynamic> updated) {
    final emotes = (updated['emotes'] as List? ?? [])
        .cast<Map>()
        .where((e) => e['seq'] is int && emoteCodes.contains(e['emote']))
        .toList();
    final fresh = emotes
        .where(
          (e) =>
              emoteSeen != null &&
              (e['seq'] as int) > emoteSeen! &&
              (e['mine'] == true || !widget.api.emotesMuted),
        )
        .toList();
    for (final e in emotes) {
      if (emoteSeen == null || (e['seq'] as int) > emoteSeen!) {
        emoteSeen = e['seq'] as int;
      }
    }
    emoteSeen ??= 0;
    for (final mine in [true, false]) {
      final latest = fresh.where((e) => (e['mine'] == true) == mine).lastOrNull;
      if (latest != null) {
        showEmote(mine, latest['emote'], latest['seq'] as int);
      }
    }
  }

  void showEmote(bool mine, String code, int seq) {
    void set(({String code, int seq})? value) {
      if (mine) {
        mineEmote = value;
      } else {
        theirEmote = value;
      }
    }

    (mine ? mineTimer : theirTimer)?.cancel();
    setState(() => set((code: code, seq: seq)));
    // 2.5 seconds on screen, including the fade out.
    final next = Timer(const Duration(milliseconds: 2380), () {
      if (mounted) setState(() => set(null));
    });
    if (mine) {
      mineTimer = next;
    } else {
      theirTimer = next;
    }
  }

  Future<void> sendEmote(String code) async {
    if (sendingEmote || resting || id == null || ended) return;
    setState(() => sendingEmote = true);
    try {
      final next = await widget.api.call(
        '/games/$id/emotes',
        method: 'POST',
        data: {'emote': code},
      );
      // Only the reactions are taken: a move answered meanwhile may be newer than this snapshot.
      if (mounted && next['id'] == game?['id']) {
        applyEmotes(Map<String, dynamic>.from(next));
      }
    } catch (e) {
      if (!mounted) return;
      if (e is ApiException && e.status == 429) {
        // The server does not say when the limit clears, so the bar just rests briefly without a countdown.
        setState(() => resting = true);
        restTimer?.cancel();
        restTimer = Timer(const Duration(seconds: 3), () {
          if (mounted) setState(() => resting = false);
        });
      } else {
        showError(context, e);
      }
    } finally {
      if (mounted) setState(() => sendingEmote = false);
    }
  }

  Future<void> toggleEmotes() async {
    final muted = !widget.api.emotesMuted;
    if (muted) {
      theirTimer?.cancel();
      theirEmote = null;
    }
    setState(() {});
    try {
      await widget.api.setEmotesMuted(muted);
    } catch (_) {
      // The choice still holds until the app closes; only remembering it failed.
      if (mounted) {
        showError(context, '이 기기에 저장하지 못했어요. 앱을 다시 켜면 원래대로 돌아갈 수 있어요.');
      }
    }
    if (mounted) setState(() {});
  }

  /// One side of Mogu kept free for reactions, so a bubble never covers the character or moves the layout.
  Widget emoteSlot(bool mine, double height) {
    // A finished match shows none, however the reaction arrived.
    final emote = ended
        ? null
        : mine
        ? mineEmote
        : theirEmote;
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return Expanded(
      child: SizedBox(
        key: Key(mine ? 'emote-mine' : 'emote-theirs'),
        height: height,
        child: AnimatedSwitcher(
          duration: Duration(milliseconds: reduce ? 0 : 140),
          reverseDuration: Duration(milliseconds: reduce ? 0 : 120),
          switchInCurve: Curves.easeOutCubic,
          transitionBuilder: (child, animation) => FadeTransition(
            opacity: animation,
            child: ScaleTransition(
              scale: Tween(begin: .94, end: 1.0).animate(animation),
              child: child,
            ),
          ),
          child: emote == null
              ? const SizedBox.shrink()
              : Center(
                  key: ValueKey(emote.seq),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: EmoteBubble(
                      emoteLabels[emoteCodes.indexOf(emote.code)],
                      mine: mine,
                    ),
                  ),
                ),
        ),
      ),
    );
  }

  /// Reaction buttons and the mute switch, pinned below the game while a two-player match runs.
  Widget emoteBar() {
    final off = widget.api.emotesMuted;
    final toggle = EmoteKey(
      tooltip: off ? '리액션 켜기' : '리액션 끄기',
      onTap: toggleEmotes,
      child: const ReactionIcon(off: false),
    );
    return Container(
      height: 52,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: paper,
        borderRadius: BorderRadius.circular(18),
      ),
      child: off
          ? Row(
              children: [
                const SizedBox(width: 6),
                const ReactionIcon(off: true),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    '리액션 꺼짐',
                    style: TextStyle(color: muted, fontSize: 14),
                  ),
                ),
                Tooltip(
                  message: '리액션 켜기',
                  child: TextButton(
                    onPressed: toggleEmotes,
                    style: TextButton.styleFrom(
                      minimumSize: const Size(56, 44),
                    ),
                    child: const Text(
                      '켜기',
                      style: TextStyle(
                        color: fiesta,
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ],
            )
          : Row(
              children: [
                if (resting)
                  const Expanded(
                    flex: 5,
                    child: Text(
                      '잠깐 쉬었다 보내요',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: muted, fontSize: 14),
                    ),
                  )
                else
                  for (var i = 0; i < emoteCodes.length; i++)
                    Expanded(
                      child: EmoteKey(
                        tooltip: '리액션 ${emoteLabels[i]} 보내기',
                        onTap: sendingEmote
                            ? null
                            : () => sendEmote(emoteCodes[i]),
                        child: Text(emoteLabels[i]),
                      ),
                    ),
                Expanded(child: toggle),
              ],
            ),
    );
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
    final before = changes;
    try {
      final next = await widget.api.call(
        id == null ? '/games/current' : '/games/$id',
      );
      if (mounted && before == changes) {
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
    setState(() {
      busy = true;
      chosen = choice;
    });
    changes++;
    try {
      final next = await widget.api.call(
        '/games/$id/moves',
        method: 'POST',
        data: {'round': game!['round'], 'move': moveCodes[choice]},
      );
      changes++;
      if (mounted) applyGame(next);
    } catch (e) {
      if (mounted) {
        setState(() => chosen = null);
        showError(context, e);
      }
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
            Mogu(size: 104, mood: versus ? MoguMood.loss : MoguMood.draw),
            Text(
              versus ? '정말 경기를 나갈까?' : '이번 도전을 그만둘까?',
              style: const TextStyle(fontSize: 23, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 8),
            Text(
              keepWords(
                versus
                    ? '지금 나가면 이번 경기는 기권패로 기록돼요.'
                    : '진행 중인 서바이벌 기록은 저장되지 않아요.',
              ),
              textAlign: TextAlign.center,
              style: const TextStyle(color: muted),
            ),
            const SizedBox(height: 24),
            SolidButton(
              versus ? '기권하고 나가기' : '나가기',
              icon: Icons.exit_to_app_rounded,
              onTap: () => Navigator.pop(context, true),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(versus ? '계속 플레이할게요' : '계속 도전할게요'),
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
      changes++;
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
    mineTimer?.cancel();
    theirTimer?.cancel();
    restTimer?.cancel();
    subscription?.cancel();
    socket?.sink.close();
    super.dispose();
  }

  /// One revealed hand; the round winner is filled with its move colour.
  Widget hand(String code, String label, bool winner, {bool tight = false}) {
    final i = moveCodes.indexOf(code);
    final color = moveColors[i];
    return Column(
      children: [
        Text(
          label,
          style: const TextStyle(
            color: muted,
            fontSize: 12,
            fontWeight: FontWeight.w700,
          ),
        ),
        SizedBox(height: tight ? 4 : 8),
        PopIn(
          key: ValueKey('$label-${history.length}'),
          child: Container(
            width: tight ? 56 : 84,
            height: tight ? 56 : 84,
            decoration: BoxDecoration(
              color: winner ? color : color.withValues(alpha: .1),
              shape: BoxShape.circle,
              border: Border.all(color: color, width: 3),
              boxShadow: winner
                  ? [
                      BoxShadow(
                        color: color.withValues(alpha: .35),
                        blurRadius: 16,
                        offset: const Offset(0, 6),
                      ),
                    ]
                  : null,
            ),
            child: Icon(
              moveIcons[i],
              size: tight ? 28 : 40,
              color: winner ? Colors.white : color,
            ),
          ),
        ),
        SizedBox(height: tight ? 4 : 8),
        Text(
          moveNames[i],
          style: TextStyle(fontWeight: FontWeight.w800, color: color),
        ),
      ],
    );
  }

  /// Mogu's face follows the last round, or the final outcome once the game is over.
  MoguMood moodFor(dynamic result) {
    if (ended) {
      final status = game?['status'];
      if (status == 'VOID' || status == 'LOST') return MoguMood.draw;
      if (widget.mode == 'SURVIVAL') return MoguMood.loss;
      return game?['won'] == true ? MoguMood.win : MoguMood.loss;
    }
    if (result == null) return MoguMood.neutral;
    return result['result'] == 1
        ? MoguMood.win
        : result['result'] == 0
        ? MoguMood.draw
        : MoguMood.loss;
  }

  String headline(dynamic result, bool waiting, int score) {
    if (waiting) return '모구랑 잠깐 기다려줘!';
    if (ended) {
      if (game?['status'] == 'LOST') return '경기 정보를 찾을 수 없어요';
      if (widget.mode == 'SURVIVAL') {
        return '${game?['survivalRounds'] ?? 0}라운드 생존 · $score점!';
      }
      if (game?['status'] == 'VOID') return '이번 경기는 무효예요';
      return game?['won'] == true ? '이겼다! 잘했어.' : '아쉽다... 한 번 더?';
    }
    if (result != null) {
      return result['result'] == 0
          ? '같은 생각이었네!'
          : result['result'] == 1
          ? '이번 판은 내 승리!'
          : '앗, 한 수 배웠다!';
    }
    if (game?['submitted'] == true) return '두근두근... 상대는 뭘 낼까?';
    return '이번엔 뭘 낼까?';
  }

  Widget scoreboard(
    int wins,
    int draws,
    int losses,
    int score, {
    bool tight = false,
  }) {
    Widget side(String label, int value, Color color) => Expanded(
      child: Column(
        children: [
          Text(
            '$value',
            style: TextStyle(
              fontSize: tight ? 24 : 32,
              fontWeight: FontWeight.w900,
              color: color,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: const TextStyle(
              color: muted,
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
    final board = versus
        ? Row(
            children: [
              side('나', wins, fiesta),
              Column(
                children: [
                  const Text(
                    'VS',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w900,
                      color: muted,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '무 $draws',
                    style: const TextStyle(color: muted, fontSize: 12),
                  ),
                ],
              ),
              side('상대', losses, ink),
            ],
          )
        : Row(
            children: [
              side('승리', wins, moveColors[1]),
              side('무승부', draws, moveColors[2]),
              side(
                local ? '플레이' : '점수',
                local ? history.length : score,
                fiesta,
              ),
            ],
          );
    return Container(
      padding: EdgeInsets.symmetric(vertical: tight ? 8 : 16, horizontal: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: blushLine, width: 2),
      ),
      child: board,
    );
  }

  @override
  Widget build(BuildContext context) {
    final result = history.length > acknowledged ? history.last : null;
    final mood = moodFor(result);
    final int wins = local
        ? practice.where((r) => r['result'] == 1).length
        : (game?['wins'] ?? 0) as int;
    final int draws = local
        ? practice.where((r) => r['result'] == 0).length
        : (game?['draws'] ?? 0) as int;
    final int losses = local
        ? practice.where((r) => r['result'] == -1).length
        : (game?['losses'] ?? 0) as int;
    final int score = local ? wins * 2 + draws : (game?['score'] ?? 0) as int;
    final waiting = !local && (game == null || id == null);
    final submitted = game?['submitted'] == true;
    final sudden = versus && (game?['round'] ?? 1) > 5;
    int? seconds;
    if (!local && roundEndsAt != null && !ended) {
      seconds = roundEndsAt!.difference(DateTime.now()).inSeconds.clamp(0, 30);
    }
    final note = ended ? endNote() : null;
    final line = headline(result, waiting, score);
    // Short screens shrink Mogu so the move buttons stay visible without scrolling.
    final compact = MediaQuery.sizeOf(context).height < 720;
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
                : widget.mode == 'FRIEND'
                ? '친구 대전'
                : versus
                ? '실시간 PVP'
                : '서바이벌',
          ),
          actions: [
            if (seconds != null)
              Padding(
                padding: const EdgeInsets.only(right: 16),
                child: CountdownRing(
                  key: const Key('countdown'),
                  seconds: seconds,
                ),
              ),
          ],
        ),
        body: SafeArea(
          child: matchComplete
              ? const _MatchComplete()
              : LayoutBuilder(
                  builder: (context, box) {
                    // Short bodies tighten the game; revealed hands and endings need the room sooner.
                    final crowded = result != null || ended;
                    final tight =
                        box.maxHeight <
                        (crowded ? crowdedGameHeight : compactGameHeight);
                    final moguSize = tight
                        ? (crowded ? 72.0 : 104.0)
                        : compact
                        ? 112.0
                        : 165.0;
                    final side = tight ? 16.0 : 20.0;
                    final bar = versus && !ended && !waiting;
                    return Column(
                      children: [
                        Expanded(
                          // The whole game stays on one screen: whatever still does not fit shrinks instead of scrolling.
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.topCenter,
                            child: SizedBox(
                              width: box.maxWidth,
                              child: Padding(
                                padding: EdgeInsets.fromLTRB(
                                  side,
                                  tight ? 4 : 8,
                                  side,
                                  bar ? 8 : 16,
                                ),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    if (error != null)
                                      Container(
                                        margin: const EdgeInsets.only(
                                          bottom: 16,
                                        ),
                                        padding: const EdgeInsets.fromLTRB(
                                          16,
                                          10,
                                          10,
                                          10,
                                        ),
                                        decoration: BoxDecoration(
                                          color: blush,
                                          borderRadius: BorderRadius.circular(
                                            12,
                                          ),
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
                                              onPressed: busy
                                                  ? null
                                                  : retryConnection,
                                              child: const Text('다시 연결'),
                                            ),
                                          ],
                                        ),
                                      ),
                                    Center(
                                      child: RoundChip(
                                        waiting
                                            ? '매칭 중'
                                            : ended
                                            ? '게임 끝!'
                                            : sudden
                                            ? '서든데스'
                                            // While a result is on screen, keep showing the round it belongs to.
                                            : 'ROUND ${result != null ? history.length : history.length + 1}',
                                        hot: sudden && !ended,
                                      ),
                                    ),
                                    SizedBox(
                                      height: tight
                                          ? 6
                                          : compact
                                          ? 8
                                          : 14,
                                    ),
                                    PopIn(
                                      key: ValueKey(line),
                                      child: SpeechBubble(
                                        line,
                                        fontSize: tight
                                            ? 17
                                            : compact
                                            ? 19
                                            : 22,
                                        dense: tight,
                                      ),
                                    ),
                                    Row(
                                      children: [
                                        emoteSlot(true, moguSize),
                                        const SizedBox(width: 8),
                                        PopIn(
                                          key: ValueKey(mood),
                                          child: Mogu(
                                            size: moguSize,
                                            mood: mood,
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        emoteSlot(false, moguSize),
                                      ],
                                    ),
                                    if (note != null)
                                      Padding(
                                        padding: EdgeInsets.only(
                                          bottom: tight ? 8 : 16,
                                        ),
                                        child: Text(
                                          keepWords(note),
                                          textAlign: TextAlign.center,
                                          style: const TextStyle(
                                            color: muted,
                                            height: 1.5,
                                          ),
                                        ),
                                      ),
                                    if (waiting) ...[
                                      const Center(
                                        child: CircularProgressIndicator(),
                                      ),
                                      const SizedBox(height: 20),
                                      const Text(
                                        '두 명이 모이면 바로 시작해요.',
                                        textAlign: TextAlign.center,
                                        style: TextStyle(color: muted),
                                      ),
                                    ] else ...[
                                      scoreboard(
                                        wins,
                                        draws,
                                        losses,
                                        score,
                                        tight: tight,
                                      ),
                                      SizedBox(
                                        height: tight
                                            ? 10
                                            : compact
                                            ? 14
                                            : 20,
                                      ),
                                      if (result != null) ...[
                                        Row(
                                          mainAxisAlignment:
                                              MainAxisAlignment.spaceEvenly,
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            hand(
                                              result['mine'],
                                              '나',
                                              result['result'] == 1,
                                              tight: tight,
                                            ),
                                            Padding(
                                              padding: EdgeInsets.only(
                                                top: tight ? 36 : 52,
                                              ),
                                              child: const Text(
                                                'VS',
                                                style: TextStyle(
                                                  color: muted,
                                                  fontSize: 18,
                                                  fontWeight: FontWeight.w900,
                                                ),
                                              ),
                                            ),
                                            hand(
                                              result['theirs'],
                                              versus ? '상대' : '모구',
                                              result['result'] == -1,
                                              tight: tight,
                                            ),
                                          ],
                                        ),
                                        SizedBox(height: tight ? 8 : 24),
                                      ],
                                      if (ended)
                                        Column(
                                          children: [
                                            if (widget.mode == 'SURVIVAL') ...[
                                              SolidButton(
                                                '다시 도전하기',
                                                icon: Icons.replay_rounded,
                                                onTap: busy
                                                    ? null
                                                    : retrySurvival,
                                              ),
                                              const SizedBox(height: 12),
                                            ],
                                            OutlinedButton(
                                              onPressed: exitGame,
                                              style: OutlinedButton.styleFrom(
                                                minimumSize: const Size(
                                                  double.infinity,
                                                  52,
                                                ),
                                                shape: RoundedRectangleBorder(
                                                  borderRadius:
                                                      BorderRadius.circular(16),
                                                ),
                                              ),
                                              child: const Text('홈으로 돌아가기'),
                                            ),
                                          ],
                                        )
                                      else if (result != null)
                                        SolidButton(
                                          '다음 라운드',
                                          icon: Icons.arrow_forward_rounded,
                                          onTap: () => setState(
                                            () => acknowledged = history.length,
                                          ),
                                        )
                                      else ...[
                                        Row(
                                          children: List.generate(
                                            3,
                                            (i) => Expanded(
                                              child: Padding(
                                                padding: EdgeInsets.only(
                                                  right: i < 2 ? 10 : 0,
                                                ),
                                                child: ChunkyButton(
                                                  color: moveColors[i],
                                                  verticalPadding: tight
                                                      ? 12
                                                      : 20,
                                                  semanticLabel: moveNames[i],
                                                  selected:
                                                      submitted && chosen == i,
                                                  onTap: busy || submitted
                                                      ? null
                                                      : () => submit(i),
                                                  child: Column(
                                                    mainAxisSize:
                                                        MainAxisSize.min,
                                                    children: [
                                                      Icon(
                                                        moveIcons[i],
                                                        size: tight ? 28 : 34,
                                                      ),
                                                      SizedBox(
                                                        height: tight ? 6 : 10,
                                                      ),
                                                      Text(
                                                        moveNames[i],
                                                        style: const TextStyle(
                                                          fontWeight:
                                                              FontWeight.w900,
                                                          fontSize: 16,
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                        SizedBox(height: tight ? 10 : 18),
                                        Text(
                                          submitted
                                              ? '선택 완료! 상대를 기다리고 있어요.'
                                              : local
                                              ? '공식 전적에 반영되지 않아요.'
                                              : '선택한 패는 바꿀 수 없어요.',
                                          textAlign: TextAlign.center,
                                          style: const TextStyle(
                                            color: muted,
                                            fontSize: 13,
                                          ),
                                        ),
                                      ],
                                    ],
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                        if (bar)
                          Padding(
                            padding: EdgeInsets.fromLTRB(side, 0, side, 8),
                            child: emoteBar(),
                          ),
                      ],
                    );
                  },
                ),
        ),
      ),
    );
  }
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
          const PopIn(child: Mogu(size: 190, mood: MoguMood.win)),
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
