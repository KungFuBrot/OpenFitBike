import 'package:flutter/widgets.dart';

/// Shows one of several pages. A swipe to the side slides to the next one, a
/// new [index] fades to its page without passing those in between.
///
/// A page is built when it is first seen and stays alive afterwards. Hidden
/// pages do not animate, and a `VisibleBuilder` in them rests.
class SwipeTabs extends StatefulWidget {
  const SwipeTabs({
    super.key,
    required this.index,
    required this.onChanged,
    required this.children,
  });
  final int index;

  /// Called when a swipe has brought up another page.
  final ValueChanged<int> onChanged;
  final List<Widget> children;

  @override
  State<SwipeTabs> createState() => _SwipeTabsState();
}

class _SwipeTabsState extends State<SwipeTabs>
    with SingleTickerProviderStateMixin {
  late final _pages = PageController(initialPage: widget.index)
    ..addListener(_onScroll);
  late final _fade = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 220),
    value: 1,
  );
  late final _opacity = CurvedAnimation(parent: _fade, curve: Curves.easeOut);

  /// The pages that can be seen: one, or two in the middle of a swipe.
  late int _first = widget.index;
  late int _last = widget.index;

  void _onScroll() {
    final page = _pages.page!;
    final (first, last) = (page.floor(), page.ceil());
    if (first == _first && last == _last) return;
    setState(() {
      _first = first;
      _last = last;
    });
  }

  @override
  void didUpdateWidget(SwipeTabs oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.index == widget.index) return;
    // Scrolling is not allowed while the widgets are being built.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _pages.page!.round() == widget.index) return;
      _pages.jumpToPage(widget.index);
      if (!MediaQuery.disableAnimationsOf(context)) _fade.forward(from: 0);
    });
  }

  @override
  void dispose() {
    _pages.dispose();
    _opacity.dispose();
    _fade.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
    opacity: _opacity,
    child: PageView(
      controller: _pages,
      onPageChanged: (page) {
        if (page != widget.index) widget.onChanged(page);
      },
      children: [
        for (final (i, child) in widget.children.indexed)
          _Kept(
            child: TabAtRest(
              atRest: i == _first && i == _last,
              child: TickerMode(
                enabled: i == _first || i == _last,
                child: child,
              ),
            ),
          ),
      ],
    ),
  );
}

/// Tells a page of [SwipeTabs] whether it fills the display and stands still.
/// Slow work, like opening a map, would make a swipe stutter.
class TabAtRest extends InheritedWidget {
  const TabAtRest({super.key, required this.atRest, required super.child});
  final bool atRest;

  /// True outside of [SwipeTabs].
  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<TabAtRest>()?.atRest ?? true;

  @override
  bool updateShouldNotify(TabAtRest oldWidget) => atRest != oldWidget.atRest;
}

/// Keeps its page alive while another one is shown.
class _Kept extends StatefulWidget {
  const _Kept({required this.child});
  final Widget child;

  @override
  State<_Kept> createState() => _KeptState();
}

class _KeptState extends State<_Kept> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}
