import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'api.dart';
import 'design.dart';

/// Account, rules, contact and app info in one place for the demo.
class SettingsScreen extends StatelessWidget {
  final Api api;
  const SettingsScreen(this.api, {super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('설정')),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          const SectionTitle('계정'),
          Panel(
            child: Row(
              children: [
                const Icon(Icons.face_rounded, color: fiesta),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    api.loggedIn ? '${api.nickname} 님' : '로그인하지 않았어요',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
                if (api.loggedIn)
                  TextButton(
                    onPressed: () async {
                      await api.logout();
                      if (context.mounted) Navigator.pop(context);
                    },
                    child: const Text('로그아웃'),
                  ),
              ],
            ),
          ),
          const SectionTitle('게임 규칙'),
          Panel(
            child: Text(
              keepWords(
                'PVP · 최대 5라운드, 먼저 3승하면 바로 끝나요. 5라운드 후 동점이면 승부가 날 때까지 서든데스.\n'
                '제한 시간 · 라운드마다 30초. 한 명만 내면 안 낸 사람이 기권패, 둘 다 안 내면 무효예요.\n'
                '서바이벌 · 모구 봇에게 질 때까지 도전해요. 지기 전까지의 승리와 무승부가 기록돼요. 도중에 나가면 기록하지 않아요.\n'
                '친구 대전 · 방 코드로 만나 PVP와 같은 규칙으로 해요. 랭킹에는 반영되지 않아요.\n'
                '연습 · 공식 기록에 남지 않아요.',
              ),
              style: const TextStyle(color: muted, fontSize: 13, height: 1.7),
            ),
          ),
          const SectionTitle('문의하기'),
          Panel(
            child: Api.supportEmail.isEmpty
                ? const Text(
                    '문의 창구를 준비하고 있어요.',
                    style: TextStyle(color: muted, fontSize: 13),
                  )
                : Row(
                    children: [
                      const Icon(Icons.mail_outline_rounded, color: fiesta),
                      const SizedBox(width: 12),
                      const Expanded(
                        child: Text(
                          Api.supportEmail,
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                      IconButton(
                        tooltip: '주소 복사',
                        icon: const Icon(Icons.copy_rounded),
                        onPressed: () async {
                          await Clipboard.setData(
                            const ClipboardData(text: Api.supportEmail),
                          );
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('문의 주소를 복사했어요.')),
                            );
                          }
                        },
                      ),
                    ],
                  ),
          ),
          const SectionTitle('앱 정보'),
          const Panel(
            child: Text(
              '모구 데모 버전 1.0.0\n서버 ${Api.base}',
              style: TextStyle(color: muted, fontSize: 13, height: 1.7),
            ),
          ),
        ],
      ),
    ),
  );
}
