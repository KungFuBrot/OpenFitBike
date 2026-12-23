import 'package:flutter/widgets.dart';

/// Shows one of several pages and fades to the next. A page is built when it
/// is first opened and stays alive afterwards. Hidden pages do not animate, and
/// a `VisibleBuilder` in them rests.
class FadingTabs extends StatefulWidget {
  const FadingTabs({super.key, required this.index, required this.children});
  final int index;
  final List<Widget> children;

  @override
  State<FadingTabs> createState() => _FadingTabsState();
}

class _FadingTabsState extends State<FadingTabs>
    with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 220),
    value: 1,
  );
  late final _opacity = CurvedAnimation(
    parent: _controller,
    curve: Curves.easeOut,
  );
  late final _offset = Tween(
    begin: const Offset(0, 0.015),
    end: Offset.zero,
  ).animate(_opacity);
  late final _opened = {widget.index};

  @override
  void didUpdateWidget(FadingTabs oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.index == widget.index) return;
    _opened.add(widget.index);
    if (MediaQuery.disableAnimationsOf(context)) return;
    _controller.forward(from: 0);
  }

  @override
  void dispose() {
    _opacity.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      for (final (i, child) in widget.children.indexed)
        Offstage(
          offstage: i != widget.index,
          child: TickerMode(
            enabled: i == widget.index,
            child: FadeTransition(
              opacity: i == widget.index ? _opacity : kAlwaysCompleteAnimation,
              child: SlideTransition(
                position: i == widget.index
                    ? _offset
                    : const AlwaysStoppedAnimation(Offset.zero),
                child: _opened.contains(i) ? child : const SizedBox.shrink(),
              ),
            ),
          ),
        ),
    ],
  );
}
