import 'package:flutter/material.dart';

const fiesta = Color(0xFFDD4132);
const ink = Color(0xFF292C35);
const muted = Color(0xFF7C818C);
const paper = Color(0xFFF6F7F9);
const blush = Color(0xFFFFF1EE);
const blushLine = Color(0xFFF3DED9);
const gold = Color(0xFFE9A825);
const silver = Color(0xFF9EA9B8);
const bronze = Color(0xFFC97B4A);
const moveColors = [Color(0xFFE75B53), Color(0xFF43A982), Color(0xFF578BDE)];
const moveNames = ['가위', '바위', '보'];
const moveCodes = ['SCISSORS', 'ROCK', 'PAPER'];

/// Fixed reactions (no free chat); codes match the server's list.
const emoteCodes = ['LOL', 'WOW', 'NICE', 'OOPS', 'GG'];
const emoteLabels = ['ㅋㅋ', '헉!', '굿!', '아차', 'GG'];

/// Game bodies shorter than this use the tight layout.
const compactGameHeight = 640.0;

/// The same for bodies showing revealed hands or an ending, which are taller.
const crowdedGameHeight = 780.0;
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
      borderRadius: BorderRadius.circular(20),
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

/// Lets Korean text wrap only between words (like CSS `word-break: keep-all`)
/// by joining the letters of each word with invisible word joiners.
String keepWords(String text) =>
    text.split(' ').map((w) => w.characters.join('\u2060')).join(' ');

bool _reduceMotion(BuildContext context) =>
    MediaQuery.maybeDisableAnimationsOf(context) ?? false;

/// Plays a short springy scale-in once. Give it a new key to replay it.
class PopIn extends StatelessWidget {
  final Widget child;
  const PopIn({super.key, required this.child});
  @override
  Widget build(BuildContext context) {
    final reduce = _reduceMotion(context);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: reduce ? 1 : .7, end: 1),
      duration: reduce ? Duration.zero : const Duration(milliseconds: 520),
      curve: Curves.elasticOut,
      builder: (_, scale, child) => Transform.scale(scale: scale, child: child),
      child: child,
    );
  }
}

/// Mogu's speech bubble with a small tail pointing down at the character.
class SpeechBubble extends StatelessWidget {
  final String text;
  final double fontSize;
  final bool dense;
  const SpeechBubble(
    this.text, {
    super.key,
    this.fontSize = 20,
    this.dense = false,
  });
  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: double.infinity,
        padding: EdgeInsets.symmetric(horizontal: 18, vertical: dense ? 8 : 14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: blushLine, width: 2),
          boxShadow: const [
            BoxShadow(
              color: Color(0x14DD4132),
              blurRadius: 14,
              offset: Offset(0, 6),
            ),
          ],
        ),
        child: Text(
          keepWords(text),
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: fontSize,
            fontWeight: FontWeight.w800,
            height: 1.35,
          ),
        ),
      ),
      CustomPaint(size: const Size(22, 12), painter: _TailPainter()),
    ],
  );
}

class _TailPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(0, -2)
      ..lineTo(size.width / 2, size.height)
      ..lineTo(size.width, -2);
    canvas.drawPath(path, Paint()..color = Colors.white);
    canvas.drawPath(
      path,
      Paint()
        ..color = blushLine
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
  }

  @override
  bool shouldRepaint(_TailPainter oldDelegate) => false;
}

/// Pill label above the stage, e.g. "ROUND 2"; hot styling for sudden death.
class RoundChip extends StatelessWidget {
  final String text;
  final bool hot;
  const RoundChip(this.text, {super.key, this.hot = false});
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
    decoration: BoxDecoration(
      color: hot ? fiesta : blush,
      borderRadius: BorderRadius.circular(99),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (hot) ...[
          const Icon(
            Icons.local_fire_department_rounded,
            size: 16,
            color: Colors.white,
          ),
          const SizedBox(width: 4),
        ],
        Text(
          text,
          style: TextStyle(
            color: hot ? Colors.white : fiesta,
            fontWeight: FontWeight.w900,
            fontSize: 13,
            letterSpacing: .6,
          ),
        ),
      ],
    ),
  );
}

/// Round countdown as a ring; turns red in the last 10 seconds.
class CountdownRing extends StatelessWidget {
  final int seconds;
  final int total;
  const CountdownRing({super.key, required this.seconds, this.total = 30});
  @override
  Widget build(BuildContext context) {
    final urgent = seconds < 10;
    final color = urgent ? fiesta : moveColors[1];
    return Semantics(
      label: '남은 시간 $seconds초',
      child: SizedBox(
        width: 44,
        height: 44,
        child: Stack(
          alignment: Alignment.center,
          children: [
            SizedBox.expand(
              child: CircularProgressIndicator(
                value: (seconds / total).clamp(0, 1).toDouble(),
                strokeWidth: 5,
                color: color,
                backgroundColor: paper,
                strokeCap: StrokeCap.round,
              ),
            ),
            ExcludeSemantics(
              child: Text(
                '$seconds',
                style: TextStyle(
                  fontWeight: FontWeight.w900,
                  fontSize: 15,
                  color: urgent ? fiesta : ink,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Chunky game button that sinks when pressed. [selected] fills it with its colour.
class ChunkyButton extends StatefulWidget {
  final Widget child;
  final Color color;
  final VoidCallback? onTap;
  final bool selected;
  final String semanticLabel;
  final double verticalPadding;
  const ChunkyButton({
    super.key,
    required this.child,
    required this.color,
    required this.semanticLabel,
    this.onTap,
    this.selected = false,
    this.verticalPadding = 20,
  });
  @override
  State<ChunkyButton> createState() => _ChunkyState();
}

class _ChunkyState extends State<ChunkyButton> {
  bool down = false;
  void press(bool value) {
    if (widget.onTap != null && down != value) setState(() => down = value);
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null;
    final c = widget.color;
    final face = widget.selected ? c : Color.lerp(Colors.white, c, .1)!;
    final content = widget.selected ? Colors.white : c;
    final sunk = down || widget.selected;
    return Semantics(
      button: true,
      enabled: enabled,
      selected: widget.selected,
      label: widget.semanticLabel,
      // The child's own semantics are dropped to avoid a doubled label, so the tap action is given here.
      onTap: widget.onTap,
      excludeSemantics: true,
      child: GestureDetector(
        onTapDown: (_) => press(true),
        onTapUp: (_) => press(false),
        onTapCancel: () => press(false),
        onTap: widget.onTap,
        child: Opacity(
          opacity: enabled || widget.selected ? 1 : .45,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 90),
            transform: Matrix4.translationValues(0, sunk ? 4 : 0, 0),
            padding: EdgeInsets.symmetric(vertical: widget.verticalPadding),
            decoration: BoxDecoration(
              color: face,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: c.withValues(alpha: .55), width: 2),
              boxShadow: [
                BoxShadow(
                  color: Color.lerp(
                    c,
                    Colors.black,
                    .25,
                  )!.withValues(alpha: .55),
                  offset: Offset(0, sunk ? 1 : 5),
                ),
              ],
            ),
            child: IconTheme.merge(
              data: IconThemeData(color: content),
              child: DefaultTextStyle.merge(
                style: TextStyle(color: content),
                child: Center(child: widget.child),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A reaction beside Mogu with its sender above: mine is outlined, the opponent's is filled.
class EmoteBubble extends StatelessWidget {
  final String text;
  final bool mine;
  const EmoteBubble(this.text, {super.key, required this.mine});
  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Semantics(
      liveRegion: true,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            mine ? '나' : '상대',
            style: const TextStyle(
              color: muted,
              fontSize: 11,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 3),
          Container(
            constraints: const BoxConstraints(minWidth: 48, minHeight: 34),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: mine ? Colors.white : fiesta,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: fiesta, width: 1.5),
              boxShadow: const [
                BoxShadow(color: blushLine, offset: Offset(0, 2)),
              ],
            ),
            child: Text(
              text,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: mine ? fiesta : Colors.white,
                fontSize: 16,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

/// One borderless slot of the reaction bar; tints and dips while pressed.
class EmoteKey extends StatefulWidget {
  final Widget child;
  final String tooltip;
  final VoidCallback? onTap;
  const EmoteKey({
    super.key,
    required this.child,
    required this.tooltip,
    this.onTap,
  });
  @override
  State<EmoteKey> createState() => _EmoteKeyState();
}

class _EmoteKeyState extends State<EmoteKey> {
  bool down = false;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: widget.tooltip,
    child: AnimatedScale(
      scale: down ? .96 : 1,
      duration: const Duration(milliseconds: 80),
      child: Material(
        color: down ? blush : Colors.transparent,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: widget.onTap,
          onHighlightChanged: (value) => setState(() => down = value),
          child: SizedBox(
            height: 48,
            child: Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: DefaultTextStyle.merge(
                  style: TextStyle(
                    color: down ? fiesta : ink,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                  child: widget.child,
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// A smiling speech bubble, struck through when reactions are off, so it does not read as a chat button.
class ReactionIcon extends StatelessWidget {
  final bool off;
  const ReactionIcon({super.key, required this.off});
  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: const Size(24, 24), painter: _ReactionPainter(off));
}

class _ReactionPainter extends CustomPainter {
  final bool off;
  const _ReactionPainter(this.off);

  @override
  void paint(Canvas canvas, Size size) {
    final color = off ? muted : fiesta;
    final line = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final bubble = Path.combine(
      PathOperation.union,
      Path()..addOval(const Rect.fromLTWH(2, 2, 20, 18)),
      Path()
        ..moveTo(5, 15)
        ..lineTo(3.5, 21.5)
        ..lineTo(10, 19)
        ..close(),
    );
    canvas.drawPath(bubble, line);
    final dot = Paint()..color = color;
    canvas.drawCircle(const Offset(9, 9), 1.4, dot);
    canvas.drawCircle(const Offset(15, 9), 1.4, dot);
    canvas.drawArc(
      const Rect.fromLTWH(8, 8, 8, 7),
      .25 * 3.14159,
      .5 * 3.14159,
      false,
      line,
    );
    if (off) {
      canvas.drawLine(
        const Offset(3, 3),
        const Offset(21, 21),
        Paint()
          ..color = paper
          ..strokeWidth = 5,
      );
      canvas.drawLine(const Offset(3, 3), const Offset(21, 21), line);
    }
  }

  @override
  bool shouldRepaint(_ReactionPainter oldDelegate) => oldDelegate.off != off;
}
