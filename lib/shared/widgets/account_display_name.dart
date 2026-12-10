import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:veryfyd/data/provider/user_provider.dart';

/// Displays the author's account preference without fetching a profile.
class AccountDisplayName extends StatefulWidget {
  const AccountDisplayName({
    super.key,
    required this.realName,
    required this.nickname,
    required this.useNickname,
    this.authorId,
    this.style,
    this.maxLines,
    this.overflow,
    this.softWrap,
  });

  final String realName;
  final String nickname;
  final bool useNickname;
  final String? authorId;
  final TextStyle? style;
  final int? maxLines;
  final TextOverflow? overflow;
  final bool? softWrap;

  @override
  State<AccountDisplayName> createState() => _AccountDisplayNameState();
}

class _AccountDisplayNameState extends State<AccountDisplayName> {
  bool _showRealName = false;

  @override
  void didUpdateWidget(covariant AccountDisplayName oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.authorId != widget.authorId ||
        oldWidget.realName != widget.realName ||
        oldWidget.nickname != widget.nickname ||
        oldWidget.useNickname != widget.useNickname) {
      _showRealName = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final authorId = widget.authorId;
    final nickname = widget.nickname;
    final useNickname = widget.useNickname;
    final realName = widget.realName;
    final style = widget.style;
    final viewer = context.watch<UserProvider?>()?.user;
    final isOwn = authorId?.isNotEmpty == true && authorId == viewer?.id;
    final profile = isOwn ? viewer?.profile : null;
    final nick = (profile?.userName ?? nickname).trim();
    final enabled = profile?.useNickname ?? useNickname;
    final showNick = enabled && nick.isNotEmpty;
    final transitionDuration =
        MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 220);
    final displayNickname = nick.startsWith('@') ? nick : '@$nick';
    final displayedName =
        showNick && !_showRealName ? displayNickname : realName.trim();
    final text = Text(
      displayedName,
      key: ValueKey(displayedName),
      style: style,
      maxLines: widget.maxLines,
      overflow: widget.overflow,
      softWrap: widget.softWrap,
    );
    if (!showNick) return text;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: AnimatedSize(
            duration: transitionDuration,
            curve: Curves.easeInOut,
            alignment: AlignmentDirectional.centerStart,
            child: AnimatedSwitcher(
              key: ValueKey((authorId, realName, nick)),
              duration: transitionDuration,
              switchInCurve: Curves.easeInOut,
              switchOutCurve: Curves.easeInOut,
              layoutBuilder:
                  (currentChild, previousChildren) => Stack(
                    alignment: AlignmentDirectional.centerStart,
                    children: [
                      ...previousChildren,
                      if (currentChild != null) currentChild,
                    ],
                  ),
              child: text,
            ),
          ),
        ),
        IconButton(
          tooltip: _showRealName ? 'Show nickname' : 'Show real name',
          visualDensity: VisualDensity.compact,
          padding: const EdgeInsets.all(4),
          constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
          icon: Icon(
            _showRealName
                ? Icons.visibility_off_outlined
                : Icons.visibility_outlined,
            size: 18,
            color: style?.color,
          ),
          onPressed: () => setState(() => _showRealName = !_showRealName),
        ),
      ],
    );
  }
}
