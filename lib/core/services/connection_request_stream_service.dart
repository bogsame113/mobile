import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import '../api/api_client.dart';
import '../config/runtime_flags.dart';
import '../../features/connection/models/connection_request_model.dart';

/// Service to manage SSE connection for connection requests.
/// Instances should be retrieved via dependency injection to avoid
/// unintentionally creating duplicate API clients.
///
/// The connection is kept in a way that cannot hammer the server:
/// * after a drop it is retried with a growing wait (5 s up to 60 s, with a
///   random spread so many phones do not return at the same second), and the
///   wait starts again once it connects;
/// * a first attempt that fails is retried too;
/// * it is closed while the app is in the background and reopened on return;
/// * it can be switched off remotely (see [RuntimeFlags.connectionStream]).
class ConnectionRequestStreamService with WidgetsBindingObserver {
  ConnectionRequestStreamService({
    ApiClient? apiClient,
    math.Random? random,
    Duration Function(int attempt)? delayFor,
  }) : _apiClient = apiClient ?? GetIt.instance<ApiClient>(),
       _random = random ?? math.Random(),
       _delayFor = delayFor;

  final ApiClient _apiClient;
  final math.Random _random;

  /// Replaces the wait between reconnects (tests).
  final Duration Function(int attempt)? _delayFor;
  StreamSubscription<String>? _subscription;
  bool _isConnected = false;

  /// Someone asked for the stream and has not stopped it.
  bool _wanted = false;

  /// The app is in the background; the stream stays closed meanwhile.
  bool _paused = false;
  bool _starting = false;
  bool _observing = false;
  int _reconnectAttempts = 0;
  Timer? _reconnectTimer;

  static const Duration reconnectBase = Duration(seconds: 5);
  static const Duration reconnectMax = Duration(seconds: 60);

  /// The wait before reconnect number [attempt] (0 is the first): 5 s, 10 s,
  /// 20 s, 40 s, then 60 s, spread by up to [jitter] either way.
  static Duration reconnectDelay(
    int attempt, {
    double jitter = 0.2,
    double randomValue = 0.5,
  }) {
    final steps = attempt < 0 ? 0 : (attempt > 6 ? 6 : attempt);
    final milliseconds = math.min(
      reconnectBase.inMilliseconds * (1 << steps),
      reconnectMax.inMilliseconds,
    );
    // randomValue 0..1 maps to 1-jitter .. 1+jitter.
    final factor = 1 - jitter + (randomValue * 2 * jitter);
    return Duration(milliseconds: (milliseconds * factor).round());
  }

  // Broadcast controllers for multiple listeners
  final StreamController<int> _countController =
      StreamController<int>.broadcast();
  final StreamController<List<ConnectionRequest>> _requestsController =
      StreamController<List<ConnectionRequest>>.broadcast();
  final StreamController<String?> _errorController =
      StreamController<String?>.broadcast();

  // Current state
  int _currentCount = 0;
  List<ConnectionRequest> _currentRequests = [];

  /// Stream of connection request count updates
  Stream<int> get countStream => _countController.stream;

  /// Stream of connection request list updates
  Stream<List<ConnectionRequest>> get requestsStream =>
      _requestsController.stream;

  /// Stream of error messages
  Stream<String?> get errorStream => _errorController.stream;

  /// Get current count without listening to stream
  int get currentCount => _currentCount;

  /// Get current requests without listening to stream
  List<ConnectionRequest> get currentRequests =>
      List.unmodifiable(_currentRequests);

  /// Check if service is currently connected to stream
  bool get isConnected => _isConnected;

  /// Start the SSE connection (idempotent - safe to call multiple times)
  Future<void> startStream() async {
    _wanted = true;
    _observeLifecycle();

    if (!RuntimeFlags.isEnabled(RuntimeFlags.connectionStream)) return;
    // Already connected, or a start is running, or the app is in background.
    if (_isConnected || _starting || _paused) return;

    _starting = true;
    try {
      final response = await _apiClient.get(
        '/connection/connection-requests/stream-pending-requests',
        options: Options(
          responseType: ResponseType.stream,
          headers: {'Accept': 'text/event-stream', 'Cache-Control': 'no-cache'},
        ),
      );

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
      _errorController.add(null); // Clear any previous errors
    } catch (error) {
      _isConnected = false;
      _errorController.add(error.toString());
      // The first attempt can fail too (offline, server restarting): try again.
      _scheduleReconnect();
    } finally {
      _starting = false;
    }
  }

  /// Stop the SSE connection and do not reconnect.
  Future<void> stopStream() async {
    _wanted = false;
    await _closeConnection();
  }

  Future<void> _closeConnection() async {
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    final subscription = _subscription;
    _subscription = null;
    _isConnected = false;
    try {
      await subscription?.cancel();
    } catch (_) {}
  }

  /// Reconnect to stream after a delay (used when connection drops)
  Future<void> reconnectStream({Duration? delay}) async {
    await _closeConnection();
    _scheduleReconnect(delay: delay);
  }

  void _scheduleReconnect({Duration? delay}) {
    if (!_wanted || _paused) return;
    if (!RuntimeFlags.isEnabled(RuntimeFlags.connectionStream)) return;

    _reconnectTimer?.cancel();
    final wait =
        delay ??
        _delayFor?.call(_reconnectAttempts) ??
        reconnectDelay(_reconnectAttempts, randomValue: _random.nextDouble());
    _reconnectAttempts++;
    _reconnectTimer = Timer(wait, () {
      _reconnectTimer = null;
      unawaited(startStream());
    });
  }

  void _observeLifecycle() {
    if (_observing) return;
    try {
      WidgetsBinding.instance.addObserver(this);
      _observing = true;
    } catch (_) {
      // No binding (some tests): the stream still works, it is just not
      // paused in the background.
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      if (_paused) return;
      _paused = true;
      unawaited(_closeConnection());
    } else if (state == AppLifecycleState.resumed) {
      if (!_paused) return;
      _paused = false;
      if (_wanted) {
        _reconnectAttempts = 0;
        unawaited(startStream());
      }
    }
  }

  void _handleStreamData(String line) {
    if (line.startsWith('data: ')) {
      // Data is arriving: the connection is healthy, so the next drop starts
      // again from the shortest wait.
      _reconnectAttempts = 0;
      final jsonData = line.substring(6);
      if (jsonData.trim().isNotEmpty && jsonData != '[DONE]') {
        try {
          final data = json.decode(jsonData);

          // Handle different response formats
          if (data is Map<String, dynamic>) {
            if (data.containsKey('Requests') && data['Requests'] is List) {
              // Wrapped response format: { "Requests": [...] }
              final requestsData = data['Requests'] as List;
              _updateRequests(requestsData);
            } else {
              // Single request object
              final request = ConnectionRequest.fromJson(data);
              _addSingleRequest(request);
            }
          } else if (data is List) {
            // Direct array format: [...]
            _updateRequests(data);
          }
        } catch (e) {
          // Send parsing errors to error stream for observers
          _errorController.add(
            'Failed to parse connection request data: ${e.toString()}',
          );
        }
      }
    }
  }

  void _updateRequests(List<dynamic> requestsData) {
    try {
      final requests =
          requestsData.map((item) => ConnectionRequest.fromJson(item)).toList();
      final newCount = requests.length;

      // Update internal state
      _currentRequests = requests;
      _currentCount = newCount;

      // Notify listeners
      _requestsController.add(requests);
      _countController.add(newCount);
    } catch (e) {
      // Send error to error stream
      _errorController.add(
        'Failed to process connection requests: ${e.toString()}',
      );
    }
  }

  void _addSingleRequest(ConnectionRequest request) {
    // Add new request at the beginning of the list
    _currentRequests = [request, ..._currentRequests];
    _currentCount = _currentRequests.length;

    // Notify listeners
    _requestsController.add(_currentRequests);
    _countController.add(_currentCount);
  }

  void _handleStreamError(dynamic error) {
    final errorMessage = error.toString();
    _errorController.add(errorMessage);
    _isConnected = false;

    // Auto-reconnect on error, with a growing wait.
    unawaited(reconnectStream());
  }

  void _handleStreamDone() {
    _isConnected = false;

    // Auto-reconnect when the stream completes, with a growing wait.
    unawaited(reconnectStream());
  }

  /// Dispose all resources (call this when app is closing)
  void dispose() {
    _wanted = false;
    _reconnectTimer?.cancel();
    if (_observing) {
      try {
        WidgetsBinding.instance.removeObserver(this);
      } catch (_) {}
      _observing = false;
    }
    _subscription?.cancel();
    _countController.close();
    _requestsController.close();
    _errorController.close();
    _isConnected = false;
  }
}
