import 'material.dart';

/// Whether what a widget animates can be seen: its page is the one showing
/// ([TickerMode]) and the window is neither minimized nor hidden. A widget that
/// animates on a timer of its own stops it by this, as a ticker stops by itself. What
/// only decorates also rests while another window is in front ([front]), to leave a
/// slow computer to it.
mixin Seen<T extends StatefulWidget> on State<T> {
  AppLifecycleListener? _window;
  bool _page = true;
  bool _hidden = false;
  bool _aside = false;

  bool get seen => _page && !_hidden;

  /// [seen], and this window is the one in use.
  bool get front => seen && !_aside;

  /// Called when [seen] may have changed, and when what the widget depends on has.
  void seenChanged();

  static bool _away(AppLifecycleState? s) =>
      s == AppLifecycleState.hidden || s == AppLifecycleState.paused || s == AppLifecycleState.detached;

  @override
  void initState() {
    super.initState();
    _hidden = _away(WidgetsBinding.instance.lifecycleState);
    _aside = WidgetsBinding.instance.lifecycleState == AppLifecycleState.inactive;
    _window = AppLifecycleListener(
      onStateChange: (s) {
        final hidden = _away(s);
        final aside = s == AppLifecycleState.inactive;
        if (hidden == _hidden && aside == _aside) return;
        _hidden = hidden;
        _aside = aside;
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
