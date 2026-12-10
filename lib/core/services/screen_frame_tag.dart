import 'package:flutter/widgets.dart';

import 'crash_reporter.dart';
import 'frame_jank_reporter.dart';
import 'global_route_observer.dart';

/// Tags frames (FrameJankReporter) and the Crashlytics `screen` key with
/// [screen] while the enclosing route is on top, `other` when it is covered.
///
/// It is a leaf with its own context, so the route lookup's rebuilds on
/// push/pop stay inside this widget and never reach the screen around it.
/// A static owner token keeps two overlapping instances (a replaced
/// HomePage disposing after the new one claimed the tag) from fighting.
class ScreenFrameTag extends StatefulWidget {
  const ScreenFrameTag({required this.screen, super.key});

  final String screen;

  /// The screen that currently owns the tag, or `other` when none does. Lets a
  /// reporter created after the first screen mounted start with the right tag.
  static String get current => _ScreenFrameTagState._owner?.widget.screen ?? 'other';

  @override
  State<ScreenFrameTag> createState() => _ScreenFrameTagState();
}

class _ScreenFrameTagState extends State<ScreenFrameTag> with RouteAware {
  static _ScreenFrameTagState? _owner;

  PageRoute<dynamic>? _route;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route is PageRoute<dynamic> && route != _route) {
      if (_route != null) globalRouteObserver.unsubscribe(this);
      _route = route;
      // subscribe() calls didPush() at once, even for a route that is not
      // on top; didPush checks isCurrent before claiming the tag.
      globalRouteObserver.subscribe(this, route);
    }
  }

  @override
  void didPush() {
    if (_route?.isCurrent ?? false) _claim();
  }

  @override
  void didPopNext() => _claim();

  @override
  void didPushNext() => _release();

  @override
  void dispose() {
    globalRouteObserver.unsubscribe(this);
    _release();
    super.dispose();
  }

  void _claim() {
    _owner = this;
    _tag(widget.screen);
  }

  /// Only the current owner may hand the tag back; a stale instance stays quiet.
  void _release() {
    if (_owner != this) return;
    _owner = null;
    _tag('other');
  }

  void _tag(String name) {
    FrameJankReporter.instance?.screen = name;
    CrashReporter.setKey('screen', name);
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
