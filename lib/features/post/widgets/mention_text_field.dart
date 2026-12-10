import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get_it/get_it.dart';
import 'package:veryfyd/core/api/api_client.dart';
import 'package:veryfyd/core/constants/colors.dart';
import 'package:veryfyd/core/services/theme_service.dart';
import 'package:veryfyd/features/connection/models/connection_list_model.dart';
import 'package:veryfyd/features/connection/services/connections_cache.dart';
import 'package:veryfyd/shared/controllers/profanity_highlight_controller.dart';
import 'package:veryfyd/shared/image/widgets/app_image.dart';

/// Highlights validated mentions in yellow.
///
/// This controller overrides [buildTextSpan] to render mention text (@FirstName LastName)
/// with the primary yellow color when the user has been selected from the dropdown.
class MentionHighlightingController extends TextEditingController {
  /// List of validated users whose mentions should be highlighted
  List<MentionableUser> highlightedUsers = [];

  MentionHighlightingController({super.text});

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    if (highlightedUsers.isEmpty) {
      return super.buildTextSpan(context: context, style: style, withComposing: withComposing);
    }

    final spans = <InlineSpan>[];
    var remainingText = text;
    var textOffset = 0;
    final composingRange =
        withComposing && value.composing.isValid ? value.composing : null;

    // Define the highlight style (yellow/primary color, matching ClickableMentionText)
    final isDark = ThemeService.instance.isDarkMode;
    final highlightColor = isDark ? const Color(0xFFFFD54F) : const Color(0xFFE6B80B);
    final highlightStyle = (style ?? const TextStyle()).copyWith(
      color: highlightColor,
      fontWeight: FontWeight.w600,
    );

    while (remainingText.isNotEmpty) {
      // Find the earliest mention in the remaining text
      int earliestIndex = -1;
      MentionableUser? matchedUser;
      String? matchedPattern;

      for (final user in highlightedUsers) {
        final pattern = user.mentionText; // "@FirstName LastName"
        final index = remainingText.indexOf(pattern);

        if (index != -1 && (earliestIndex == -1 || index < earliestIndex)) {
          earliestIndex = index;
          matchedUser = user;
          matchedPattern = pattern;
        }
      }

      if (earliestIndex == -1 || matchedUser == null || matchedPattern == null) {
        // No more mentions found - add remaining text as plain
        if (remainingText.isNotEmpty) {
          spans.add(
            ProfanityHighlightController.buildHighlightedSpan(
              text: remainingText,
              style: style,
              composingRange: composingRange,
              textOffset: textOffset,
              flagProfanity: false,
            ),
          );
        }
        break;
      }

      // Add text before the mention as plain text
      if (earliestIndex > 0) {
        spans.add(
          ProfanityHighlightController.buildHighlightedSpan(
            text: remainingText.substring(0, earliestIndex),
            style: style,
            composingRange: composingRange,
            textOffset: textOffset,
            flagProfanity: false,
          ),
        );
      }

      // Add the mention with highlight style
      spans.add(
        ProfanityHighlightController.buildHighlightedSpan(
          text: matchedPattern,
          style: highlightStyle,
          composingRange: composingRange,
          textOffset: textOffset + earliestIndex,
          flagProfanity: false,
        ),
      );

      // Move past the matched pattern
      textOffset += earliestIndex + matchedPattern.length;
      remainingText = remainingText.substring(earliestIndex + matchedPattern.length);
    }

    return TextSpan(style: style, children: spans);
  }
}

/// A user that can be mentioned in a post
class MentionableUser {
  final String id;
  final String firstName;
  final String lastName;
  final String? profilePic;
  final bool isEveryone;
  final List<String> memberIds;

  MentionableUser({
    required this.id,
    required this.firstName,
    required this.lastName,
    this.profilePic,
    this.isEveryone = false,
    this.memberIds = const [],
  });

  static const String everyoneId = '__everyone__';

  String get fullName {
    if (isEveryone) return 'everyone';
    return '$firstName $lastName'.trim();
  }

  /// The mention text as it appears in the content (e.g., "@John Doe")
  String get mentionText => '@$fullName';

  List<String> get expandedMentionIds {
    if (!isEveryone) return [id];

    final seen = <String>{};
    final flattened = <String>[];
    for (final memberId in memberIds) {
      final normalized = memberId.trim();
      if (normalized.isEmpty || !seen.add(normalized)) continue;
      flattened.add(normalized);
    }
    return flattened;
  }

  factory MentionableUser.everyone(Iterable<Connection> connections) {
    final memberIds =
        connections
            .where((connection) => !connection.shouldBeHidden)
            .map((connection) => connection.userId.trim())
            .where((id) => id.isNotEmpty)
            .toList();

    return MentionableUser(
      id: everyoneId,
      firstName: 'everyone',
      lastName: '',
      isEveryone: true,
      memberIds: memberIds,
    );
  }

  factory MentionableUser.fromJson(Map<String, dynamic> json) {
    return MentionableUser(
      id: json['id']?.toString() ?? '',
      firstName: json['firstName']?.toString() ?? '',
      lastName: json['lastName']?.toString() ?? '',
      profilePic: json['profile']?['profilePic']?.toString(),
    );
  }

  factory MentionableUser.fromConnection(Connection connection) {
    return MentionableUser(
      id: connection.userId,
      firstName: connection.firstName,
      lastName: connection.lastName,
      profilePic: connection.profilePic.isNotEmpty ? connection.profilePic : null,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MentionableUser && runtimeType == other.runtimeType && id == other.id;

  @override
  int get hashCode => id.hashCode;
}

/// Text field with @mention support and yellow highlighting for validated mentions.
///
/// Uses [MentionHighlightingController] to render validated mentions in yellow (primary color)
/// matching the styling in [ClickableMentionText] used for post cards.
class MentionTextField extends StatefulWidget {
  /// Controller for the text field. Must be a [MentionHighlightingController]
  /// for mention highlighting to work.
  final MentionHighlightingController controller;
  final String hintText;
  final bool enabled;
  final List<String> mentionedUserIds;
  final ValueChanged<List<String>> onMentionedUsersChanged;

  const MentionTextField({
    super.key,
    required this.controller,
    required this.mentionedUserIds,
    required this.onMentionedUsersChanged,
    this.hintText = 'Share your thoughts ...',
    this.enabled = true,
  });

  @override
  State<MentionTextField> createState() => _MentionTextFieldState();
}

class _MentionTextFieldState extends State<MentionTextField> {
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
  bool _isLoadingConnections = false;
  bool _connectionLoadFailed = false;

  // Track selected users for ID synchronization (Fix #1)
  final List<MentionableUser> _selectedUsers = [];

  @override
  void initState() {
    super.initState();
    _apiClient = GetIt.instance<ApiClient>();
    widget.controller.addListener(_onTextChanged);
    // Initialize _selectedUsers from controller's existing highlightedUsers
    // This preserves yellow highlighting for existing mentions when editing posts
    if (widget.controller.highlightedUsers.isNotEmpty) {
      _selectedUsers.addAll(widget.controller.highlightedUsers);
    }
    // Pre-load connections for faster search
    _loadConnections();
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onTextChanged);
    _debounceTimer?.cancel();
    super.dispose();
  }

  /// Loads all connections with pagination support (Fix #2)
  Future<void> _loadConnections({bool forceRetry = false}) async {
    if (_isLoadingConnections) return;
    if (_cachedConnections != null && !forceRetry) return;

    _isLoadingConnections = true;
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
    } finally {
      _isLoadingConnections = false;
    }
  }

  void _onTextChanged() {
    final text = widget.controller.text;
    final selection = widget.controller.selection;

    // Fix #1: Sync mentioned user IDs with actual text content
    _syncMentionedUsers(text);

    if (!selection.isValid || selection.baseOffset != selection.extentOffset) {
      _removeOverlay();
      return;
    }

    final cursorPos = selection.baseOffset;

    // Find @ symbol before cursor (Fix #3: Allow spaces for "First Last" names)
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

      // Fix #3: Allow spaces in query (up to 50 chars, reasonable for full names)
      // Only stop if we hit a double space or newline
      if (query.length <= 50 && !query.contains('  ') && !query.contains('\n')) {
        _mentionStartIndex = atIndex;
        _currentMentionQuery = query;
        _searchUsers(query);
        return;
      }
    }

    _clearMentionState();
  }

  /// Fix #1: Synchronize mentioned user IDs with actual text content
  /// Removes IDs for users whose mention text has been deleted.
  /// Also syncs the controller's highlightedUsers for real-time yellow highlighting.
  void _syncMentionedUsers(String text) {
    if (_selectedUsers.isEmpty) return;

    final List<MentionableUser> stillPresent = [];
    for (final user in _selectedUsers) {
      // Check if the mention text still exists in the content
      if (text.contains(user.mentionText)) {
        stillPresent.add(user);
      }
    }

    // Only update if there's a change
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

  /// Syncs _selectedUsers with the controller's highlightedUsers list
  /// to enable real-time yellow highlighting of validated mentions.
  void _syncControllerHighlightedUsers() {
    widget.controller.highlightedUsers = List.from(_selectedUsers);
  }

  /// Helper to compare two lists for equality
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

  /// Check if the query matches a completed mention (selected user name + extra text)
  /// or if the query contains a space followed by text that doesn't match any user.
  /// Returns true if we should skip the search because this is text after a completed mention
  /// or the user has typed a space followed by non-mention text.
  bool _isTextAfterCompletedMention(String query) {
    // Case 1: Query starts with a completed mention's full name followed by extra text
    for (final user in _selectedUsers) {
      final fullName = user.fullName;
      // If query starts with the user's full name followed by a space and more text,
      // it means the user is typing after a completed mention
      if (query.length > fullName.length + 1 &&
          query.startsWith(fullName) &&
          query[fullName.length] == ' ') {
        return true;
      }
    }

    // Case 2: Query contains a space followed by text that doesn't match any potential user
    // This handles the case where user types partial name, then space + random text
    // e.g., "@Gwen De G dfdfdfdf" - "dfdfdfdf" after space indicates non-mention text
    if (query.contains(' ')) {
      final queryLower = query.toLowerCase();
      final connections = _cachedConnections ?? [];

      // Check if the full query could still be a valid partial match for any connection's name
      final hasValidMatch = connections.any((connection) {
        final fullName = connection.fullName.toLowerCase();
        return fullName.startsWith(queryLower) || fullName.contains(queryLower);
      });

      // If no connections match the query with spaces, it means the user is typing
      // regular text after an invalid/broken mention attempt
      if (!hasValidMatch) {
        return true;
      }

      // Case 3: Query has multiple spaces - check if it looks like "broken mention + extra words"
      // e.g., "@John D abc " - after deleting from "@John Doe" and typing " abc "
      // Count spaces in the query
      final spaceCount = ' '.allMatches(query).length;
      if (spaceCount >= 2) {
        // If there are 2+ spaces and no exact prefix match, likely broken mention + extra text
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
    // Cancel any existing debounce timer
    _debounceTimer?.cancel();

    // Check if this is text typed after a completed mention - don't search in that case
    if (_isTextAfterCompletedMention(query)) {
      _clearMentionState();
      return;
    }

    // Fix #6: Retry loading connections if previous attempt failed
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

    // Show loading state
    setState(() => _isSearching = true);
    _showOverlay();

    // Debounce the search by 300ms (matching connection request page pattern)
    _debounceTimer = Timer(const Duration(milliseconds: 300), () {
      _fetchConnections(query);
    });
  }

  Future<void> _fetchConnections(String query) async {
    // Increment request ID to track this specific request
    final requestId = ++_searchRequestId;

    if (!mounted) return;

    try {
      // Load connections if not already loaded
      if (_cachedConnections == null) {
        await _loadConnections();
      }

      // Only update UI if this is still the latest request
      if (!mounted || requestId != _searchRequestId) return;

      final connections = _cachedConnections ?? [];
      final queryLower = query.toLowerCase();

      // Filter connections by search query
      final filteredConnections =
          connections.where((connection) {
            final fullName = connection.fullName.toLowerCase();
            final firstName = connection.firstName.toLowerCase();
            final lastName = connection.lastName.toLowerCase();
            final email = connection.email.toLowerCase();

            // Match by full name, first name, last name, or email
            return fullName.contains(queryLower) ||
                firstName.contains(queryLower) ||
                lastName.contains(queryLower) ||
                email.contains(queryLower);
          }).toList();

      // Convert to MentionableUser list
      final users =
          filteredConnections
              .take(8) // Limit to 8 results for dropdown
              .map((c) => MentionableUser.fromConnection(c))
              .toList();

      final includeEveryone =
          connections.isNotEmpty &&
          ('everyone'.contains(queryLower) || queryLower.isEmpty);
      if (includeEveryone) {
        users.insert(0, MentionableUser.everyone(connections));
      }

      // Cache the results
      _searchCache[query.toLowerCase()] = users;

      // Limit cache size to prevent memory issues
      if (_searchCache.length > 50) {
        _searchCache.remove(_searchCache.keys.first);
      }

      // Only update if still the latest request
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

  /// Fix #5 & #7: Simplified - removed overlay in favor of inline widget
  /// The inline approach is safer and works better within the Stack layout
  /// used by CreatePostPage and EditPostPage
  void _showOverlay() {
    // Trigger rebuild to show inline suggestions list
    if (mounted) {
      setState(() {});
    }
  }

  Widget _buildSuggestionsList() {
    if (_isSearching) {
      return const Padding(
        padding: EdgeInsets.all(16),
        child: Center(
          child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)),
        ),
      );
    }

    if (_searchResults.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(16),
        child: Text('No users found', style: TextStyle(color: AppColors.getTextSecondary(context))),
      );
    }

    return ConstrainedBox(
      constraints: const BoxConstraints(maxHeight: 200),
      child: ListView.builder(
        shrinkWrap: true,
        padding: EdgeInsets.zero,
        itemCount: _searchResults.length,
        itemBuilder: (context, index) {
          final user = _searchResults[index];
          return _buildUserTile(user);
        },
      ),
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
                    user.firstName.isNotEmpty ? user.firstName[0].toUpperCase() : '?',
                    style: TextStyle(color: AppColors.getTextSecondary(context), fontSize: 12),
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
    final afterMention = text.substring(_mentionStartIndex + _currentMentionQuery.length + 1);

    // Fix #1: Track selected user for ID synchronization BEFORE text change
    // This ensures highlighting is applied when buildTextSpan is called
    if (!_selectedUsers.contains(user)) {
      _selectedUsers.add(user);
    }
    _syncControllerHighlightedUsers();

    // Insert the user's name with trailing space for easy continuation
    final mentionWithSpace = '${user.mentionText} ';
    final newText = '$beforeMention$mentionWithSpace$afterMention';
    widget.controller.text = newText;

    // Move cursor immediately after the inserted mention (including trailing space)
    final newCursorPos = beforeMention.length + mentionWithSpace.length;
    widget.controller.selection = TextSelection.collapsed(offset: newCursorPos);

    final updatedIds = _buildExpandedMentionedUserIds();
    if (!_listEquals(updatedIds, widget.mentionedUserIds)) {
      widget.onMentionedUsersChanged(updatedIds);
    }

    _clearMentionState();
  }

  /// Fix #5: Simplified - no longer using overlay, just trigger rebuild
  void _removeOverlay() {
    // No-op: overlay removed in favor of inline widget
    // Kept for API compatibility with _clearMentionState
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: TextField(
            controller: widget.controller,
            decoration: InputDecoration(
              hintText: widget.hintText,
              border: InputBorder.none,
              hintStyle: TextStyle(color: AppColors.getTextHint(context)),
              contentPadding: const EdgeInsets.only(left: 16, right: 16, top: 16, bottom: 16),
            ),
            enabled: widget.enabled,
            maxLines: null,
            expands: true,
            textAlignVertical: TextAlignVertical.top,
            keyboardType: TextInputType.multiline,
            style: TextStyle(fontSize: 16, color: AppColors.getTextPrimary(context)),
          ),
        ),
        // Fix #7: Inline dropdown (removed duplicate overlay approach)
        if (_mentionStartIndex >= 0)
          Material(
            elevation: 4,
            borderRadius: BorderRadius.circular(8),
            color: AppColors.getCardSurface(context),
            child: _buildSuggestionsList(),
          ),
      ],
    );
  }
}
