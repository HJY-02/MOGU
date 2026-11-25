import 'package:flutter/material.dart';

import 'api.dart';
import 'auth_screen.dart';
import 'design.dart';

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
        Text(
          widget.ranking ? '랭킹' : '내 기록',
          style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w800),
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
  List<Widget> ranking() => [
    if ((data as List).isEmpty) ...[
      const Center(child: Mogu(size: 170)),
      const Text(
        '첫 번째 랭커를 기다리고 있어요.',
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
      ),
    ] else
      ...List.generate(data.length, (i) {
        final r = data[i];
        return Container(
          padding: const EdgeInsets.symmetric(vertical: 18),
          decoration: const BoxDecoration(
            border: Border(bottom: BorderSide(color: paper)),
          ),
          child: Row(
            children: [
              SizedBox(
                width: 36,
                child: Text(
                  '${i + 1}',
                  style: TextStyle(
                    fontSize: 23,
                    fontWeight: FontWeight.w900,
                    color: i == 0 ? fiesta : muted,
                  ),
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      r['nickname'],
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 16,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      mode == 'PVP'
                          ? '${r['games']}경기 · ${r['wins']}승'
                          : '${r['wins']}승 ${r['draws']}무 · ${r['score']}점',
                      style: const TextStyle(color: muted, fontSize: 12),
                    ),
                  ],
                ),
              ),
              Text(
                mode == 'PVP' ? '${r['rate']}%' : '${r['rounds']}R',
                style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        );
      }),
    const SizedBox(height: 24),
    Text(
      mode == 'PVP'
          ? '10경기 이상 참여하면 승률 순으로 표시해요.'
          : '승리 2점, 무승부 1점. 같은 라운드면 점수가 높은 기록이 앞서요.',
      style: const TextStyle(color: muted, fontSize: 12),
    ),
  ];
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
            metric('생존 최고', '${data['best']}R/${data['bestScore']}점'),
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
      const SizedBox(height: 24),
      TextButton(
        onPressed: () => widget.api.logout(),
        child: const Text('로그아웃'),
      ),
    ];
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
