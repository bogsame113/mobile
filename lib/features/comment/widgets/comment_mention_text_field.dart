import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get_it/get_it.dart';
import 'package:veryfyd/core/api/api_client.dart';
import 'package:veryfyd/core/constants/colors.dart';
import 'package:veryfyd/features/connection/models/connection_list_model.dart';
import 'package:veryfyd/features/connection/services/connections_cache.dart';
import 'package:veryfyd/features/post/widgets/mention_text_field.dart';
import 'package:veryfyd/shared/image/widgets/app_image.dart';

/// A compact mention-enabled text field for comments and replies.
///
/// Uses [MentionHighlightingController] for yellow highlighting of validated mentions.
/// Shows mention suggestions in an overlay positioned above the keyboard.
class CommentMentionTextField extends StatefulWidget {
  /// Controller for the text field. Must be a [MentionHighlightingController]
  /// for mention highlighting to work.
  final MentionHighlightingController controller;
  final FocusNode? focusNode;
  final String hintText;
  final bool enabled;
  final List<String> mentionedUserIds;
  final ValueChanged<List<String>> onMentionedUsersChanged;
  final VoidCallback? onSubmitted;
  final InputDecoration? decoration;

  const CommentMentionTextField({
    super.key,
    required this.controller,
    required this.mentionedUserIds,
    required this.onMentionedUsersChanged,
    this.focusNode,
    this.hintText = 'Write a comment...',
    this.enabled = true,
    this.onSubmitted,
    this.decoration,
  });

  @override
  State<CommentMentionTextField> createState() =>
      _CommentMentionTextFieldState();
}

class _CommentMentionTextFieldState extends State<CommentMentionTextField> {
  late final ApiClient _apiClient;

  List<MentionableUser> _searchResults = [];
  bool _isSearching = false;
  String _currentMentionQuery = '';
  int _mentionStartIndex = -1;

  // Cache for faster subsequent searches
  final Map<String, List<MentionableUser>> _searchCache = {};

  // Track the latest search request to handle race conditions
  int _searchRequestId = 0;

  // Debounce timer for search
  Timer? _debounceTimer;

  // Cached connections list
  List<Connection>? _cachedConnections;
  // The load in progress, shared by everyone who asks while it runs.
  Future<void>? _connectionsLoad;
  bool _connectionLoadFailed = false;

  // Track selected users for ID synchronization
  final List<MentionableUser> _selectedUsers = [];

  // Overlay for suggestions
  OverlayEntry? _overlayEntry;
  final LayerLink _layerLink = LayerLink();

  @override
  void initState() {
    super.initState();
    _apiClient = GetIt.instance<ApiClient>();
    widget.controller.addListener(_onTextChanged);
    // Initialize _selectedUsers from controller's existing highlightedUsers
    if (widget.controller.highlightedUsers.isNotEmpty) {
      _selectedUsers.addAll(widget.controller.highlightedUsers);
    }
    // Connections are only needed for @mention suggestions, so they are loaded
    // the first time an @ is typed (see _searchUsers), not when the box opens.
  }

  @override
  void didUpdateWidget(CommentMentionTextField oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Sync _selectedUsers when controller's highlightedUsers changes externally (e.g., edit mode)
    final controllerUsers = widget.controller.highlightedUsers;
    if (controllerUsers.isNotEmpty) {
      // Merge controller users with local selected users (handles edit mode initialization
      // and preserves any new mentions added during the session)
      for (final user in controllerUsers) {
        if (!_selectedUsers.any((u) => u.id == user.id)) {
          _selectedUsers.add(user);
        }
      }
    } else if (controllerUsers.isEmpty && _selectedUsers.isNotEmpty) {
      // Controller was cleared (e.g., cancel edit), clear local state too
      _selectedUsers.clear();
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onTextChanged);
    _debounceTimer?.cancel();
    _removeOverlay();
    super.dispose();
  }

  /// Loads all connections with pagination support. Callers that ask while a
  /// load runs wait for that same load.
  Future<void> _loadConnections({bool forceRetry = false}) {
    final inFlight = _connectionsLoad;
    if (inFlight != null) return inFlight;
    if (_cachedConnections != null && !forceRetry) return Future<void>.value();

    final load = _runConnectionsLoad(forceRetry: forceRetry);
    _connectionsLoad = load;
    unawaited(
      load.whenComplete(() {
        if (identical(_connectionsLoad, load)) _connectionsLoad = null;
      }),
    );
    return load;
  }

  Future<void> _runConnectionsLoad({required bool forceRetry}) async {
    _connectionLoadFailed = false;

    try {
      // Shared with every other box and screen: not loaded again while the
      // copy is fresh, and one load for everyone who asks at the same time.
      final allConnections = await ConnectionsCache.instance.ensureLoaded(
        force: forceRetry,
      );

      _cachedConnections =
          allConnections.where((c) => !c.shouldBeHidden).toList();
    } catch (_) {
      _connectionLoadFailed = true;
    }
  }

  void _onTextChanged() {
    final text = widget.controller.text;
    final selection = widget.controller.selection;

    // Sync _selectedUsers from controller's highlightedUsers if they were set externally (edit mode)
    // This handles the case where highlightedUsers is set after initState (e.g., in postFrameCallback)
    _syncFromControllerHighlightedUsers();

    // Sync mentioned user IDs with actual text content
    _syncMentionedUsers(text);

    if (!selection.isValid || selection.baseOffset != selection.extentOffset) {
      _removeOverlay();
      return;
    }

    final cursorPos = selection.baseOffset;

    // Find @ symbol before cursor
    int atIndex = -1;
    for (int i = cursorPos - 1; i >= 0; i--) {
      final char = text[i];
      if (char == '@') {
        // Check if @ is at start or preceded by whitespace/newline
        if (i == 0 || text[i - 1] == ' ' || text[i - 1] == '\n') {
          atIndex = i;
        }
        break;
      }
      // Stop at newline but allow spaces within the mention query
      if (char == '\n') {
        break;
      }
    }

    if (atIndex >= 0) {
      final query = text.substring(atIndex + 1, cursorPos);

      // Allow spaces in query (up to 50 chars, reasonable for full names)
      if (query.length <= 50 &&
          !query.contains('  ') &&
          !query.contains('\n')) {
        _mentionStartIndex = atIndex;
        _currentMentionQuery = query;
        _searchUsers(query);
        return;
      }
    }

    _clearMentionState();
  }

  /// Synchronize mentioned user IDs with actual text content
  void _syncMentionedUsers(String text) {
    if (_selectedUsers.isEmpty) return;

    final List<MentionableUser> stillPresent = [];
    for (final user in _selectedUsers) {
      if (text.contains(user.mentionText)) {
        stillPresent.add(user);
      }
    }

    if (stillPresent.length != _selectedUsers.length) {
      _selectedUsers.clear();
      _selectedUsers.addAll(stillPresent);

      // Sync with controller for highlighting
      _syncControllerHighlightedUsers();

      // Notify parent of the updated IDs
      final updatedIds = _buildExpandedMentionedUserIds();
      if (!_listEquals(updatedIds, widget.mentionedUserIds)) {
        widget.onMentionedUsersChanged(updatedIds);
      }
    }
  }

  void _syncControllerHighlightedUsers() {
    widget.controller.highlightedUsers = List.from(_selectedUsers);
  }

  /// Sync _selectedUsers from controller's highlightedUsers if they were set externally.
  /// This handles edit mode where highlightedUsers is set after initState.
  void _syncFromControllerHighlightedUsers() {
    final controllerUsers = widget.controller.highlightedUsers;
    if (controllerUsers.isEmpty) return;

    // Add any controller users that aren't already in _selectedUsers
    for (final user in controllerUsers) {
      if (!_selectedUsers.any((u) => u.id == user.id)) {
        _selectedUsers.add(user);
      }
    }
  }

  bool _listEquals<T>(List<T> a, List<T> b) {
    if (a.length != b.length) return false;
    for (int i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  List<String> _buildExpandedMentionedUserIds() {
    final seen = <String>{};
    final mentionedIds = <String>[];
    for (final user in _selectedUsers) {
      for (final id in user.expandedMentionIds) {
        if (seen.add(id)) {
          mentionedIds.add(id);
        }
      }
    }
    return mentionedIds;
  }

  bool _isTextAfterCompletedMention(String query) {
    for (final user in _selectedUsers) {
      final fullName = user.fullName;
      if (query.length > fullName.length + 1 &&
          query.startsWith(fullName) &&
          query[fullName.length] == ' ') {
        return true;
      }
    }

    // Connections are still on their way (first @ of this box): the names to
    // check against are not known yet, so the query is not called finished.
    if (_cachedConnections == null && !_connectionLoadFailed) return false;

    if (query.contains(' ')) {
      final queryLower = query.toLowerCase();
      final connections = _cachedConnections ?? [];

      final hasValidMatch = connections.any((connection) {
        final fullName = connection.fullName.toLowerCase();
        return fullName.startsWith(queryLower) || fullName.contains(queryLower);
      });

      if (!hasValidMatch) {
        return true;
      }

      final spaceCount = ' '.allMatches(query).length;
      if (spaceCount >= 2) {
        final hasPrefixMatch = connections.any((connection) {
          final fullName = connection.fullName.toLowerCase();
          return fullName.startsWith(queryLower);
        });

        if (!hasPrefixMatch) {
          return true;
        }
      }
    }

    return false;
  }

  void _searchUsers(String query) {
    _debounceTimer?.cancel();

    // First @ in this box: start the (shared, cached) connections load now so
    // it runs while the debounce below waits.
    if (_cachedConnections == null &&
        _connectionsLoad == null &&
        !_connectionLoadFailed) {
      _loadConnections();
    }

    if (_isTextAfterCompletedMention(query)) {
      _clearMentionState();
      return;
    }

    if (_connectionLoadFailed && _cachedConnections == null) {
      _loadConnections(forceRetry: true);
    }

    // Check cache first for instant results
    final cachedResults = _searchCache[query.toLowerCase()];
    if (cachedResults != null) {
      setState(() {
        _searchResults = cachedResults;
        _isSearching = false;
      });
      _showOverlay();
      return;
    }

    setState(() => _isSearching = true);
    _showOverlay();

    // Debounce the search by 300ms
    _debounceTimer = Timer(const Duration(milliseconds: 300), () {
      _fetchConnections(query);
    });
  }

  Future<void> _fetchConnections(String query) async {
    final requestId = ++_searchRequestId;

    if (!mounted) return;

    try {
      if (_cachedConnections == null) {
        await _loadConnections();
        if (!mounted || requestId != _searchRequestId) return;
        // The names were not known when this query was typed: check it again.
        if (_cachedConnections != null && _isTextAfterCompletedMention(query)) {
          _clearMentionState();
          return;
        }
      }

      if (!mounted || requestId != _searchRequestId) return;

      final connections = _cachedConnections ?? [];
      final queryLower = query.toLowerCase();

      final filteredConnections =
          connections.where((connection) {
            final fullName = connection.fullName.toLowerCase();
            final firstName = connection.firstName.toLowerCase();
            final lastName = connection.lastName.toLowerCase();
            final email = connection.email.toLowerCase();

            return fullName.contains(queryLower) ||
                firstName.contains(queryLower) ||
                lastName.contains(queryLower) ||
                email.contains(queryLower);
          }).toList();

      final users =
          filteredConnections
              .take(8)
              .map((c) => MentionableUser.fromConnection(c))
              .toList();

      final includeEveryone =
          connections.isNotEmpty &&
          ('everyone'.contains(queryLower) || queryLower.isEmpty);
      if (includeEveryone) {
        users.insert(0, MentionableUser.everyone(connections));
      }

      // Without a connections list the empty answer is not worth keeping.
      if (_cachedConnections != null) {
        _searchCache[query.toLowerCase()] = users;
      }

      if (_searchCache.length > 50) {
        _searchCache.remove(_searchCache.keys.first);
      }

      if (requestId != _searchRequestId) return;

      setState(() {
        _searchResults = users;
        _isSearching = false;
      });

      _showOverlay();
    } catch (_) {
      if (mounted && requestId == _searchRequestId) {
        setState(() => _isSearching = false);
      }
    }
  }

  void _showOverlay() {
    _removeOverlay();

    if (_mentionStartIndex < 0) return;

    // Calculate horizontal offset to align overlay with screen edge
    // The overlay follows the TextField, so we need to offset it left by the TextField's x position
    final RenderBox? renderBox = context.findRenderObject() as RenderBox?;
    final double offsetX =
        renderBox != null ? -renderBox.localToGlobal(Offset.zero).dx : 0;

    _overlayEntry = OverlayEntry(
      builder:
          (context) => Positioned(
            width: MediaQuery.of(context).size.width,
            child: CompositedTransformFollower(
              link: _layerLink,
              showWhenUnlinked: false,
              // Anchor follower's bottom-left to target's top-left
              // This positions the dropdown directly above the input with no gap
              targetAnchor: Alignment.topLeft,
              followerAnchor: Alignment.bottomLeft,
              offset: Offset(offsetX, 0),
              child: Material(
                elevation: 4,
                borderRadius: BorderRadius.circular(8),
                color: AppColors.getCardSurface(context),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 200),
                  child: _buildSuggestionsList(),
                ),
              ),
            ),
          ),
    );

    Overlay.of(context).insert(_overlayEntry!);
  }

  void _removeOverlay() {
    _overlayEntry?.remove();
    _overlayEntry = null;
  }

  Widget _buildSuggestionsList() {
    if (_isSearching) {
      return const Padding(
        padding: EdgeInsets.all(16),
        child: Center(
          child: SizedBox(
            width: 20,
            height: 20,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
      );
    }

    if (_searchResults.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(16),
        child: Text(
          'No users found',
          style: TextStyle(color: AppColors.getTextSecondary(context)),
        ),
      );
    }

    return ListView.builder(
      shrinkWrap: true,
      padding: EdgeInsets.zero,
      itemCount: _searchResults.length,
      itemBuilder: (context, index) {
        final user = _searchResults[index];
        return _buildUserTile(user);
      },
    );
  }

  Widget _buildUserTile(MentionableUser user) {
    return InkWell(
      onTap: () => _selectUser(user),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(
          children: [
            if (user.isEveryone)
              CircleAvatar(
                radius: 16,
                backgroundColor: AppColors.getSurface(context),
                child: Icon(
                  Icons.campaign_rounded,
                  size: 16,
                  color: AppColors.getPrimary(context),
                ),
              )
            else
              AppImage(
                containerName: 'user',
                fileId: user.profilePic ?? '',
                width: 32,
                height: 32,
                shape: ImageShape.circle,
                rendition: 'thumb',
                noImageUrl: 'assets/images/no-profile-pic.png',
                placeholder: CircleAvatar(
                  radius: 16,
                  backgroundColor: AppColors.getSurface(context),
                  child: Text(
                    user.firstName.isNotEmpty
                        ? user.firstName[0].toUpperCase()
                        : '?',
                    style: TextStyle(
                      color: AppColors.getTextSecondary(context),
                      fontSize: 12,
                    ),
                  ),
                ),
              ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    user.mentionText,
                    style: TextStyle(
                      color: AppColors.getTextPrimary(context),
                      fontWeight: FontWeight.w600,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (user.isEveryone)
                    Text(
                      'Mention all your connections',
                      style: TextStyle(
                        color: AppColors.getTextSecondary(context),
                        fontSize: 12,
                      ),
                      overflow: TextOverflow.ellipsis,
                    )
                  else
                    Text(
                      user.fullName,
                      style: TextStyle(
                        color: AppColors.getTextSecondary(context),
                        fontSize: 12,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _selectUser(MentionableUser user) {
    final text = widget.controller.text;
    final beforeMention = text.substring(0, _mentionStartIndex);
    final afterMention = text.substring(
      _mentionStartIndex + _currentMentionQuery.length + 1,
    );

    // Track selected user for ID synchronization BEFORE text change
    if (!_selectedUsers.contains(user)) {
      _selectedUsers.add(user);
    }
    _syncControllerHighlightedUsers();

    // Insert the user's name with trailing space
    final mentionWithSpace = '${user.mentionText} ';
    final newText = '$beforeMention$mentionWithSpace$afterMention';
    widget.controller.text = newText;

    // Move cursor immediately after the inserted mention
    final newCursorPos = beforeMention.length + mentionWithSpace.length;
    widget.controller.selection = TextSelection.collapsed(offset: newCursorPos);

    final updatedIds = _buildExpandedMentionedUserIds();
    if (!_listEquals(updatedIds, widget.mentionedUserIds)) {
      widget.onMentionedUsersChanged(updatedIds);
    }

    _clearMentionState();
  }

  void _clearMentionState() {
    _removeOverlay();
    if (mounted) {
      setState(() {
        _searchResults = [];
        _mentionStartIndex = -1;
        _currentMentionQuery = '';
      });
    } else {
      _searchResults = [];
      _mentionStartIndex = -1;
      _currentMentionQuery = '';
    }
  }

  @override
  Widget build(BuildContext context) {
    return CompositedTransformTarget(
      link: _layerLink,
      child: TextField(
        controller: widget.controller,
        focusNode: widget.focusNode,
        decoration:
            widget.decoration ??
            InputDecoration(
              hintText: widget.hintText,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(24.0),
              ),
            ),
        onSubmitted: (_) => widget.onSubmitted?.call(),
        enabled: widget.enabled,
        style: TextStyle(color: AppColors.getTextPrimary(context)),
      ),
    );
  }
}
