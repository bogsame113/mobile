import 'package:flutter/material.dart';
import 'package:veryfyd/main.dart';
import '../../../core/constants/colors.dart';
import '../../../shared/image/widgets/app_image.dart';
import '../../../shared/widgets/circular_profile_picture.dart';
import '../../group/pages/group_detail_page.dart';
import '../../group/repositories/group_repository.dart';
import '../models/invite_link_models.dart';
import '../repositories/invite_link_repository.dart';

/// Recipient-facing "Join {Community}" screen for an inbound invite link.
///
/// Slice 1 (#2136) provides the data layer, deep-link routing, auth deferral,
/// and the `/invite-preview` route; this screen (slice 2 / #2096) consumes them.
/// It fetches the preview, renders a per-`status` state machine, and — on the
/// usable state — redeems the link to join the community.
///
/// The user is guaranteed authenticated on entry (slice 1's coordinator), so
/// there is no logged-out handling here. The invite always overrides the
/// community's access type, so the CTA is always "Join".
class InvitePreviewPage extends StatefulWidget {
  const InvitePreviewPage({
    super.key,
    required this.token,
    InviteLinkRepository? repository,
    GroupRepository? groupRepository,
  }) : _repositoryOverride = repository,
       _groupRepositoryOverride = groupRepository;

  final String token;

  // Optional overrides for testability. The live route passes neither, so the
  // repositories are resolved from the app's normal wiring (see the getters in
  // the State). `InviteLinkRepository` lives in `getIt`; `GroupRepository`
  // does not, mirroring how the rest of the app instantiates it directly.
  final InviteLinkRepository? _repositoryOverride;
  final GroupRepository? _groupRepositoryOverride;

  @override
  State<InvitePreviewPage> createState() => _InvitePreviewPageState();
}

class _InvitePreviewPageState extends State<InvitePreviewPage> {
  bool _loading = true;
  InviteLinkPreview? _preview;
  String? _error;

  bool _redeeming = false;

  // Set when a redeem returns a stale-link code, to flip the screen into the
  // matching dead-end without re-fetching the preview.
  InviteLinkStatus? _terminalOverride;

  static const String _genericError = 'Something went wrong. Please try again.';

  InviteLinkRepository get _repository =>
      widget._repositoryOverride ?? getIt<InviteLinkRepository>();

  GroupRepository? _cachedGroupRepository;

  // Resolved lazily (not in initState) so the default `GroupRepository()`
  // constructor — which looks up `ApiClient` from `getIt` — only runs when a
  // redeem actually joins, keeping the preview-only path free of that
  // dependency.
  GroupRepository get _groupRepository =>
      widget._groupRepositoryOverride ??
      (_cachedGroupRepository ??= GroupRepository());

  @override
  void initState() {
    super.initState();
    _loadPreview();
  }

  Future<void> _loadPreview() async {
    try {
      final preview = await _repository.getPreview(widget.token);
      if (!mounted) return;
      setState(() {
        _preview = preview;
        _loading = false;
      });
    } on InviteLinkException catch (e) {
      if (!mounted) return;
      setState(() {
        // A preview 404 (`link_not_found`) is a real dead-end; every other
        // code (network/unknown) is a generic, retryable failure. Branch on
        // the code, never the message.
        if (e.code == 'link_not_found') {
          _terminalOverride = InviteLinkStatus.notFound;
        } else {
          _error = _genericError;
        }
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = _genericError;
        _loading = false;
      });
    }
  }

  void _retry() {
    setState(() {
      _loading = true;
      _error = null;
      _preview = null;
      _terminalOverride = null;
    });
    _loadPreview();
  }

  Future<void> _redeem() async {
    if (_redeeming) return;
    setState(() => _redeeming = true);

    try {
      final result = await _repository.redeem(widget.token);
      if (!mounted) return;

      if (result.isJoined) {
        await _handleJoined(result);
      } else {
        // Q1 defensive guard: a 2xx redeem that somehow isn't a join must
        // never render a false "joined" — treat it exactly like a transient
        // failure so the Join CTA stays live and retryable.
        _handleTransientFailure();
      }
    } on InviteLinkException catch (e) {
      if (!mounted) return;
      final staleStatus = _staleStatusForCode(e.code);
      if (staleStatus != null) {
        setState(() {
          _terminalOverride = staleStatus;
          _redeeming = false;
        });
      } else {
        // network / unknown
        _handleTransientFailure();
      }
    } catch (_) {
      if (!mounted) return;
      _handleTransientFailure();
    }
  }

  /// Success path: hydrate the community and land in it, replacing this spent
  /// invite screen so backing out never returns to a consumed link.
  Future<void> _handleJoined(RedeemResult result) async {
    final name = _preview?.organizationName ?? '';
    // Capture before the await so we don't touch `context` across the async gap.
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);

    try {
      final group = await _groupRepository.getGroupById(result.organizationId);
      if (!mounted) return;
      navigator.pushReplacement(
        MaterialPageRoute(builder: (_) => GroupDetailPage(group: group)),
      );
      messenger.showSnackBar(_joinedSnackBar(name));
    } catch (_) {
      // Post-join hydrate edge: the join already happened, so this is never a
      // dead-end. Leave the spent invite screen and confirm the join anyway —
      // mirrors notifications_page._openCommunity, which snackbars on a
      // hydrate failure rather than treating it as an error.
      if (!mounted) return;
      navigator.pop();
      messenger.showSnackBar(_joinedSnackBar(name));
    }
  }

  void _handleTransientFailure() {
    setState(() => _redeeming = false);
    ScaffoldMessenger.of(context).showSnackBar(
      // No SnackBarAction (Q7): the still-live Join CTA is the sole retry
      // surface.
      const SnackBar(content: Text("Couldn't join. Please try again.")),
    );
  }

  SnackBar _joinedSnackBar(String name) =>
      SnackBar(content: Text("You're in $name."));

  InviteLinkStatus? _staleStatusForCode(String code) {
    switch (code) {
      case 'link_expired':
        return InviteLinkStatus.expired;
      case 'link_revoked':
        return InviteLinkStatus.revoked;
      case 'link_exhausted':
        return InviteLinkStatus.exhausted;
      case 'link_not_found':
        return InviteLinkStatus.notFound;
      default:
        return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.getBackground(context),
      appBar: AppBar(
        title: const Text('Invite'),
        backgroundColor: AppColors.getSurface(context),
        elevation: 0,
        iconTheme: IconThemeData(color: AppColors.getTextPrimary(context)),
        titleTextStyle: TextStyle(
          color: AppColors.getTextPrimary(context),
          fontSize: 18,
          fontWeight: FontWeight.bold,
        ),
      ),
      body: SafeArea(child: _buildBody()),
    );
  }

  Widget _buildBody() {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      return _buildGenericError();
    }

    // A stale-link redeem override wins over the loaded status.
    final status = _terminalOverride ?? _preview?.status;

    switch (status) {
      case InviteLinkStatus.usable:
        return _buildJoinCard();
      case InviteLinkStatus.expired:
      case InviteLinkStatus.revoked:
      case InviteLinkStatus.exhausted:
      case InviteLinkStatus.notFound:
        return _buildDeadEnd(status!);
      case InviteLinkStatus.unknown:
      case null:
        return _buildGenericError();
    }
  }

  // ─── Usable: the Join card ────────────────────────────────────────────────

  Widget _buildJoinCard() {
    final preview = _preview!;
    final description = preview.description?.trim() ?? '';
    final invitedByName = preview.invitedByName?.trim() ?? '';

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildCover(preview.coverPhotoUrl),
          const SizedBox(height: 20),
          Text(
            preview.organizationName,
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w800,
              color: AppColors.getTextPrimary(context),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              CircularProfilePicture(
                imageUrl: preview.invitedByProfilePic,
                radius: 20,
                useAppImage: true,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  invitedByName.isEmpty
                      ? "You've been invited to join this community."
                      : '$invitedByName invited you to join this community.',
                  style: TextStyle(
                    fontSize: 14,
                    color: AppColors.getTextSecondary(context),
                  ),
                ),
              ),
            ],
          ),
          if (description.isNotEmpty) ...[
            const SizedBox(height: 16),
            Text(
              description,
              style: TextStyle(
                fontSize: 15,
                height: 1.45,
                color: AppColors.getTextSecondary(context),
              ),
            ),
          ],
          const SizedBox(height: 28),
          SizedBox(
            height: 50,
            child: ElevatedButton(
              onPressed: _redeeming ? null : _redeem,
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.getPrimary(context),
                foregroundColor: AppColors.getOnPrimary(context),
                disabledBackgroundColor: AppColors.getPrimary(
                  context,
                ).withValues(alpha: 0.6),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              child:
                  _redeeming
                      ? SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.4,
                          valueColor: AlwaysStoppedAnimation<Color>(
                            AppColors.getOnPrimary(context),
                          ),
                        ),
                      )
                      : const Text(
                        'Join',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCover(String? coverPhotoUrl) {
    final url = coverPhotoUrl?.trim() ?? '';
    if (url.isNotEmpty) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: AspectRatio(
          aspectRatio: 16 / 9,
          child: AppImage(
            containerName: 'user',
            fileId: url,
            fit: BoxFit.cover,
            borderRadius: 0,
          ),
        ),
      );
    }

    return AspectRatio(
      aspectRatio: 16 / 9,
      child: Container(
        decoration: BoxDecoration(
          color: AppColors.getPrimary(context).withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(18),
        ),
        child: Icon(
          Icons.groups_rounded,
          size: 56,
          color: AppColors.getPrimary(context),
        ),
      ),
    );
  }

  // ─── Dead-ends ────────────────────────────────────────────────────────────

  Widget _buildDeadEnd(InviteLinkStatus status) {
    return _buildCentered(
      icon: _deadEndIcon(status),
      message: _deadEndMessage(status),
      // "Go back" promises no specific destination — a spent invite has no
      // useful "home" guarantee on a deep stack (Q6).
      actionLabel: 'Go back',
      onPressed: () => Navigator.of(context).maybePop(),
    );
  }

  IconData _deadEndIcon(InviteLinkStatus status) {
    switch (status) {
      case InviteLinkStatus.expired:
        return Icons.timer_off_outlined;
      case InviteLinkStatus.revoked:
        return Icons.link_off_rounded;
      case InviteLinkStatus.exhausted:
        return Icons.do_not_disturb_on_outlined;
      case InviteLinkStatus.notFound:
        return Icons.search_off_rounded;
      case InviteLinkStatus.usable:
      case InviteLinkStatus.unknown:
        return Icons.error_outline;
    }
  }

  String _deadEndMessage(InviteLinkStatus status) {
    switch (status) {
      case InviteLinkStatus.expired:
        return 'This invite link has expired.';
      case InviteLinkStatus.revoked:
        return 'This invite link has been turned off.';
      case InviteLinkStatus.exhausted:
        return 'This invite link has reached its limit.';
      case InviteLinkStatus.notFound:
        return 'This invite link is no longer valid.';
      case InviteLinkStatus.usable:
      case InviteLinkStatus.unknown:
        return _genericError;
    }
  }

  // ─── Generic / load error ─────────────────────────────────────────────────

  Widget _buildGenericError() {
    return _buildCentered(
      icon: Icons.error_outline,
      message: _genericError,
      actionLabel: 'Retry',
      onPressed: _retry,
    );
  }

  Widget _buildCentered({
    required IconData icon,
    required String message,
    required String actionLabel,
    required VoidCallback onPressed,
  }) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 64, color: AppColors.getTextSecondary(context)),
            const SizedBox(height: 16),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 16,
                height: 1.45,
                color: AppColors.getTextPrimary(context),
              ),
            ),
            const SizedBox(height: 24),
            TextButton(
              onPressed: onPressed,
              style: TextButton.styleFrom(
                foregroundColor: AppColors.getPrimary(context),
              ),
              child: Text(actionLabel),
            ),
          ],
        ),
      ),
    );
  }
}
