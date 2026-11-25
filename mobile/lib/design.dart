import 'package:flutter/material.dart';

const fiesta = Color(0xFFDD4132);
const ink = Color(0xFF292C35);
const muted = Color(0xFF7C818C);
const paper = Color(0xFFF6F7F9);
const moveColors = [Color(0xFFE75B53), Color(0xFF43A982), Color(0xFF578BDE)];
const moveNames = ['가위', '바위', '보'];
const moveCodes = ['SCISSORS', 'ROCK', 'PAPER'];
const moveIcons = [
  Icons.content_cut_rounded,
  Icons.sports_mma_rounded,
  Icons.pan_tool_rounded,
];

enum MoguMood { neutral, win, draw, loss }

class Mogu extends StatelessWidget {
  final double size;
  final MoguMood mood;
  const Mogu({super.key, this.size = 200, this.mood = MoguMood.neutral});
  @override
  Widget build(BuildContext context) {
    const assets = {
      MoguMood.neutral: 'assets/mogu.png',
      MoguMood.win: 'assets/mogu-win.png',
      MoguMood.draw: 'assets/mogu-draw.png',
      MoguMood.loss: 'assets/mogu-loss.png',
    };
    return Image.asset(
      assets[mood]!,
      width: size,
      height: size,
      fit: BoxFit.contain,
      semanticLabel: '코랄색 문어 모구',
    );
  }
}

class SolidButton extends StatelessWidget {
  final String text;
  final VoidCallback? onTap;
  final Color color;
  final IconData? icon;
  const SolidButton(
    this.text, {
    super.key,
    this.onTap,
    this.color = fiesta,
    this.icon,
  });
  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(16),
      boxShadow: onTap == null
          ? []
          : [
              BoxShadow(
                color: Color.lerp(color, Colors.black, .22)!,
                offset: const Offset(0, 4),
              ),
            ],
    ),
    child: FilledButton(
      onPressed: onTap,
      style: FilledButton.styleFrom(
        backgroundColor: color,
        foregroundColor: Colors.white,
        minimumSize: const Size(double.infinity, 52),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (icon != null) ...[Icon(icon, size: 20), const SizedBox(width: 8)],
          Flexible(
            child: Text(
              text,
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
            ),
          ),
        ],
      ),
    ),
  );
}

class Panel extends StatelessWidget {
  final Widget child;
  final Color color;
  final EdgeInsets padding;
  const Panel({
    super.key,
    required this.child,
    this.color = paper,
    this.padding = const EdgeInsets.all(20),
  });
  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: padding,
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(16),
    ),
    child: child,
  );
}

class SectionTitle extends StatelessWidget {
  final String text;
  final String? detail;
  const SectionTitle(this.text, {super.key, this.detail});
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 24, bottom: 14),
    child: Row(
      children: [
        Expanded(
          child: Text(
            text,
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
          ),
        ),
        if (detail != null)
          Text(detail!, style: const TextStyle(color: muted, fontSize: 12)),
      ],
    ),
  );
}

void showError(BuildContext context, Object e) {
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
  );
}
