import 'package:flutter/widgets.dart';

/// User ids the current user blocked during this app session (ticket 2170).
///
/// Every open list hides their content at once through [HideIfBlocked], with
/// no refetch. Deliberately not persisted or pre-loaded: after a refresh or
/// relaunch, post-service and comment-service filter blocked authors
/// themselves, so the server stays the source of truth. Cleared on logout.
class BlockedUsersStore {
  BlockedUsersStore._();

  static final BlockedUsersStore instance = BlockedUsersStore._();

  final ValueNotifier<Set<String>> ids = ValueNotifier<Set<String>>(<String>{});

  void add(String userId) {
    if (userId.isEmpty || ids.value.contains(userId)) return;
    ids.value = {...ids.value, userId};
  }

  void remove(String userId) {
    if (!ids.value.contains(userId)) return;
    ids.value = {...ids.value}..remove(userId);
  }

  /// Called by `AuthBloc` on logout, so one account's blocks never hide
  /// content for the next account signed in to the same app process.
  void reset() => ids.value = <String>{};
}

/// Renders [replacement] (nothing, by default) while any of [userIds] is in
/// [BlockedUsersStore], otherwise [child]. Null and empty ids are ignored, so
/// a post without a reposted original can pass `sharedPost?.author.id`
/// directly.
///
/// [replacement] exists for content that nests independently-hideable
/// content of its own — e.g. a comment's replies, each wrapped in their own
/// [HideIfBlocked] — so a blocked author hides their own content without
/// taking an unrelated child's content down with it.
class HideIfBlocked extends StatelessWidget {
  const HideIfBlocked({
    super.key,
    required this.userIds,
    required this.child,
    this.replacement = const SizedBox.shrink(),
  });

  final List<String?> userIds;
  final Widget child;
  final Widget replacement;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Set<String>>(
      valueListenable: BlockedUsersStore.instance.ids,
      child: child,
      builder: (context, blocked, child) {
        final isHidden = userIds.any((id) => id != null && id.isNotEmpty && blocked.contains(id));
        return isHidden ? replacement : child!;
      },
    );
  }
}
