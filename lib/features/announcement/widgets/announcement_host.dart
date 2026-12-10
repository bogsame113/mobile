import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:get_it/get_it.dart';

import '../../../core/services/notification_stream_service.dart';
import '../../auth/bloc/auth_bloc.dart';
import '../../auth/bloc/auth_state.dart';
import '../services/announcement_coordinator.dart';
import '../utils/announcement_actions.dart';
import 'announcement_dialog.dart';

/// Sits above the navigator and shows the admin's announcement as an alert: right after sign-in, when the app comes
/// back to the foreground (at most one request per [AnnouncementCoordinator.minInterval]), and at once when the admin
/// publishes while the app is open (the notification service's `announcement` event, one request per event). Never blocks
/// and never throws: if anything goes wrong there is simply no alert.
class AnnouncementHost extends StatefulWidget {
  const AnnouncementHost({
    super.key,
    required this.navigatorKey,
    required this.child,
    this.coordinator,
    this.settleDelay = const Duration(seconds: 2),
    this.liveEvents,
    this.liveDelay = const Duration(milliseconds: 600),
    this.random,
  });

  final GlobalKey<NavigatorState> navigatorKey;
  final Widget child;

  /// For tests.
  final AnnouncementCoordinator? coordinator;

  /// Wait after signing in or resuming, so the alert does not land on top of the screen still loading.
  final Duration settleDelay;

  /// "The admin just published": the notification service's stream by default; a test gives its own. Each event says how
  /// long to spread the answer over.
  final Stream<Duration>? liveEvents;

  /// For tests.
  final Random? random;

  /// Wait after a live event (the announcement is stored a moment before the event is sent).
  final Duration liveDelay;

  @override
  State<AnnouncementHost> createState() => _AnnouncementHostState();
}

class _AnnouncementHostState extends State<AnnouncementHost> with WidgetsBindingObserver {
  late final AnnouncementCoordinator _coordinator = widget.coordinator ?? AnnouncementCoordinator.shared;
  StreamSubscription<Duration>? _liveSubscription;
  late final Random _random = widget.random ?? Random();
  bool _showing = false;
  bool _disposed = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_check(force: true)));
    _listenLive();
  }

  void _listenLive() {
    try {
      final events = widget.liveEvents ?? GetIt.instance<NotificationStreamService>().announcementStream;
      // many open apps get the signal at the same moment: each waits a random part of the spread before it asks
      _liveSubscription = events.listen((spread) {
        final extra = Duration(milliseconds: (spread.inMilliseconds * _random.nextDouble()).round());
        unawaited(_check(force: true, settle: widget.liveDelay + extra));
      });
    } catch (_) {
      // no live events here (not registered yet): the open and resume checks still work
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _liveSubscription?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_check());
  }

  bool _signedIn() {
    try {
      return context.read<AuthBloc>().state is AuthAuthenticatedState;
    } catch (_) {
      return false;
    }
  }

  Future<void> _check({bool force = false, Duration? settle}) async {
    if (_disposed || _showing || !_signedIn()) return;
    try {
      await Future<void>.delayed(settle ?? widget.settleDelay);
      if (_disposed || _showing || !_signedIn()) return;
      final announcement = await _coordinator.next(force: force);
      if (announcement == null || _disposed || _showing || !_signedIn()) return;
      final context = widget.navigatorKey.currentContext;
      if (context == null || !context.mounted) return;
      _showing = true;
      await _coordinator.markShown(announcement);
      if (!context.mounted) return;
      final choice = await showDialog<AnnouncementChoice>(
        context: context,
        builder: (_) => AnnouncementDialog(announcement: announcement),
      );
      if (choice == AnnouncementChoice.action) await openAnnouncementAction(widget.navigatorKey.currentState, announcement);
    } catch (_) {
      // an alert is never worth a crash
    } finally {
      _showing = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    // a new sign-in: look again at once (the usual resume check is throttled)
    return BlocListener<AuthBloc, AuthState>(
      listenWhen: (previous, current) => current is AuthAuthenticatedState && previous is! AuthAuthenticatedState,
      listener: (_, _) => unawaited(_check(force: true)),
      child: widget.child,
    );
  }
}
