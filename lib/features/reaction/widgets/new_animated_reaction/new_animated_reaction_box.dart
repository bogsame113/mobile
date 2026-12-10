import 'package:flutter/material.dart';
import '../../models/api_reaction_model.dart';

class NewAnimatedReactionBox extends StatefulWidget {
  final String contentId;
  final String contentType;
  final List<ApiReaction> availableReactions;
  final Function(String contentId, String reactionId) onReactionSelected;
  final double boxHeight;
  final String Function(String reactionName) getGifForReaction;

  const NewAnimatedReactionBox({
    super.key,
    required this.contentId,
    required this.contentType,
    required this.availableReactions,
    required this.onReactionSelected,
    required this.getGifForReaction,
    this.boxHeight = 50,
  });

  @override
  State<NewAnimatedReactionBox> createState() => _NewAnimatedReactionBoxState();
}

class _NewAnimatedReactionBoxState extends State<NewAnimatedReactionBox>
    with TickerProviderStateMixin {
  late AnimationController _boxController;
  late AnimationController _emotionsController;
  late Animation<double> _boxScaleAnimation;
  late Animation<double> _boxFadeAnimation;
  String? _hoveredReactionId;

  final int _boxAnimationDuration = 300;
  final int _emotionsAnimationDuration = 500;

  @override
  void initState() {
    super.initState();

    _boxController = AnimationController(
      vsync: this,
      duration: Duration(milliseconds: _boxAnimationDuration),
    );

    _boxScaleAnimation = CurvedAnimation(parent: _boxController, curve: Curves.elasticOut);

    _boxFadeAnimation = CurvedAnimation(parent: _boxController, curve: Curves.easeInOut);

    _emotionsController = AnimationController(
      vsync: this,
      duration: Duration(milliseconds: _emotionsAnimationDuration),
    );

    // Start animations
    _boxController.forward();
    Future.delayed(Duration(milliseconds: (_boxAnimationDuration * 0.5).round()), () {
      if (mounted) {
        _emotionsController.forward();
      }
    });
  }

  @override
  void dispose() {
    _boxController.dispose();
    _emotionsController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _boxController,
      builder: (context, child) {
        return Transform.scale(
          scale: _boxScaleAnimation.value,
          child: Opacity(
            opacity: _boxFadeAnimation.value,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              height: widget.boxHeight,
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(25),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.1),
                    blurRadius: 10,
                    offset: const Offset(0, 5),
                  ),
                ],
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: _buildReactionButtons(),
              ),
            ),
          ),
        );
      },
    );
  }

  List<Widget> _buildReactionButtons() {
    return widget.availableReactions.map((reaction) {
      final index = widget.availableReactions.indexOf(reaction);
      return AnimatedBuilder(
        animation: _emotionsController,
        builder: (context, child) {
          final delayedAnimation = Tween<double>(begin: 0.0, end: 1.0).animate(
            CurvedAnimation(
              parent: _emotionsController,
              curve: Interval(
                (index * 0.1).clamp(0.0, 1.0),
                ((index * 0.1) + 0.6).clamp(0.0, 1.0),
                curve: Curves.elasticOut,
              ),
            ),
          );

          return Transform.scale(
            scale: delayedAnimation.value,
            child: _buildReactionButton(reaction),
          );
        },
      );
    }).toList();
  }

  Widget _buildReactionButton(ApiReaction reaction) {
    final isHovered = _hoveredReactionId == reaction.id;
    final colorValue = ApiReaction.getColorValue(reaction.name);

    return MouseRegion(
      onEnter: (_) {
        setState(() {
          _hoveredReactionId = reaction.id;
        });
      },
      onExit: (_) {
        setState(() {
          _hoveredReactionId = null;
        });
      },
      child: GestureDetector(
        onTap: () {
          widget.onReactionSelected(widget.contentId, reaction.id);
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeInOut,
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: isHovered ? Color(colorValue).withValues(alpha: 0.1) : Colors.transparent,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                curve: Curves.elasticOut,
                transform: Matrix4.diagonal3Values(
                  isHovered ? 1.4 : 1.0,
                  isHovered ? 1.4 : 1.0,
                  1.0,
                ),
                child: Image.asset(
                  widget.getGifForReaction(reaction.name),
                  width: 28,
                  height: 28,
                  fit: BoxFit.contain,
                ),
              ),
              if (isHovered)
                AnimatedOpacity(
                  duration: const Duration(milliseconds: 200),
                  opacity: isHovered ? 1.0 : 0.0,
                  child: Container(
                    margin: const EdgeInsets.only(top: 2),
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: Color(colorValue),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      reaction.name[0].toUpperCase() + reaction.name.substring(1),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 10,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
