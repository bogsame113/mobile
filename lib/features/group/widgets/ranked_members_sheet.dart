import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:veryfyd/core/constants/colors.dart';
import 'package:veryfyd/features/group/models/group_model.dart';
import 'package:veryfyd/features/group/models/group_top_member_model.dart';
import 'package:veryfyd/features/group/repositories/group_repository.dart';
import 'package:veryfyd/features/group/utils/group_reputation.dart';
import 'package:veryfyd/features/group/widgets/reputation_badges.dart';
import 'package:veryfyd/features/profile/repositories/verification_repository.dart';
import 'package:veryfyd/shared/widgets/circular_profile_picture.dart';

/// Bottom-sheet body listing community members reputation-first: server-ranked
/// members (with rank, score, verified, creator badges) at the top, then the
/// rest in default order.
class RankedMembersSheet extends StatefulWidget {
  final String groupId;
  final int memberCount;
  final List<GroupTopMember> topMembers;
  final GroupRepository groupRepository;
  final VerificationRepository verificationRepository;
  final CommunityRole currentUserRole;
  final String currentUserId;

  const RankedMembersSheet({
    super.key,
    required this.groupId,
    required this.memberCount,
    required this.topMembers,
    required this.groupRepository,
    required this.verificationRepository,
    this.currentUserRole = CommunityRole.member,
    this.currentUserId = '',
  });

  @override
  State<RankedMembersSheet> createState() => _RankedMembersSheetState();
}

class _RankedMembersSheetState extends State<RankedMembersSheet> {
  late Future<List<RankedMember>> _future;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<List<RankedMember>> _load() async {
    final response = await widget.groupRepository.getGroupMembers(
      groupId: widget.groupId,
      pageNumber: 1,
      pageSize: 100,
    );
    final members = response.items;
    final verifiedById = await widget.verificationRepository
        .getBulkVerification(members.map((m) => m.userId).toList());
    return GroupReputation.rankMembersForSheet(
      members: members,
      topMembers: widget.topMembers,
      verifiedById: verifiedById,
    );
  }

  void _reload() {
    setState(() {
      _future = _load();
    });
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: FractionallySizedBox(
        heightFactor: 0.82,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Community Members',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                        color: AppColors.getTextPrimary(context),
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                '${widget.memberCount} ${widget.memberCount == 1 ? 'member' : 'members'}',
                style: TextStyle(color: AppColors.getTextSecondary(context)),
              ),
              const SizedBox(height: 16),
              Expanded(
                child: FutureBuilder<List<RankedMember>>(
                  future: _future,
                  builder: (context, snapshot) {
                    if (snapshot.connectionState == ConnectionState.waiting) {
                      return Center(
                        child: CircularProgressIndicator(
                          color: AppColors.getPrimary(context),
                        ),
                      );
                    }
                    if (snapshot.hasError) {
                      return Center(
                        child: Text(
                          'Unable to load community members.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: AppColors.getTextSecondary(context),
                          ),
                        ),
                      );
                    }
                    final ranked = snapshot.data ?? const <RankedMember>[];
                    if (ranked.isEmpty) {
                      return Center(
                        child: Text(
                          'No members found for this community.',
                          style: TextStyle(
                            color: AppColors.getTextSecondary(context),
                          ),
                        ),
                      );
                    }

                    // Group by role in display order
                    final groups = <(String, List<RankedMember>)>[
                      ('Creator', ranked.where((r) => r.isCreator).toList()),
                      ('Admins', ranked.where((r) => !r.isCreator && CommunityRole.fromString(r.member.role) == CommunityRole.admin).toList()),
                      ('Moderators', ranked.where((r) => CommunityRole.fromString(r.member.role) == CommunityRole.moderator).toList()),
                      ('Contributors', ranked.where((r) => CommunityRole.fromString(r.member.role) == CommunityRole.contributor).toList()),
                      ('Members', ranked.where((r) => !r.isCreator && CommunityRole.fromString(r.member.role) == CommunityRole.member).toList()),
                    ].where((g) => g.$2.isNotEmpty).toList();

                    // Build flat list: section header + member rows
                    final items = <Widget>[];
                    for (var i = 0; i < groups.length; i++) {
                      final (label, members) = groups[i];
                      if (i > 0) {
                        items.add(Divider(height: 1, color: AppColors.getDivider(context)));
                        items.add(Padding(
                          padding: const EdgeInsets.fromLTRB(14, 12, 14, 4),
                          child: Text(
                            label,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: AppColors.getTextSecondary(context),
                              letterSpacing: 0.4,
                            ),
                          ),
                        ));
                      }
                      for (var j = 0; j < members.length; j++) {
                        if (j > 0) items.add(Divider(height: 1, color: AppColors.getDivider(context)));
                        items.add(_MemberRow(
                          ranked: members[j],
                          currentUserRole: widget.currentUserRole,
                          currentUserId: widget.currentUserId,
                          groupRepository: widget.groupRepository,
                          groupId: widget.groupId,
                          onChanged: _reload,
                        ));
                      }
                    }

                    return Container(
                      decoration: BoxDecoration(
                        color: AppColors.getCardSurface(context),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: AppColors.getDivider(context).withValues(alpha: 0.85),
                        ),
                      ),
                      child: ListView(
                        children: items,
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MemberRow extends StatelessWidget {
  final RankedMember ranked;
  final CommunityRole currentUserRole;
  final String currentUserId;
  final GroupRepository groupRepository;
  final String groupId;
  final VoidCallback onChanged;

  const _MemberRow({
    required this.ranked,
    required this.currentUserRole,
    required this.currentUserId,
    required this.groupRepository,
    required this.groupId,
    required this.onChanged,
  });

  CommunityRole get _memberRole {
    if (ranked.isCreator) return CommunityRole.creator;
    return CommunityRole.fromString(ranked.member.role);
  }

  /// The viewer can manage this member only when:
  ///  - viewer has at least moderator-level access
  ///  - the member is not the current user
  ///  - the member's role is strictly below the viewer's role
  bool get _canManage {
    if (!currentUserRole.isModerator) return false;
    if (ranked.member.userId == currentUserId) return false;
    if (ranked.isCreator) return false;
    // Admin can manage moderators and below; moderator can only manage contributor/member
    final memberRole = _memberRole;
    if (currentUserRole == CommunityRole.moderator) {
      return memberRole == CommunityRole.contributor ||
          memberRole == CommunityRole.member;
    }
    // admin / creator: can manage anyone below creator
    return true;
  }

  bool get _canAssignRoles => currentUserRole.isAdmin;

  Widget _buildRoleBadge(BuildContext context, CommunityRole role) {
    if (role != CommunityRole.creator) return const SizedBox.shrink();

    final badgeColor = AppColors.getPrimary(context);
    return Container(
      margin: const EdgeInsets.only(left: 6),
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: badgeColor.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: badgeColor.withValues(alpha: 0.4)),
      ),
      child: Text(
        role.displayLabel,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: badgeColor,
        ),
      ),
    );
  }

  Future<void> _assignRole(BuildContext context, String role) async {
    try {
      await groupRepository.assignMemberRole(
        groupId,
        ranked.member.userId,
        role,
      );
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '${ranked.member.user.fullName} is now a ${CommunityRole.fromString(role).displayLabel}.',
            style: TextStyle(color: AppColors.getOnPrimary(context)),
          ),
          backgroundColor: AppColors.getPrimary(context),
        ),
      );
      onChanged();
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(e.toString()),
          backgroundColor: AppColors.errorColor(context),
        ),
      );
    }
  }

  Future<void> _removeMember(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Remove member?'),
        content: Text(
          'Remove ${ranked.member.user.fullName} from this community?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: TextButton.styleFrom(
              foregroundColor: AppColors.errorColor(context),
            ),
            child: const Text('Remove'),
          ),
        ],
      ),
    );

    if (confirmed != true || !context.mounted) return;

    try {
      await groupRepository.removeMember(groupId, ranked.member.userId);
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '${ranked.member.user.fullName} was removed from the community.',
            style: TextStyle(color: AppColors.getOnPrimary(context)),
          ),
          backgroundColor: AppColors.getPrimary(context),
        ),
      );
      onChanged();
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(e.toString()),
          backgroundColor: AppColors.errorColor(context),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final member = ranked.member;
    final joinedLabel =
        member.joinedOn != null
            ? 'Joined ${DateFormat('MMM d, y').format(member.joinedOn!.toLocal())}'
            : 'Invited member';

    final memberRole = _memberRole;
    final showManagement = _canManage;

    Widget trailing;
    if (showManagement) {
      final items = <PopupMenuEntry<String>>[];

      if (_canAssignRoles) {
        for (final role in [
          CommunityRole.admin,
          CommunityRole.moderator,
          CommunityRole.contributor,
          CommunityRole.member,
        ]) {
          if (role == memberRole) continue;
          items.add(
            PopupMenuItem<String>(
              value: role.toApiString(),
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.manage_accounts_outlined),
                title: Text('Make ${role.displayLabel}'),
              ),
            ),
          );
        }
        if (items.isNotEmpty) {
          items.add(const PopupMenuDivider());
        }
      }

      items.add(
        PopupMenuItem<String>(
          value: '__remove__',
          child: ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.person_remove_outlined,
                color: AppColors.errorColor(context)),
            title: Text(
              'Remove from Community',
              style: TextStyle(color: AppColors.errorColor(context)),
            ),
          ),
        ),
      );

      trailing = PopupMenuButton<String>(
        icon: const Icon(Icons.more_vert),
        onSelected: (value) {
          if (value == '__remove__') {
            _removeMember(context);
          } else {
            _assignRole(context, value);
          }
        },
        itemBuilder: (_) => items,
      );
    } else {
      trailing = ranked.netScore != null
          ? NetScorePill(netScore: ranked.netScore!)
          : const SizedBox.shrink();
    }

    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
      leading: SizedBox(
        width: 48,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            CircularProfilePicture(
              imageUrl: member.user.profilePic,
              radius: 22,
              useAppImage: true,
              containerName: 'user',
              backgroundColor: AppColors.getSurface(context),
              iconColor: AppColors.getTextSecondary(context),
            ),
            if (ranked.rank != null)
              Positioned(
                top: -6,
                left: -6,
                child: RankBubble(rank: ranked.rank!),
              ),
          ],
        ),
      ),
      title: Row(
        children: [
          Flexible(
            child: Text(
              member.user.fullName,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontWeight: FontWeight.w700,
                color: AppColors.getTextPrimary(context),
              ),
            ),
          ),
          if (ranked.isVerified) ...[
            const SizedBox(width: 4),
            const VerifiedTick(size: 15),
          ],
          if (memberRole != CommunityRole.member)
            _buildRoleBadge(context, memberRole),
        ],
      ),
      subtitle: Text(
        ranked.isCreator ? 'Community creator - $joinedLabel' : joinedLabel,
        style: TextStyle(color: AppColors.getTextSecondary(context)),
      ),
      trailing: trailing,
    );
  }
}
