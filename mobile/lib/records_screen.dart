import 'package:flutter/material.dart';

import 'api.dart';
import 'auth_screen.dart';
import 'design.dart';
import 'settings_screen.dart';

class RecordsScreen extends StatefulWidget {
  final Api api;
  final bool ranking;
  const RecordsScreen(this.api, {super.key, required this.ranking});
  @override
  State<RecordsScreen> createState() => _RecordsState();
}

class _RecordsState extends State<RecordsScreen> {
  String mode = 'PVP';
  dynamic data;
  String? error;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    if (!widget.api.loggedIn) return;
    setState(() {
      data = null;
      error = null;
    });
    try {
      final r = await widget.api.call(
        widget.ranking ? '/rankings?mode=$mode' : '/me',
      );
      if (mounted) {
        setState(() => data = r);
      }
    } catch (e) {
      if (mounted) {
        setState(() => error = e.toString().replaceFirst('Exception: ', ''));
      }
    }
  }

  @override
  Widget build(BuildContext context) => RefreshIndicator(
    onRefresh: load,
    child: ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                widget.ranking ? '랭킹' : '내 기록',
                style: const TextStyle(
                  fontSize: 28,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            if (!widget.ranking)
              IconButton(
                tooltip: '설정',
                icon: const Icon(Icons.settings_outlined),
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => SettingsScreen(widget.api)),
                ),
              ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          widget.ranking
              ? '한 판씩 쌓아 올린 멋진 기록들'
              : '${widget.api.nickname} 님의 플레이 노트',
          style: const TextStyle(color: muted),
        ),
        const SizedBox(height: 24),
        if (!widget.api.loggedIn) ...[
          const Center(child: Mogu(size: 190)),
          const Text(
            '우리, 기록도 함께 쌓아볼까?',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 24),
          SolidButton(
            '로그인하고 시작하기',
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => AuthScreen(widget.api)),
            ),
          ),
        ] else ...[
          if (widget.ranking) ...[
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(
                  value: 'PVP',
                  label: Text('PVP'),
                  icon: Icon(Icons.bolt_rounded),
                ),
                ButtonSegment(
                  value: 'SURVIVAL',
                  label: Text('서바이벌'),
                  icon: Icon(Icons.local_fire_department_outlined),
                ),
              ],
              selected: {mode},
              onSelectionChanged: (s) {
                setState(() => mode = s.first);
                load();
              },
            ),
            const SizedBox(height: 24),
          ],
          if (error != null) ...[
            Text(error!, style: const TextStyle(color: fiesta)),
            TextButton(onPressed: load, child: const Text('다시 불러오기')),
          ] else if (data == null)
            const Center(child: CircularProgressIndicator())
          else if (widget.ranking)
            ...ranking()
          else
            ...profile(),
        ],
      ],
    ),
  );
  List<Widget> ranking() {
    final pvp = mode == 'PVP';
    final entries = (data['entries'] as List?) ?? const [];
    final limit = data['limit'] ?? 50;
    return [
      Text(
        keepWords(
          pvp
              ? '${data['minGames'] ?? 10}경기 이상 참여하면 승률 순으로 표시해요. 승률이 같으면 승리가 많은 순이에요.'
              : '오래 살아남은 순이에요. 같은 라운드면 승리가 많은 기록, 그다음 먼저 세운 기록이 앞서요. (승리 2점 · 무승부 1점)',
        ),
        style: const TextStyle(color: muted, fontSize: 12, height: 1.5),
      ),
      const SizedBox(height: 16),
      myStanding(pvp),
      const SizedBox(height: 8),
      if (entries.isEmpty) ...[
        const Center(child: Mogu(size: 170)),
        const Text(
          '첫 번째 랭커를 기다리고 있어요.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
        ),
      ] else
        ...entries.map((r) => rankRow(r, pvp)),
      if (entries.length >= limit) ...[
        const SizedBox(height: 16),
        Text(
          '상위 $limit명까지 보여줘요.',
          textAlign: TextAlign.center,
          style: const TextStyle(color: muted, fontSize: 12),
        ),
      ],
    ];
  }

  /// The caller's own place, shown even when it is outside the top list or not ranked yet.
  Widget myStanding(bool pvp) {
    final me = data['me'];
    final String title;
    final String detail;
    if (me != null) {
      title = '내 순위 ${me['rank']}위';
      detail = pvp
          ? '${me['games']}경기 · ${me['wins']}승 · 승률 ${me['rate']}%'
          : '${me['rounds']}라운드 생존 · ${me['wins']}승 ${me['draws']}무 · ${me['score']}점';
    } else if (pvp) {
      final games = data['myGames'] ?? 0;
      final left = (data['minGames'] ?? 10) - games;
      title = '$left경기 더 하면 랭킹에 올라요';
      detail = '지금까지 PVP $games경기';
    } else {
      title = '아직 순위가 없어요';
      detail = '서바이벌에 도전하면 내 최고 기록으로 순위가 생겨요.';
    }
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 14, 18, 14),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [fiesta, Color(0xFFE8604A)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: fiesta.withValues(alpha: .25),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            decoration: const BoxDecoration(
              color: Colors.white,
              shape: BoxShape.circle,
            ),
            padding: const EdgeInsets.all(4),
            child: Mogu(
              size: 46,
              mood: me != null ? MoguMood.win : MoguMood.neutral,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w900,
                    fontSize: 17,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  keepWords(detail),
                  style: const TextStyle(color: Colors.white, fontSize: 12),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget rankRow(dynamic r, bool pvp) {
    final rank = (r['rank'] as num).toInt();
    final mine = r['mine'] == true;
    const medals = [gold, silver, bronze];
    final medal = rank <= 3 ? medals[rank - 1] : null;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 14),
      decoration: BoxDecoration(
        color: mine ? blush : paper,
        borderRadius: BorderRadius.circular(16),
        border: mine
            ? Border.all(color: fiesta.withValues(alpha: .45), width: 1.5)
            : null,
      ),
      child: Row(
        children: [
          SizedBox(
            width: 44,
            child: Align(
              alignment: Alignment.centerLeft,
              child: medal != null
                  ? Container(
                      width: 32,
                      height: 32,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: medal,
                        shape: BoxShape.circle,
                        boxShadow: [
                          BoxShadow(
                            color: Color.lerp(medal, Colors.black, .3)!,
                            offset: const Offset(0, 2),
                          ),
                        ],
                      ),
                      child: Text(
                        '$rank',
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w900,
                          fontSize: 15,
                        ),
                      ),
                    )
                  : Text(
                      '$rank',
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w900,
                        color: muted,
                      ),
                    ),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  mine ? '${r['nickname']} (나)' : '${r['nickname']}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 16,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  pvp
                      ? '${r['games']}경기 · ${r['wins']}승'
                      : '${r['wins']}승 ${r['draws']}무 · ${r['score']}점',
                  style: const TextStyle(color: muted, fontSize: 12),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(
            pvp ? '${r['rate']}%' : '${r['rounds']}R',
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w900,
              color: medal != null ? ink : ink.withValues(alpha: .8),
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> profile() {
    final dist = data['distribution'];
    final total = moveCodes.fold<int>(0, (sum, c) => sum + (dist[c] as int));
    return [
      const Center(child: Mogu(size: 130)),
      const SectionTitle('한눈에 보는 나의 승부'),
      Panel(
        child: Row(
          children: [
            metric(
              'PVP 승률',
              data['games'] == 0
                  ? '—'
                  : '${(data['wins'] / data['games'] * 100).toStringAsFixed(1)}%',
            ),
            metric('생존 최고', bestSurvival()),
            metric('PVP 경기', '${data['games']}'),
          ],
        ),
      ),
      SectionTitle('나는 어떤 패를 좋아할까?', detail: '$total회 선택'),
      ...List.generate(3, (i) {
        final count = dist[moveCodes[i]] as int;
        return Padding(
          padding: const EdgeInsets.only(bottom: 20),
          child: Column(
            children: [
              Row(
                children: [
                  Icon(moveIcons[i], color: moveColors[i], size: 21),
                  const SizedBox(width: 10),
                  Text(
                    moveNames[i],
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  const Spacer(),
                  Text(
                    total == 0
                        ? '아직 기록이 없어요'
                        : '${(count / total * 100).round()}% · $count회',
                    style: const TextStyle(color: muted, fontSize: 13),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              LinearProgressIndicator(
                value: total == 0 ? 0 : count / total,
                minHeight: 10,
                borderRadius: BorderRadius.circular(5),
                color: moveColors[i],
                backgroundColor: paper,
              ),
            ],
          ),
        );
      }),
      const SizedBox(height: 12),
      const Panel(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.auto_awesome_outlined, color: fiesta),
            SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '모구의 분석 노트',
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                  ),
                  SizedBox(height: 6),
                  Text(
                    '지금은 선택 기록을 모으고 있어요.\nAI 리포트는 나중에 찾아올게요.',
                    style: TextStyle(color: muted, fontSize: 13, height: 1.6),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ];
  }

  /// Rounds and score of one real survival game (the best by ranking order).
  String bestSurvival() {
    final best = data['bestSurvival'];
    return best == null ? '—' : '${best['rounds']}R · ${best['score']}점';
  }

  Widget metric(String label, String value) => Expanded(
    child: Column(
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            value,
            maxLines: 1,
            softWrap: false,
            style: const TextStyle(fontSize: 23, fontWeight: FontWeight.w800),
          ),
        ),
        const SizedBox(height: 8),
        Text(label, style: const TextStyle(color: muted, fontSize: 11)),
      ],
    ),
  );
}
