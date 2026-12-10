import 'dart:async';

import 'package:veryfyd/core/api/api_client.dart';
import 'package:veryfyd/core/api/paged_fetch.dart';
import 'package:veryfyd/core/api/session_cleanup.dart';
import 'package:veryfyd/features/connection/models/connection_list_model.dart';

ApiClient _client() => ApiClient.shared();

/// The signed-in user's connections, loaded once and shared.
///
/// Every screen that needs the list (the fullscreen video's Connect button,
/// the @mention suggestions of every comment box, the invite lists) used to
/// load all of it again on its own, 100 at a time. They now ask here:
///
/// * a fresh copy (younger than [ttl]) is returned at once;
/// * a stale copy is returned at once and refreshed in the background;
/// * callers that ask while a load is running share that one load;
/// * [markConnectedId], [markRemoved] and [invalidate] keep it right after
///   the user connects, cancels, accepts, removes or blocks;
/// * [clear] drops it on logout, so one account never sees another's list.
class ConnectionsCache {
  ConnectionsCache({
    Future<ConnectionsResponse> Function(int page, int pageSize)? loadPage,
    DateTime Function()? now,
    this.ttl = const Duration(minutes: 5),
    this.pageSize = 100,
    this.maxPages = 50,
    this.maxConnections = 5000,
  }) : _loadPage = loadPage ?? _loadPageFromServer,
       _now = now ?? DateTime.now;

  static final ConnectionsCache instance = _create();

  static ConnectionsCache _create() {
    final cache = ConnectionsCache();
    // One account's list is never kept for the next one.
    SessionCleanup.register(cache.clear);
    return cache;
  }

  final Future<ConnectionsResponse> Function(int page, int pageSize) _loadPage;
  final DateTime Function() _now;

  /// How long a copy counts as fresh.
  final Duration ttl;
  final int pageSize;
  final int maxPages;
  final int maxConnections;

  List<Connection>? _connections;
  final Set<String> _extraConnectedIds = <String>{};
  final Set<String> _removedIds = <String>{};
  DateTime? _loadedAt;
  Future<List<Connection>>? _inFlight;
  int _generation = 0;
  bool _truncated = false;

  static Future<ConnectionsResponse> _loadPageFromServer(
    int page,
    int pageSize,
  ) async {
    final response = await _client().get(
      '/connection/connection-requests/get-all-connections',
      // connection-service pages by pageNumber; page is ignored there.
      queryParameters: {'page': page, 'pageNumber': page, 'pageSize': pageSize},
    );
    final data = response.data;
    if (data is! Map<String, dynamic>) {
      throw const FormatException('Unexpected connections response');
    }
    return ConnectionsResponse.fromJson(data);
  }

  bool get hasData => _connections != null;

  bool get isFresh {
    final loadedAt = _loadedAt;
    if (_connections == null || loadedAt == null) return false;
    return _now().difference(loadedAt) < ttl;
  }

  /// True when the list was cut at [maxPages] or [maxConnections].
  bool get isTruncated => _truncated;

  /// Every connection, hidden ones included (see [Connection.shouldBeHidden]).
  List<Connection> get connections {
    final list = _connections;
    if (list == null) return const <Connection>[];
    if (_removedIds.isEmpty) return List<Connection>.unmodifiable(list);
    return List<Connection>.unmodifiable(
      list.where((connection) => !_removedIds.contains(connection.userId)),
    );
  }

  /// Ids of everyone the user is connected with.
  Set<String> get connectedUserIds {
    final ids = <String>{};
    for (final connection in _connections ?? const <Connection>[]) {
      final id = connection.userId.trim();
      if (id.isNotEmpty) ids.add(id);
    }
    ids.addAll(_extraConnectedIds);
    ids.removeAll(_removedIds);
    return ids;
  }

  bool isConnectedWith(String userId) =>
      connectedUserIds.contains(userId.trim());

  /// The connections, loading them when there is nothing yet. With [force]
  /// the list is loaded again even if it is fresh. Throws when a load is
  /// needed and fails; the caller decides what that means for its screen.
  Future<List<Connection>> ensureLoaded({bool force = false}) {
    if (!force && hasData) {
      if (!isFresh) {
        // Stale: show what there is now, refresh quietly.
        unawaited(_load().then<void>((_) {}, onError: (Object _) {}));
      }
      return Future<List<Connection>>.value(connections);
    }
    return _load();
  }

  Future<List<Connection>> _load() {
    return _inFlight ??= _doLoad().whenComplete(() => _inFlight = null);
  }

  Future<List<Connection>> _doLoad() async {
    final generation = _generation;
    final result = await fetchAllPages<Connection>(
      maxPages: maxPages,
      maxItems: maxConnections,
      loadPage: (page) async {
        final response = await _loadPage(page, pageSize);
        return PageData<Connection>(
          items: response.items,
          hasNext: response.hasNextPage,
        );
      },
    );

    // Cleared (logout) while loading: do not keep another account's list.
    if (generation != _generation) return const <Connection>[];

    _connections = result.items;
    _truncated = result.truncated;
    _loadedAt = _now();
    _extraConnectedIds.clear();
    _removedIds.clear();
    return connections;
  }

  /// A request was accepted (or this user already is connected): the list is
  /// right without another load.
  void markConnectedId(String userId) {
    final id = userId.trim();
    if (id.isEmpty) return;
    _removedIds.remove(id);
    _extraConnectedIds.add(id);
  }

  /// A connection was removed or blocked.
  void markRemoved(String userId) {
    final id = userId.trim();
    if (id.isEmpty) return;
    _extraConnectedIds.remove(id);
    _removedIds.add(id);
  }

  /// The list may have changed: it is loaded again on the next ask, while the
  /// old copy is still returned until then.
  void invalidate() {
    _loadedAt = null;
  }

  /// Forgets everything (logout, account change).
  void clear() {
    _generation++;
    _connections = null;
    _loadedAt = null;
    _truncated = false;
    _extraConnectedIds.clear();
    _removedIds.clear();
    _inFlight = null;
  }
}

/// The pending connection requests this user has sent: who they were sent to
/// and the request id, so a button can read "Pending" and cancel it.
class PendingRequestsCache {
  PendingRequestsCache({
    Future<PageData<Map<String, dynamic>>> Function(int page, int pageSize)?
    loadPage,
    DateTime Function()? now,
    this.ttl = const Duration(minutes: 2),
    this.pageSize = 50,
    this.maxPages = 4,
  }) : _loadPage = loadPage ?? _loadPageFromServer,
       _now = now ?? DateTime.now;

  static final PendingRequestsCache instance = _create();

  static PendingRequestsCache _create() {
    final cache = PendingRequestsCache();
    SessionCleanup.register(cache.clear);
    return cache;
  }

  final Future<PageData<Map<String, dynamic>>> Function(int page, int pageSize)
  _loadPage;
  final DateTime Function() _now;
  final Duration ttl;
  final int pageSize;
  final int maxPages;

  Map<String, String?>? _requestIdByReceiver;
  DateTime? _loadedAt;
  Future<Map<String, String?>>? _inFlight;
  String _loadedFor = '';
  int _generation = 0;

  static Future<PageData<Map<String, dynamic>>> _loadPageFromServer(
    int page,
    int pageSize,
  ) async {
    final response = await _client().get(
      '/connection/connection-requests/get-current-user-requests',
      queryParameters: {
        'pageNumber': page,
        'pageSize': pageSize,
        'includeSentRequests': true,
      },
    );
    final data = response.data;
    if (data is! Map<String, dynamic>) {
      return const PageData<Map<String, dynamic>>(items: [], hasNext: false);
    }
    final items = data['items'];
    final hasNext = data['hasNextPage'];
    return PageData<Map<String, dynamic>>(
      items:
          items is List ? items.whereType<Map<String, dynamic>>().toList() : [],
      hasNext: hasNext is bool && hasNext,
    );
  }

  bool get hasData => _requestIdByReceiver != null;

  bool get isFresh {
    final loadedAt = _loadedAt;
    if (_requestIdByReceiver == null || loadedAt == null) return false;
    return _now().difference(loadedAt) < ttl;
  }

  /// Receiver id to request id (the id can be unknown).
  Map<String, String?> get requestIdByReceiver =>
      Map<String, String?>.unmodifiable(_requestIdByReceiver ?? const {});

  Set<String> get pendingReceiverIds =>
      (_requestIdByReceiver ?? const <String, String?>{}).keys.toSet();

  Future<Map<String, String?>> ensureLoaded({
    required String currentUserId,
    bool force = false,
  }) {
    final sameUser = _loadedFor == currentUserId;
    if (!force && hasData && sameUser) {
      if (!isFresh) {
        unawaited(
          _load(currentUserId).then<void>((_) {}, onError: (Object _) {}),
        );
      }
      return Future<Map<String, String?>>.value(requestIdByReceiver);
    }
    return _load(currentUserId);
  }

  Future<Map<String, String?>> _load(String currentUserId) {
    return _inFlight ??= _doLoad(
      currentUserId,
    ).whenComplete(() => _inFlight = null);
  }

  Future<Map<String, String?>> _doLoad(String currentUserId) async {
    final generation = _generation;
    final result = await fetchAllPages<Map<String, dynamic>>(
      maxPages: maxPages,
      loadPage: (page) => _loadPage(page, pageSize),
    );

    if (generation != _generation) return const <String, String?>{};

    final found = <String, String?>{};
    for (final item in result.items) {
      final status = (item['status'] ?? item['Status'])?.toString();
      if (status == null || status.toUpperCase() != 'PENDING') continue;

      final senderId =
          (item['senderId'] ?? _nested(item, 'sender'))?.toString().trim();
      // Only requests sent by this user; incoming ones are not "Pending".
      if (senderId == null ||
          senderId.isEmpty ||
          (currentUserId.isNotEmpty && senderId != currentUserId)) {
        continue;
      }
      final receiverId =
          (item['receiverId'] ?? _nested(item, 'receiver'))?.toString().trim();
      if (receiverId == null || receiverId.isEmpty) continue;
      found[receiverId] = requestIdOf(item);
    }

    // A request that dropped out may have been accepted, so the connections
    // list may be missing that user.
    final before = _requestIdByReceiver;
    if (before != null &&
        _loadedFor == currentUserId &&
        before.keys.any((id) => !found.containsKey(id))) {
      ConnectionsCache.instance.invalidate();
    }

    _requestIdByReceiver = found;
    _loadedFor = currentUserId;
    _loadedAt = _now();
    return requestIdByReceiver;
  }

  static Object? _nested(Map<String, dynamic> item, String key) {
    final value = item[key];
    return value is Map ? value['id'] : null;
  }

  /// The request id of a request object or of a "create" reply.
  static String? requestIdOf(dynamic data) {
    if (data is! Map) return null;
    final nested = data['data'] ?? data['request'] ?? data['connectionRequest'];
    for (final source in [data, if (nested is Map) nested]) {
      final id =
          (source['id'] ??
                  source['Id'] ??
                  source['connectionId'] ??
                  source['requestId'])
              ?.toString()
              .trim();
      if (id != null && id.isNotEmpty && id != 'null') return id;
    }
    return null;
  }

  /// A request was just sent.
  void markPending(String receiverId, {String? requestId}) {
    final id = receiverId.trim();
    if (id.isEmpty) return;
    final map = _requestIdByReceiver ??= <String, String?>{};
    map[id] = requestId ?? map[id];
  }

  /// The request was cancelled, accepted or refused.
  void markResolved(String receiverId) {
    _requestIdByReceiver?.remove(receiverId.trim());
  }

  void invalidate() {
    _loadedAt = null;
  }

  void clear() {
    _generation++;
    _requestIdByReceiver = null;
    _loadedAt = null;
    _loadedFor = '';
    _inFlight = null;
  }
}

/// The connection count of other people, as shown on a post author's follower
/// badge. Scrolling through many photos or videos of the same few authors
/// asked the server for the same number each time; a copy younger than [ttl]
/// is returned instead. Only the response body is kept, never an error.
class ConnectionCountCache {
  ConnectionCountCache({
    Future<dynamic> Function(String userId)? load,
    DateTime Function()? now,
    this.ttl = const Duration(minutes: 1),
    this.maxEntries = 100,
  }) : _load = load ?? _loadFromServer,
       _now = now ?? DateTime.now;

  static final ConnectionCountCache instance = _create();

  static ConnectionCountCache _create() {
    final cache = ConnectionCountCache();
    SessionCleanup.register(cache.clear);
    return cache;
  }

  final Future<dynamic> Function(String userId) _load;
  final DateTime Function() _now;
  final Duration ttl;
  final int maxEntries;

  final Map<String, ({DateTime at, dynamic data})> _entries =
      <String, ({DateTime at, dynamic data})>{};
  int _generation = 0;

  static Future<dynamic> _loadFromServer(String userId) async {
    final response = await _client().get(
      '/connection/connection-requests/connection-count/$userId',
    );
    return response.data;
  }

  /// The count response of [userId]; throws when it has to be loaded and fails.
  Future<dynamic> get(String userId) async {
    final id = userId.trim();
    final cached = _entries[id];
    if (cached != null && _now().difference(cached.at) < ttl) {
      return cached.data;
    }

    final generation = _generation;
    final data = await _load(id);
    // Cleared (logout) while loading: do not keep another account's answer.
    if (generation == _generation) {
      if (_entries.length >= maxEntries) _entries.clear();
      _entries[id] = (at: _now(), data: data);
    }
    return data;
  }

  /// The user's own connections changed: their count is read again.
  void invalidate(String userId) {
    _entries.remove(userId.trim());
  }

  void clear() {
    _generation++;
    _entries.clear();
  }
}
