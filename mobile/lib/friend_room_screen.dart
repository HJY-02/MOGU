import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'api.dart';
import 'design.dart';
import 'game_screen.dart';

/// Make a room and share its 6-digit code, or type a friend's code. The match starts as soon as the friend joins.
class FriendRoomScreen extends StatefulWidget {
  final Api api;
  const FriendRoomScreen(this.api, {super.key});
  @override
  State<FriendRoomScreen> createState() => _FriendRoomState();
}

class _FriendRoomState extends State<FriendRoomScreen> {
  final codeInput = TextEditingController();

  /// The code of my open room; null while not hosting.
  String? roomCode;
  String? notice, error;
  bool busy = false, polling = false, starting = false, closing = false;
  Timer? timer;

  /// Bumped when a create, join or close starts; a status reply sent before that is stale.
  int generation = 0;

  /// Whether the server has answered what I hold. Until then a room from an earlier visit may still be open.
  bool serverKnown = false;

  /// The create or join request in flight, so closing can wait for it.
  Future<void>? mutation;

  @override
  void initState() {
    super.initState();
    refresh();
  }

  @override
  void dispose() {
    timer?.cancel();
    codeInput.dispose();
    super.dispose();
  }

  String message(Object e) => e.toString().replaceFirst('Exception: ', '');

  /// A friend match, running or already over: the server hands over one my app missed entirely.
  bool friendMatch(dynamic state) =>
      state['mode'] == 'FRIEND' && state['id'] is String;

  /// Applies a server state: waiting in my room, a friend match, or nothing.
  void apply(dynamic state) {
    serverKnown = true;
    final status = state['status'];
    if (friendMatch(state)) {
      openGame(state['id'] as String?);
      return;
    }
    final wasHosting = roomCode != null;
    setState(() {
      error = null;
      roomCode = status == 'ROOM' ? state['code'] as String : null;
      if (roomCode == null && wasHosting) {
        notice = '방이 닫혔어요. 다시 만들어 주세요.';
      }
    });
    if (roomCode == null) {
      timer?.cancel();
      timer = null;
    } else {
      timer ??= Timer.periodic(const Duration(seconds: 1), (_) => refresh());
    }
  }

  Future<void> refresh() async {
    if (polling || starting || closing || busy) return;
    polling = true;
    final sent = generation;
    bool current() => mounted && !starting && !closing && sent == generation;
    try {
      final state = await widget.api.call('/games/current');
      if (current()) apply(state);
    } catch (e) {
      if (current()) {
        setState(() => error = message(e));
        // Keep asking: a room from an earlier visit, or a match in it, must not go unwatched.
        timer ??= Timer.periodic(const Duration(seconds: 1), (_) => refresh());
      }
    } finally {
      polling = false;
    }
  }

  Future<void> openGame(String? gameId) async {
    if (starting || closing) return;
    starting = true;
    timer?.cancel();
    timer = null;
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => GameScreen(widget.api, 'FRIEND', gameId: gameId),
      ),
    );
    if (mounted) Navigator.pop(context);
  }

  Future<void> run(Future<dynamic> Function() request) async {
    if (busy || closing) return;
    generation++;
    setState(() {
      busy = true;
      notice = null;
      error = null;
    });
    Future<void> work() async {
      try {
        final state = await request();
        if (mounted && !closing) apply(state);
      } catch (e) {
        if (mounted && !closing) {
          setState(() => error = message(e));
          await reconcile();
        }
      } finally {
        if (mounted) setState(() => busy = false);
      }
    }

    final pending = mutation = work();
    await pending;
  }

  /// A create or join may have worked on the server even though its reply was lost.
  /// Ask what the server holds; a started match or my room is shown, and the error stays otherwise.
  Future<void> reconcile() async {
    final sent = generation;
    try {
      final state = await widget.api.call('/games/current');
      if (!mounted || closing || starting || sent != generation) return;
      if (state['status'] == 'ROOM' || friendMatch(state)) apply(state);
    } catch (_) {
      // The server did not answer either: keep checking so a match that did start is not missed.
      if (mounted && !closing && !starting) {
        timer ??= Timer.periodic(const Duration(seconds: 1), (_) => refresh());
      }
    }
  }

  void createRoom() => run(() => widget.api.call('/rooms', method: 'POST'));

  void joinRoom() => run(
    () => widget.api.call(
      '/rooms/join',
      method: 'POST',
      data: {'code': codeInput.text},
    ),
  );

  /// Leaving this screen closes my room, so a friend never joins a room nobody is watching.
  /// Nothing else is applied while closing; a create or join already sent is waited for, then cleaned up.
  Future<void> close() async {
    if (closing || starting) return;
    closing = true;
    generation++;
    timer?.cancel();
    timer = null;
    final pending = mutation;
    if (pending != null) await pending;
    try {
      // Always delete: a create that finished after the tap still left a room. Deleting without a room is harmless.
      await widget.api.call('/rooms', method: 'DELETE');
    } catch (e) {
      if (!mounted) return;
      // Leave only when the server said I hold no room and none was asked for since.
      if (serverKnown && roomCode == null && pending == null) {
        Navigator.pop(context);
        return;
      }
      // The room may still be open. Stay and keep watching, so a friend who joins is not left playing alone.
      closing = false;
      // A notice, not an error: the next status reply clears errors but this stays true while the room is open.
      setState(() => notice = '방을 닫지 못했어요. 연결을 확인하고 다시 닫아 주세요.');
      timer ??= Timer.periodic(const Duration(seconds: 1), (_) => refresh());
      return;
    }
    dynamic after;
    try {
      after = await widget.api.call('/games/current');
    } catch (_) {
      // The room is closed; a match that started just before is still offered on the home banner.
    }
    if (!mounted) return;
    // A friend joined before the room closed: go to that match rather than leave it running unseen.
    if (after != null && friendMatch(after)) {
      closing = false;
      openGame(after['id'] as String?);
      return;
    }
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    onPopInvokedWithResult: (didPop, result) {
      if (!didPop) close();
    },
    child: Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: '나가기',
          onPressed: close,
          icon: const Icon(Icons.close_rounded),
        ),
        title: const Text('친구 대전'),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            if (error != null) ...[
              Semantics(
                liveRegion: true,
                child: Panel(
                  color: blush,
                  padding: const EdgeInsets.all(14),
                  child: Text(
                    keepWords(error!),
                    style: const TextStyle(
                      color: Color(0xFFA92E22),
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 16),
            ],
            if (notice != null) ...[
              Panel(
                padding: const EdgeInsets.all(14),
                child: Text(keepWords(notice!)),
              ),
              const SizedBox(height: 16),
            ],
            if (roomCode == null) ...entry() else ...waiting(roomCode!),
          ],
        ),
      ),
    ),
  );

  List<Widget> entry() => [
    const Center(child: Mogu(size: 150)),
    const SizedBox(height: 16),
    SolidButton(
      '방 만들기',
      icon: Icons.add_rounded,
      onTap: busy ? null : createRoom,
    ),
    const SectionTitle('친구 코드로 들어가기'),
    TextField(
      controller: codeInput,
      keyboardType: TextInputType.number,
      textInputAction: TextInputAction.done,
      maxLength: 6,
      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
      textAlign: TextAlign.center,
      style: const TextStyle(
        fontSize: 28,
        fontWeight: FontWeight.w800,
        letterSpacing: 6,
      ),
      decoration: const InputDecoration(labelText: '방 코드 6자리', counterText: ''),
      onChanged: (_) => setState(() => error = null),
      onSubmitted: (value) {
        if (value.length == 6) joinRoom();
      },
    ),
    const SizedBox(height: 12),
    SolidButton(
      '들어가기',
      onTap: busy || codeInput.text.length != 6 ? null : joinRoom,
    ),
    const SizedBox(height: 16),
    Text(
      keepWords('친구 대전 결과는 랭킹에 반영되지 않아요.'),
      textAlign: TextAlign.center,
      style: const TextStyle(color: Color(0xFF655F63), fontSize: 13),
    ),
  ];

  List<Widget> waiting(String code) => [
    const Center(child: Mogu(size: 150)),
    const SizedBox(height: 8),
    const Text(
      '친구에게 이 코드를 알려 주세요',
      textAlign: TextAlign.center,
      style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
    ),
    const SizedBox(height: 16),
    Panel(
      color: blush,
      child: Semantics(
        label: '방 코드 ${code.split('').join(' ')}',
        child: ExcludeSemantics(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              code,
              style: const TextStyle(
                fontSize: 48,
                fontWeight: FontWeight.w900,
                letterSpacing: 8,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ),
      ),
    ),
    const SizedBox(height: 12),
    OutlinedButton.icon(
      onPressed: () async {
        await Clipboard.setData(ClipboardData(text: code));
        if (mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(const SnackBar(content: Text('코드를 복사했어요.')));
        }
      },
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(double.infinity, 52),
      ),
      icon: const Icon(Icons.copy_rounded),
      label: const Text('코드 복사'),
    ),
    const SizedBox(height: 24),
    const Center(
      child: SizedBox(width: 120, child: LinearProgressIndicator(minHeight: 6)),
    ),
    const SizedBox(height: 12),
    Text(
      keepWords('친구가 들어오면 바로 시작해요. 방은 10분 동안 열려 있고, 이 화면을 닫으면 방도 닫혀요.'),
      textAlign: TextAlign.center,
      style: const TextStyle(color: Color(0xFF655F63), height: 1.5),
    ),
  ];
}
