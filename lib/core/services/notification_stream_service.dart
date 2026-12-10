import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import '../api/api_client.dart';
import '../config/runtime_flags.dart';
import '../config/environment.dart';

/// Service to manage SSE connection for real-time notification updates.
///
/// The connection is self-healing: once started it keeps itself alive across
/// network drops by retrying with exponential backoff until it is explicitly
/// stopped. This guarantees the bell counter resumes realtime updates after a
/// temporary network interruption, however long the outage lasts. The wait
/// between attempts grows from 2 s to 60 s and is spread by a random +-20%, so
/// many phones that lost the server together do not return at the same second.
/// It can be switched off remotely (see [RuntimeFlags.notificationStream]).
class NotificationStreamService with WidgetsBindingObserver {
  NotificationStreamService({
    ApiClient? apiClient,
    String? baseUrl,
    Duration retryBaseDelay = const Duration(seconds: 2),
    Duration retryMaxDelay = const Duration(seconds: 60),
    Duration heartbeatTimeout = const Duration(seconds: 45),
    math.Random? random,
  }) : _random = random ?? math.Random(),
       _apiClient = apiClient ?? GetIt.instance<ApiClient>(),
       _baseUrl = baseUrl ?? Environment.instance.notificationServiceUrl,
       _retryBaseDelay = retryBaseDelay,
       _retryMaxDelay = retryMaxDelay,
       _heartbeatTimeout = heartbeatTimeout;

  final ApiClient _apiClient;
  final math.Random _random;
  final String _baseUrl;
  final Duration _retryBaseDelay;
  final Duration _retryMaxDelay;

  /// Max silence (no data and no heartbeat) tolerated on a live connection
  /// before it is treated as dead. The server sends a heartbeat every 30s, so
  /// this must be comfortably larger to avoid killing a healthy connection.
  final Duration _heartbeatTimeout;

  StreamSubscription<String>? _subscription;
  Timer? _reconnectTimer;
  Timer? _watchdogTimer;
  Timer? _presenceTimer;

  /// Whether the service should keep itself connected. Set by [startStream] and
  /// cleared by [stopStream]/[dispose]. The retry loop only runs while active.
  bool _active = false;

  /// Single-flight guard for an in-progress connection attempt.
  bool _isConnecting = false;
  bool _isConnected = false;
  bool _observingLifecycle = false;
  bool _isForeground = true;
  bool _presenceRequestInFlight = false;
  int _retryAttempt = 0;

  final StreamController<Map<String, dynamic>> _notificationController =
      StreamController<Map<String, dynamic>>.broadcast();
  final StreamController<Duration> _announcementController = StreamController<Duration>.broadcast();
  final StreamController<String?> _errorController = StreamController<String?>.broadcast();

  /// The SSE event name announced by the last `event:` line, until the blank line that ends that event.
  String? _pendingEvent;
  final StreamController<bool> _connectionStatusController = StreamController<bool>.broadcast();

  /// Stream of notification events from SSE
  Stream<Map<String, dynamic>> get notificationStream => _notificationController.stream;

  /// Emits when the admin publishes an announcement: look for it now. The value is how long the server asks the app to
  /// spread its answer over (zero for a small crowd), so that many open apps do not all ask at the same moment. It carries
  /// nothing to show; what to show is read from the admin service. These signals never reach [notificationStream].
  ///
  /// The server sends it as an SSE comment line, `: announcement <id> <seconds>`: an app from before this feature reads a
  /// comment as a heartbeat and ignores it. (The older `event: announcement` message is still understood.)
  Stream<Duration> get announcementStream => _announcementController.stream;

  /// Stream of error messages
  Stream<String?> get errorStream => _errorController.stream;

  /// Emits `true` every time the SSE connection is (re)established and `false`
  /// when it drops. Listeners should re-sync the unread count on each `true`
  /// event, because notifications delivered while disconnected are not replayed
  /// by the server (it has no store-and-forward) and must be fetched via REST.
  Stream<bool> get connectionStatusStream => _connectionStatusController.stream;

  /// Check if service is currently connected to stream
  bool get isConnected => _isConnected;

  String _url(String path) {
    if (_baseUrl.isEmpty) return path;
    return '$_baseUrl$path';
  }

  /// Start the SSE connection and keep it alive across drops (idempotent).
  Future<void> startStream() async {
    if (_active) return;
    if (_baseUrl.isEmpty) return;
    if (!RuntimeFlags.isEnabled(RuntimeFlags.notificationStream)) return;
    _active = true;
    _retryAttempt = 0;
    _observeLifecycle();
    _startPresenceHeartbeat();
    await _connect();
  }

  void _observeLifecycle() {
    if (_observingLifecycle) return;
    try {
      WidgetsBinding.instance.addObserver(this);
      _observingLifecycle = true;
      final state = WidgetsBinding.instance.lifecycleState;
      _isForeground = state == null || state == AppLifecycleState.resumed;
    } catch (_) {
      // The stream remains usable in contexts without a Flutter binding.
    }
  }

  /// The server's presence lease is 90 s by default but can be set as low as
  /// 60 s, so the beat stays at 30 s: one missed beat must not end it.
  static const Duration _presenceInterval = Duration(seconds: 30);

  void _startPresenceHeartbeat() {
    _presenceTimer?.cancel();
    if (!_active || !_isForeground) return;
    unawaited(_sendPresenceHeartbeat());
    _presenceTimer = Timer.periodic(
      _presenceInterval,
      (_) => unawaited(_sendPresenceHeartbeat()),
    );
  }

  Future<void> _sendPresenceHeartbeat() async {
    if (!_active || !_isForeground || _baseUrl.isEmpty || _presenceRequestInFlight) return;
    _presenceRequestInFlight = true;
    try {
      await _apiClient.post(_url('/notifications/presence/heartbeat'));
    } catch (_) {
      // The server-side 90-second lease expires naturally during an outage.
    } finally {
      _presenceRequestInFlight = false;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      _isForeground = false;
      _presenceTimer?.cancel();
      _presenceTimer = null;
      return;
    }
    if (state == AppLifecycleState.resumed) {
      _isForeground = true;
      _startPresenceHeartbeat();
      reconnectNow();
    }
  }

  /// Open a single SSE connection. On any failure, schedule a backoff retry so
  /// the loop keeps trying until the network comes back or the service stops.
  Future<void> _connect() async {
    if (!_active || _isConnected || _isConnecting) return;
    // Switched off while running: it stays off (resume and the retry loop
    // reach this point too, not only startStream).
    if (!RuntimeFlags.isEnabled(RuntimeFlags.notificationStream)) {
      unawaited(stopStream());
      return;
    }
    _isConnecting = true;

    try {
      final response = await _apiClient.get(
        _url('/notifications/stream'),
        options: Options(
          responseType: ResponseType.stream,
          headers: {'Accept': 'text/event-stream', 'Cache-Control': 'no-cache'},
        ),
      );

      // The service may have been stopped while awaiting the connection.
      if (!_active) {
        _isConnecting = false;
        return;
      }

      final stream = response.data.stream
          .cast<List<int>>()
          .transform(utf8.decoder)
          .transform(const LineSplitter());

      _subscription = stream.listen(
        _handleStreamData,
        onError: _handleStreamError,
        onDone: _handleStreamDone,
        cancelOnError: false,
      );

      _isConnected = true;
      _isConnecting = false;
      _retryAttempt = 0;
      _errorController.add(null);
      _connectionStatusController.add(true);
      _resetWatchdog();
    } catch (error) {
      _isConnecting = false;
      _isConnected = false;
      _errorController.add(error.toString());
      _connectionStatusController.add(false);
      _scheduleReconnect();
    }
  }

  /// Force an immediate reconnect attempt, bypassing any pending backoff delay.
  ///
  /// Intended for the app returning to the foreground, where the socket may
  /// have died silently while suspended. No-op if already connected, mid-connect
  /// or stopped.
  void reconnectNow() {
    if (!_active || _isConnected || _isConnecting) return;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _retryAttempt = 0;
    _connect();
  }

  /// Schedule a single reconnect attempt after an exponential-backoff delay.
  /// Guarded so overlapping drop signals cannot spawn parallel retry loops.
  void _scheduleReconnect() {
    if (!_active || _reconnectTimer != null) return;
    if (!RuntimeFlags.isEnabled(RuntimeFlags.notificationStream)) {
      // Switched off while running: stop everything (the presence beat too)
      // instead of leaving a half-running service.
      unawaited(stopStream());
      return;
    }
    final delay = _nextBackoffDelay();
    _reconnectTimer = Timer(delay, () {
      _reconnectTimer = null;
      _connect();
    });
  }

  Duration _nextBackoffDelay() {
    final attempt = _retryAttempt.clamp(0, 30);
    if (_retryAttempt < 30) _retryAttempt++;
    final scaled = _retryBaseDelay.inMilliseconds * (1 << attempt);
    final maxMs = _retryMaxDelay.inMilliseconds;
    // The wait grows to maxMs / 1.2, so that after the spread of 0.8 .. 1.2 it
    // never goes beyond the maximum.
    final ceiling = maxMs / 1.2;
    final ms = (scaled <= 0 || scaled > ceiling) ? ceiling : scaled.toDouble();
    final spread = 0.8 + _random.nextDouble() * 0.4;
    return Duration(milliseconds: (ms * spread).round());
  }

  /// (Re)arm the heartbeat watchdog. Called on connect and on every received
  /// line (data lines and `: heartbeat` comments alike), so a healthy stream
  /// keeps pushing the deadline out while a silent/half-open one trips it.
  void _resetWatchdog() {
    _watchdogTimer?.cancel();
    if (!_active || !_isConnected) return;
    _watchdogTimer = Timer(_heartbeatTimeout, _onWatchdogTimeout);
  }

  void _onWatchdogTimeout() {
    // No traffic for too long: the connection is dead even though the socket
    // never reported it. Drop it and let the backoff loop reconnect.
    _isConnected = false;
    _connectionStatusController.add(false);
    _teardownSubscription();
    _scheduleReconnect();
  }

  void _teardownSubscription() {
    _watchdogTimer?.cancel();
    _watchdogTimer = null;
    _subscription?.cancel();
    _subscription = null;
  }

  /// Stop the SSE connection and the retry loop.
  Future<void> stopStream() async {
    _active = false;
    _presenceTimer?.cancel();
    _presenceTimer = null;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _watchdogTimer?.cancel();
    _watchdogTimer = null;
    await _subscription?.cancel();
    _subscription = null;
    _isConnected = false;
    _isConnecting = false;
    _retryAttempt = 0;
  }

  void _handleStreamData(String line) {
    // Any received line — a data event or a `: heartbeat` comment — proves the
    // connection is alive, so push the watchdog deadline back.
    _resetWatchdog();
    if (line.startsWith(_announcementComment)) {
      final spread = _spreadOf(line);
      if (!_announcementController.isClosed) _announcementController.add(spread);
      return;
    }
    if (line.startsWith('event:')) {
      _pendingEvent = line.substring(6).trim();
      return;
    }
    if (line.isEmpty) {
      _pendingEvent = null;
      return;
    }
    if (line.startsWith('data: ')) {
      final jsonData = line.substring(6);
      if (_pendingEvent == 'announcement') {
        // not a notification: the apps are only told to look for the admin's announcement
        if (!_announcementController.isClosed) _announcementController.add(Duration.zero);
        return;
      }
      if (jsonData.trim().isNotEmpty && jsonData != '[DONE]') {
        try {
          final data = json.decode(jsonData);
          if (data is Map<String, dynamic>) {
            _notificationController.add(data);
          }
        } catch (e) {
          _errorController.add('Failed to parse notification data: ${e.toString()}');
        }
      }
    }
  }

  static const String _announcementComment = ': announcement';
  static const int _maxSpreadSeconds = 60;

  /// "`: announcement <id> <seconds>`": the seconds, within 0..60; zero when absent or unreadable.
  Duration _spreadOf(String line) {
    final parts = line.substring(_announcementComment.length).trim().split(RegExp(r'\s+'));
    final seconds = parts.length >= 2 ? int.tryParse(parts[1]) : null;
    return Duration(seconds: (seconds ?? 0).clamp(0, _maxSpreadSeconds));
  }

  void _handleStreamError(dynamic error) {
    _errorController.add(error.toString());
    _isConnected = false;
    _connectionStatusController.add(false);
    _teardownSubscription();
    _scheduleReconnect();
  }

  void _handleStreamDone() {
    _isConnected = false;
    _connectionStatusController.add(false);
    _teardownSubscription();
    _scheduleReconnect();
  }

  void dispose() {
    _active = false;
    _presenceTimer?.cancel();
    _presenceTimer = null;
    if (_observingLifecycle) {
      WidgetsBinding.instance.removeObserver(this);
      _observingLifecycle = false;
    }
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _watchdogTimer?.cancel();
    _watchdogTimer = null;
    _subscription?.cancel();
    _notificationController.close();
    _announcementController.close();
    _errorController.close();
    _connectionStatusController.close();
    _isConnected = false;
  }
}
