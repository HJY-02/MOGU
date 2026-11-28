import 'package:flutter/material.dart';

import 'api.dart';
import 'auth_screen.dart';
import 'design.dart';
import 'friend_room_screen.dart';
import 'game_screen.dart';
import 'records_screen.dart';

import 'package:kakao_flutter_sdk_user/kakao_flutter_sdk_user.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  if (Api.kakaoKey.isNotEmpty) KakaoSdk.init(nativeAppKey: Api.kakaoKey);
  runApp(const MoguApp());
}

class MoguApp extends StatefulWidget {
  const MoguApp({super.key});
  @override
  State<MoguApp> createState() => _AppState();
}

class _AppState extends State<MoguApp> {
  final api = Api();
  @override
  void initState() {
    super.initState();
    api.restore().catchError((_) {});
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    title: '모구',
    theme: ThemeData(
      useMaterial3: true,
      scaffoldBackgroundColor: Colors.white,
      colorScheme: ColorScheme.fromSeed(
        seedColor: fiesta,
        surface: Colors.white,
        primary: fiesta,
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        centerTitle: true,
        titleTextStyle: TextStyle(
          color: ink,
          fontSize: 18,
          fontWeight: FontWeight.w800,
        ),
      ),
      textTheme: ThemeData.light().textTheme.apply(
        bodyColor: ink,
        displayColor: ink,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: paper,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide.none,
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: Colors.white,
        indicatorColor: const Color(0xFFFCEBE8),
        labelTextStyle: WidgetStateProperty.all(
          const TextStyle(fontWeight: FontWeight.w700, fontSize: 12),
        ),
      ),
    ),
    home: HomeShell(api),
  );
}

class HomeShell extends StatefulWidget {
  final Api api;
  const HomeShell(this.api, {super.key});
  @override
  State<HomeShell> createState() => _HomeState();
}

class _HomeState extends State<HomeShell> {
  int tab = 0;
  Map<String, dynamic>? ongoing;
  bool? seenLoggedIn;
  int ongoingCheck = 0;

  @override
  void initState() {
    super.initState();
    widget.api.addListener(onAuthChanged);
    onAuthChanged();
  }

  @override
  void dispose() {
    widget.api.removeListener(onAuthChanged);
    super.dispose();
  }

  void onAuthChanged() {
    if (widget.api.loggedIn == seenLoggedIn) return;
    seenLoggedIn = widget.api.loggedIn;
    checkOngoing();
  }

  /// Offers to resume a game that is still running on the server, e.g. after the app was closed.
  Future<void> checkOngoing() async {
    // Each check gets a number; a reply that arrives after a newer check (or a login change) is dropped.
    final check = ++ongoingCheck;
    bool stale() => !mounted || check != ongoingCheck;
    if (!widget.api.loggedIn) {
      if (mounted) setState(() => ongoing = null);
      return;
    }
    try {
      final current = await widget.api.call('/games/current');
      if (stale()) return;
      setState(
        () => ongoing = current['status'] == 'PLAYING'
            ? Map<String, dynamic>.from(current)
            : null,
      );
    } catch (e) {
      // The banner is a shortcut only (the mode buttons still resume the game), so a failure hides it,
      // is logged for debugging, and is retried whenever the home tab is shown again.
      debugPrint('Ongoing game check failed: ${e.runtimeType}');
      if (!stale()) setState(() => ongoing = null);
    }
  }

  /// [gameId] is the friend match the resume banner showed, loaded by id so its result survives if it ends meanwhile.
  Future<void> play(String mode, {String? gameId}) async {
    if (mode != 'PRACTICE' && !widget.api.loggedIn) {
      await Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => AuthScreen(widget.api)),
      );
      if (!widget.api.loggedIn || !mounted) return;
    }
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => GameScreen(widget.api, mode, gameId: gameId),
      ),
    );
    if (mounted) setState(() {});
    await checkOngoing();
  }

  Future<void> openFriendRoom() async {
    if (!widget.api.loggedIn) {
      await Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => AuthScreen(widget.api)),
      );
      if (!widget.api.loggedIn || !mounted) return;
    }
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => FriendRoomScreen(widget.api)),
    );
    await checkOngoing();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.api,
    builder: (context, _) => Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 600),
            child: tab == 0
                ? home()
                : RecordsScreen(
                    widget.api,
                    ranking: tab == 1,
                    key: ValueKey('$tab-${widget.api.loggedIn}'),
                  ),
          ),
        ),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: tab,
        onDestinationSelected: (value) {
          setState(() => tab = value);
          if (value == 0) checkOngoing();
        },
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home_rounded),
            label: '홈',
          ),
          NavigationDestination(
            icon: Icon(Icons.emoji_events_outlined),
            selectedIcon: Icon(Icons.emoji_events_rounded),
            label: '랭킹',
          ),
          NavigationDestination(
            icon: Icon(Icons.face_outlined),
            selectedIcon: Icon(Icons.face_rounded),
            label: '내 기록',
          ),
        ],
      ),
    ),
  );
  Widget home() => ListView(
    padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
    children: [
      Row(
        children: [
          const Text(
            'mogu',
            style: TextStyle(
              fontSize: 30,
              fontWeight: FontWeight.w900,
              color: fiesta,
            ),
          ),
          const Spacer(),
          Material(
            color: paper,
            borderRadius: BorderRadius.circular(99),
            child: InkWell(
              borderRadius: BorderRadius.circular(99),
              onTap: () {
                if (widget.api.loggedIn) {
                  setState(() => tab = 2);
                } else {
                  Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => AuthScreen(widget.api)),
                  );
                }
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 8,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      widget.api.loggedIn
                          ? Icons.face_rounded
                          : Icons.login_rounded,
                      size: 18,
                      color: fiesta,
                    ),
                    const SizedBox(width: 6),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 140),
                      child: Text(
                        widget.api.loggedIn
                            ? '${widget.api.nickname} 님'
                            : '로그인',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: ink,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
      if (ongoing != null) ...[
        const SizedBox(height: 12),
        resumeBanner(ongoing!),
      ],
      const SizedBox(height: 20),
      const SpeechBubble('생각은 짧게, 승부는 즐겁게!\n오늘도 모구랑 한 판 어때?', fontSize: 17),
      const PopIn(child: Center(child: Mogu(size: 170))),
      const SizedBox(height: 8),
      SolidButton(
        '실시간 PVP 시작',
        icon: Icons.bolt_rounded,
        onTap: () => play('PVP'),
      ),
      const SizedBox(height: 10),
      const Center(
        child: Text(
          '5라운드 승부 · 동점이면 서든데스',
          style: TextStyle(color: muted, fontSize: 12),
        ),
      ),
      const SizedBox(height: 14),
      OutlinedButton.icon(
        onPressed: openFriendRoom,
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(double.infinity, 52),
          side: const BorderSide(color: blushLine, width: 2),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
        ),
        icon: const Icon(Icons.group_rounded),
        label: const Text('친구랑 대결하기'),
      ),
      const SectionTitle('나만의 속도로 한 판'),
      Row(
        children: [
          Expanded(
            child: modeTile(
              '서바이벌',
              '어디까지 살아남을까?',
              Icons.local_fire_department_rounded,
              moveColors[1],
              'SURVIVAL',
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: modeTile(
              '연습 모드',
              '기록 부담 없이!',
              Icons.sports_esports_rounded,
              moveColors[2],
              'PRACTICE',
            ),
          ),
        ],
      ),
    ],
  );

  Widget resumeBanner(Map<String, dynamic> game) {
    final mode = game['mode'] as String;
    final label = mode == 'PVP'
        ? '진행 중인 PVP 경기가 있어요'
        : mode == 'FRIEND'
        ? '진행 중인 친구 대전이 있어요'
        : '진행 중인 서바이벌이 있어요';
    return Material(
      color: const Color(0xFFFFF1EE),
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () =>
            play(mode, gameId: mode == 'FRIEND' ? game['id'] as String? : null),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              const Icon(Icons.play_circle_fill_rounded, color: fiesta),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      '눌러서 이어하기 · 제한 시간이 지나면 자동으로 끝나요',
                      style: TextStyle(color: muted, fontSize: 12),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right_rounded, color: fiesta),
            ],
          ),
        ),
      ),
    );
  }

  Widget modeTile(
    String title,
    String subtitle,
    IconData icon,
    Color color,
    String mode,
  ) => Material(
    color: color.withValues(alpha: .08),
    borderRadius: BorderRadius.circular(20),
    child: InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: () => play(mode),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: color,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Icon(icon, color: Colors.white),
            ),
            const SizedBox(height: 14),
            Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900),
            ),
            const SizedBox(height: 4),
            Text(
              subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: muted, fontSize: 12),
            ),
          ],
        ),
      ),
    ),
  );
}
