import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../models/api_reaction_model.dart';
import '../../models/reaction_model.dart';
import '../../bloc/reaction_bloc.dart';
import '../../bloc/reaction_event.dart';
import '../../bloc/reaction_state.dart';
import 'new_animated_reaction_box.dart';

class NewAnimatedReactionButton extends StatefulWidget {
  final String contentId;
  final String contentType;
  final String? currentReactionId;
  final Function(String contentId, String? reactionId) onReactionSelected;
  final bool Function(String contentId, String? reactionId)? canSelectReaction;
  final String label;
  final bool centerPopup;
  final bool compact;
  final bool alignPopupRight;

  const NewAnimatedReactionButton({
    super.key,
    required this.contentId,
    required this.contentType,
    required this.onReactionSelected,
    this.canSelectReaction,
    this.currentReactionId,
    this.label = 'React',
    this.centerPopup = false,
    this.compact = false,
    this.alignPopupRight = false,
  });

  @override
  State<NewAnimatedReactionButton> createState() =>
      _NewAnimatedReactionButtonState();
}

class _NewAnimatedReactionButtonState extends State<NewAnimatedReactionButton>
    with TickerProviderStateMixin {
  OverlayEntry? _overlayEntry;
  final LayerLink _layerLink = LayerLink();
  bool _isLongPressed = false;
  String? _currentReactionId;
  List<ApiReaction> _availableReactions = [];

  // Animation controllers
  late AnimationController _scaleController;
  late Animation<double> _scaleAnimation;

  // Long press animation
  late AnimationController _longPressController;
  late Animation<double> _longPressAnimation;

  @override
  void initState() {
    super.initState();
    _currentReactionId = widget.currentReactionId;

    // Initialize scale animation for button press effect
    _scaleController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 200),
    );

    _scaleAnimation = Tween<double>(begin: 1.0, end: 0.9).animate(
      CurvedAnimation(parent: _scaleController, curve: Curves.easeInOut),
    );

    // Initialize long press animation
    _longPressController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 150),
    );

    _longPressAnimation = Tween<double>(begin: 1.0, end: 0.85).animate(
      CurvedAnimation(parent: _longPressController, curve: Curves.easeInOut),
    );

    // Load available reactions when the widget initializes. The bloc keeps the
    // catalog and does not announce it again while it is fresh, so a button
    // built later reads it from the bloc's state instead of waiting for an
    // event that never comes.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final hydrated = _buildApiReactionsFromBlocState();
      if (hydrated.isNotEmpty) {
        setState(() {
          _availableReactions = hydrated;
        });
      }
      context.read<ReactionBloc>().add(const LoadNewAvailableReactionsEvent());
    });
  }

  @override
  void didUpdateWidget(NewAnimatedReactionButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.currentReactionId != oldWidget.currentReactionId) {
      setState(() {
        _currentReactionId = widget.currentReactionId;
      });
    }
  }

  @override
  void dispose() {
    _removeOverlay();
    _scaleController.dispose();
    _longPressController.dispose();
    super.dispose();
  }

  void _removeOverlay() {
    _overlayEntry?.remove();
    _overlayEntry = null;
  }

  void _showReactionSelector() {
    if (_overlayEntry != null) {
      _removeOverlay();
      return;
    }

    if (_availableReactions.isEmpty) {
      final hydrated = _buildApiReactionsFromBlocState();
      if (hydrated.isNotEmpty) {
        setState(() {
          _availableReactions = hydrated;
        });
      } else {
        context.read<ReactionBloc>().add(
          const LoadNewAvailableReactionsEvent(),
        );
        return;
      }
    }

    if (widget.centerPopup) {
      // For centered popups, keep vertical tracking to the button but pin
      // the popup horizontally to the screen center.
      final renderBox = context.findRenderObject() as RenderBox;
      final buttonWidth = renderBox.size.width;
      final buttonTopCenterGlobal = renderBox.localToGlobal(
        Offset(buttonWidth / 2, 0),
      );
      final screenWidth = MediaQuery.of(context).size.width;

      // Shift follower so its center aligns with screen center.
      final horizontalOffset = (screenWidth / 2) - buttonTopCenterGlobal.dx;

      _overlayEntry = OverlayEntry(
        builder:
            (context) => Stack(
              children: [
                Positioned.fill(
                  child: GestureDetector(
                    onTap: _removeOverlay,
                    behavior: HitTestBehavior.translucent,
                  ),
                ),
                CompositedTransformFollower(
                  link: _layerLink,
                  showWhenUnlinked: false,
                  targetAnchor: Alignment.topCenter,
                  followerAnchor: Alignment.bottomCenter,
                  offset: Offset(horizontalOffset, -10),
                  child: Material(
                    color: Colors.transparent,
                    child: NewAnimatedReactionBox(
                      contentId: widget.contentId,
                      contentType: widget.contentType,
                      availableReactions: _availableReactions,
                      onReactionSelected: (contentId, reactionId) {
                        _handleReactionSelected(contentId, reactionId);
                        _removeOverlay();
                      },
                      getGifForReaction: _getGifForReaction,
                    ),
                  ),
                ),
              ],
            ),
      );
    } else {
      // For button-anchored popups, use CompositedTransformFollower.
      // On fullscreen right-side controls, keep the popup fully visible by
      // right-aligning it to the button.
      final targetAnchor =
          widget.alignPopupRight ? Alignment.topRight : Alignment.topCenter;
      final followerAnchor =
          widget.alignPopupRight
              ? Alignment.bottomRight
              : Alignment.bottomCenter;
      _overlayEntry = OverlayEntry(
        builder:
            (context) => Stack(
              children: [
                Positioned.fill(
                  child: GestureDetector(
                    onTap: _removeOverlay,
                    behavior: HitTestBehavior.translucent,
                  ),
                ),
                CompositedTransformFollower(
                  link: _layerLink,
                  showWhenUnlinked: false,
                  targetAnchor: targetAnchor,
                  followerAnchor: followerAnchor,
                  offset: const Offset(0, -10),
                  child: Material(
                    color: Colors.transparent,
                    child: NewAnimatedReactionBox(
                      contentId: widget.contentId,
                      contentType: widget.contentType,
                      availableReactions: _availableReactions,
                      onReactionSelected: (contentId, reactionId) {
                        _handleReactionSelected(contentId, reactionId);
                        _removeOverlay();
                      },
                      getGifForReaction: _getGifForReaction,
                    ),
                  ),
                ),
              ],
            ),
      );
    }

    Overlay.of(context).insert(_overlayEntry!);
  }

  void _handleReactionSelected(String contentId, String? reactionId) {
    if (widget.canSelectReaction?.call(contentId, reactionId) == false) {
      widget.onReactionSelected(contentId, reactionId);
      setState(() {
        _currentReactionId = widget.currentReactionId;
      });
      return;
    }

    setState(() {
      _currentReactionId = reactionId;
    });
    widget.onReactionSelected(contentId, reactionId);
  }

  void _toggleLike() {
    final likeReactionId = _resolveLikeReactionId();
    if (likeReactionId == null || likeReactionId.isEmpty) {
      context.read<ReactionBloc>().add(const LoadNewAvailableReactionsEvent());
      return;
    }

    // Find the like reaction from available reactions
    // If there's an existing reaction, remove it
    if (_currentReactionId != null && _currentReactionId!.isNotEmpty) {
      _handleReactionSelected(widget.contentId, null);
    } else {
      // If no reaction exists, add a like reaction
      _handleReactionSelected(widget.contentId, likeReactionId);
    }
  }

  String? _resolveLikeReactionId() {
    if (_availableReactions.isNotEmpty) {
      final like = _availableReactions.firstWhere(
        (reaction) => reaction.name.toLowerCase() == 'like',
        orElse:
            () => _availableReactions.firstWhere(
              (reaction) => reaction.id.trim().isNotEmpty,
              orElse:
                  () => const ApiReaction(
                    id: '',
                    name: 'like',
                    emoji: '👍',
                    displayOrder: 1,
                  ),
            ),
      );
      final likeId = like.id.trim();
      if (likeId.isNotEmpty) return likeId;
    }

    final fromBloc = _buildApiReactionsFromBlocState();
    if (fromBloc.isNotEmpty) {
      setState(() {
        _availableReactions = fromBloc;
      });
      final like = fromBloc.firstWhere(
        (reaction) => reaction.name.toLowerCase() == 'like',
        orElse: () => fromBloc.first,
      );
      final likeId = like.id.trim();
      return likeId.isEmpty ? null : likeId;
    }

    return null;
  }

  List<ApiReaction> _buildApiReactionsFromBlocState() {
    final state = context.read<ReactionBloc>().state;
    if (state is! ReactionsLoadedState) {
      return const [];
    }
    return _buildApiReactions(state.reactions);
  }

  List<ApiReaction> _buildApiReactions(List<Reaction> reactions) {
    final mapped =
        reactions
            .map(
              (reaction) => ApiReaction(
                id: reaction.id,
                name: reaction.name,
                emoji: _getEmojiForReaction(reaction.name),
                displayOrder: _getDisplayOrderForReaction(reaction.name),
              ),
            )
            .toList();
    mapped.sort((a, b) => a.displayOrder.compareTo(b.displayOrder));
    return mapped;
  }

  ApiReaction? _getCurrentReaction() {
    if (_currentReactionId == null || _currentReactionId!.isEmpty) {
      return null;
    }

    try {
      return _availableReactions.firstWhere(
        (reaction) => reaction.id == _currentReactionId,
      );
    } catch (e) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    return BlocListener<ReactionBloc, ReactionState>(
      listener: (context, state) {
        if (state is ReactionsLoadedState) {
          setState(() {
            _availableReactions = _buildApiReactions(state.reactions);
          });
        }
      },
      child: CompositedTransformTarget(
        link: _layerLink,
        child: GestureDetector(
          onTapDown: (_) {
            _scaleController.forward();
          },
          onTapUp: (_) {
            _scaleController.reverse();
            if (!_isLongPressed) {
              _toggleLike();
            }
          },
          onTapCancel: () {
            _scaleController.reverse();
          },
          onLongPressStart: (_) {
            setState(() {
              _isLongPressed = true;
            });
            _longPressController.forward();
          },
          onLongPress: () {
            _showReactionSelector();
          },
          onLongPressEnd: (_) {
            setState(() {
              _isLongPressed = false;
            });
            _longPressController.reverse();
          },
          child: AnimatedBuilder(
            animation: Listenable.merge([
              _scaleController,
              _longPressController,
            ]),
            builder: (context, child) {
              // Combine both animations
              final scale =
                  _isLongPressed
                      ? _longPressAnimation.value
                      : _scaleAnimation.value;

              return Transform.scale(scale: scale, child: child);
            },
            child:
                _currentReactionId == null || _currentReactionId!.isEmpty
                    ? (widget.compact
                        ? _buildCompactDefaultButton()
                        : _buildDefaultButton())
                    : (widget.compact
                        ? _buildCompactActiveReactionButton(
                          _getCurrentReaction(),
                        )
                        : _buildActiveReactionButton(_getCurrentReaction())),
          ),
        ),
      ),
    );
  }

  Widget _buildCompactDefaultButton() {
    return Container(
      width: 44,
      height: 44,
      decoration: BoxDecoration(
        border: Border.all(color: Colors.white24),
        shape: BoxShape.circle,
        color: Colors.black.withValues(alpha: 0.22),
      ),
      alignment: Alignment.center,
      child: const Icon(
        Icons.thumb_up_alt_outlined,
        color: Colors.white,
        size: 20,
      ),
    );
  }

  Widget _buildCompactActiveReactionButton(ApiReaction? reaction) {
    final reactionName = reaction?.name.toLowerCase() ?? 'like';
    final colorValue =
        reaction != null
            ? ApiReaction.getColorValue(reaction.name)
            : 0xFFE6B80B;

    return Container(
      width: 44,
      height: 44,
      decoration: BoxDecoration(
        border: Border.all(color: Colors.white38),
        shape: BoxShape.circle,
        color: Color(colorValue).withValues(alpha: 0.24),
      ),
      alignment: Alignment.center,
      child: Image.asset(
        _getGifForReaction(reactionName),
        width: 22,
        height: 22,
        fit: BoxFit.contain,
      ),
    );
  }

  Widget _buildDefaultButton() {
    return Container(
      decoration: BoxDecoration(
        // color: Colors.transparent, // No background color when not selected
        border: Border.all(color: Colors.grey[300]!),
        borderRadius: BorderRadius.circular(20),
      ),
      child: TextButton(
        onPressed: null, // Handled by GestureDetector
        style: TextButton.styleFrom(
          // backgroundColor: Colors.transparent, // No background color
          padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 12),
          minimumSize: Size.zero,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          alignment: Alignment.centerLeft,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Show a faded like icon (not blue) for the default button
            Image.asset(
              _getGifForReaction('like'),
              width: 24,
              height: 24,
              fit: BoxFit.scaleDown,
              // color: Colors.grey[400], // Make the icon look unselected
              // colorBlendMode: BlendMode.srcIn,
            ),
            const SizedBox(width: 4),
            Text(
              widget.label,
              style: TextStyle(
                color: Colors.grey[700], // More faded text color
                fontSize: 14,
                fontWeight: FontWeight.w400,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildActiveReactionButton(ApiReaction? reaction) {
    final reactionName = reaction?.name.toLowerCase() ?? 'react';
    final displayName =
        reactionName[0].toUpperCase() + reactionName.substring(1);
    final colorValue =
        reaction != null
            ? ApiReaction.getColorValue(reaction.name)
            : 0xFF9E9E9E; // Colors.grey equivalent

    return Container(
      decoration: BoxDecoration(
        border: Border.all(color: Colors.grey[300]!),
        borderRadius: BorderRadius.circular(20),
      ),
      child: TextButton(
        onPressed: null, // Handled by GestureDetector
        style: TextButton.styleFrom(
          padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 12),
          minimumSize: Size.zero,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          alignment: Alignment.centerLeft,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Show GIF for the selected reaction
            Image.asset(
              _getGifForReaction(reactionName),
              width: 24,
              height: 24,
              fit: BoxFit.contain,
            ),
            const SizedBox(width: 4),
            Text(
              displayName,
              style: TextStyle(
                color: Color(colorValue),
                fontSize: 14,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // Helper method to get GIF asset path for reaction name
  String _getGifForReaction(String name) {
    switch (name.toLowerCase()) {
      case 'like':
        return 'assets/images/reactions/like.gif';
      case 'love':
        return 'assets/images/reactions/love.gif';
      case 'funny':
        return 'assets/images/reactions/haha.gif';
      case 'sad':
        return 'assets/images/reactions/sad.gif';
      // case 'angry':
      //   return 'assets/images/reactions/angry.gif';
      // case 'wow':
      //   return 'assets/images/reactions/wow.gif';
      default:
        return 'assets/images/reactions/like.gif';
    }
  }

  // Helper method to get emoji for reaction name
  String _getEmojiForReaction(String name) {
    switch (name.toLowerCase()) {
      case 'like':
        return '👍';
      case 'love':
        return '❤️';
      case 'funny':
        return '😂';
      case 'sad':
        return '😢';
      // case 'angry':
      //   return '😡';
      // case 'wow':
      //   return '😮';
      default:
        return '👍';
    }
  }

  // Helper method to get display order for reaction name
  int _getDisplayOrderForReaction(String name) {
    switch (name.toLowerCase()) {
      case 'like':
        return 1;
      case 'love':
        return 2;
      case 'funny':
        return 3;
      case 'sad':
        return 4;
      case 'angry':
        return 5;
      case 'wow':
        return 6;
      default:
        return 99;
    }
  }
}
