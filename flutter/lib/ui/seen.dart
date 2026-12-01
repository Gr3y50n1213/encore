import 'material.dart';

/// Whether what a widget animates can be seen: its page is the one showing
/// ([TickerMode]) and the window is neither minimized nor hidden. A widget that
/// animates on a timer of its own stops it by this, as a ticker stops by itself.
mixin Seen<T extends StatefulWidget> on State<T> {
  AppLifecycleListener? _window;
  bool _page = true;
  bool _hidden = false;

  bool get seen => _page && !_hidden;

  /// Called when [seen] may have changed, and when what the widget depends on has.
  void seenChanged();

  static bool _away(AppLifecycleState? s) =>
      s == AppLifecycleState.hidden || s == AppLifecycleState.paused || s == AppLifecycleState.detached;

  @override
  void initState() {
    super.initState();
    _hidden = _away(WidgetsBinding.instance.lifecycleState);
    _window = AppLifecycleListener(
      onStateChange: (s) {
        final hidden = _away(s);
        if (hidden == _hidden) return;
        _hidden = hidden;
        seenChanged();
      },
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _page = TickerMode.valuesOf(context).enabled;
    seenChanged();
  }

  @override
  void dispose() {
    _window?.dispose();
    super.dispose();
  }
}
