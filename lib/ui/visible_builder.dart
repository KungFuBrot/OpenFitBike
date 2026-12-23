import 'package:flutter/widgets.dart';

/// Rebuilds when [listenable] changes, but only while it can be seen. The tabs
/// stay alive in the background, and during a tour new values arrive every
/// second: building pages nobody looks at would only cost battery.
class VisibleBuilder extends StatefulWidget {
  const VisibleBuilder({
    super.key,
    required this.listenable,
    required this.builder,
  });
  final Listenable listenable;
  final WidgetBuilder builder;

  @override
  State<VisibleBuilder> createState() => _VisibleBuilderState();
}

class _VisibleBuilderState extends State<VisibleBuilder> {
  bool _visible = true;
  Widget? _built;

  @override
  void initState() {
    super.initState();
    widget.listenable.addListener(_changed);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Hidden tabs have their animations switched off. Becoming visible again
    // builds with the current values.
    _visible = TickerMode.valuesOf(context).enabled;
  }

  @override
  void didUpdateWidget(VisibleBuilder oldWidget) {
    super.didUpdateWidget(oldWidget);
    oldWidget.listenable.removeListener(_changed);
    widget.listenable.addListener(_changed);
  }

  void _changed() {
    if (_visible) setState(() {});
  }

  @override
  void dispose() {
    widget.listenable.removeListener(_changed);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      _visible || _built == null ? _built = widget.builder(context) : _built!;
}
