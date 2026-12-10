import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/config/runtime_flags.dart';
import '../../../core/constants/colors.dart';
import '../../../data/models/invitation_models.dart';
import '../../../data/repositories/invitation_repository.dart';
import '../widgets/invited_user_details_sheet.dart';
import '../widgets/invited_users_section.dart';

/// Shows the current user's invitation code + QR, with copy/share, the
/// backend-driven Invite Limit / Used / Remaining counters, and the people who
/// signed up with the code.
///
/// Requests: one `GET /auth/me/invitation` and one `GET /auth/me/invitation/uses`
/// when the screen opens, when the app returns to the foreground, after a
/// revoke and on pull-to-refresh; and the same pair every [refreshInterval]
/// while this screen is the one showing and the app is in the foreground. The
/// timer skips its tick while another route covers the screen, stops in the
/// background and on dispose, and [RuntimeFlags.invitedUsersPoll] turns it off.
/// Generate New Code sends one `POST /auth/me/invitation/regenerate` per
/// confirmed tap, plus one `GET /auth/me/invitation` only when it fails; the
/// poll waits while it is in flight.
/// Each card that has a picture also resolves its image URL once through the
/// shared `CircularProfilePicture` (`GET /multimedia/get-image-url`, cached),
/// when the card first appears and not again on reloads.
class InviteFriendsPage extends StatefulWidget {
  const InviteFriendsPage({super.key, InvitationRepository? repository})
      : _repository = repository;

  static const Duration refreshInterval = Duration(seconds: 30);

  final InvitationRepository? _repository;

  @override
  State<InviteFriendsPage> createState() => _InviteFriendsPageState();
}

class _InviteFriendsPageState extends State<InviteFriendsPage> with WidgetsBindingObserver {
  late final InvitationRepository _repository =
      widget._repository ?? InvitationRepository();

  MyInvitation? _invitation;
  bool _invitationFailed = false;
  List<InvitedUser>? _invitedUsers;
  bool _invitedUsersFailed = false;

  // Only the newest response is applied, so a slow older response cannot
  // replace a newer one (or bring back a code that was just replaced).
  int _invitationRequest = 0;
  // Codes this screen replaced. ApiClient shares identical in-flight GETs, so a
  // reload asked for after a new code can still answer with one read before it.
  final Set<String> _replacedTokens = {};
  int _invitedUsersRequest = 0;
  Timer? _timer;
  bool _revoking = false;
  bool _regenerating = false;

  // The route this page sits on; the poll skips a tick while another route
  // (a pushed page, the menu, a dialog, the details sheet) covers it.
  ModalRoute<dynamic>? _route;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh();
    _startTimer();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _route = ModalRoute.of(context);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _refresh();
      _startTimer();
    } else {
      _timer?.cancel();
    }
  }

  // The flag is read on every tick, so turning it off (or back on) reaches a
  // screen that is already open.
  void _startTimer() {
    _timer?.cancel();
    _timer = Timer.periodic(InviteFriendsPage.refreshInterval, (_) {
      if (RuntimeFlags.isEnabled(RuntimeFlags.invitedUsersPoll) &&
          !_revoking &&
          !_regenerating &&
          (_route == null || _route!.isCurrent)) {
        _refresh();
      }
    });
  }

  Future<void> _refresh() => Future.wait([_loadInvitation(), _loadInvitedUsers()]);

  // A failed reload keeps what is on screen; only a failed first load shows
  // an error.
  Future<void> _loadInvitation() async {
    final request = ++_invitationRequest;
    try {
      final invitation = await _repository.getMyInvitation();
      if (!mounted ||
          request != _invitationRequest ||
          _replacedTokens.contains(invitation.token)) {
        return;
      }
      setState(() {
        _invitation = invitation;
        _invitationFailed = false;
      });
    } catch (_) {
      if (!mounted || request != _invitationRequest || _invitation != null) return;
      setState(() => _invitationFailed = true);
    }
  }

  Future<void> _loadInvitedUsers() async {
    final request = ++_invitedUsersRequest;
    try {
      final users = await _repository.getInvitedUsers();
      if (!mounted || request != _invitedUsersRequest) return;
      setState(() {
        _invitedUsers = users;
        _invitedUsersFailed = false;
      });
    } catch (_) {
      if (!mounted || request != _invitedUsersRequest || _invitedUsers != null) return;
      setState(() => _invitedUsersFailed = true);
    }
  }

  void _retry() {
    setState(() {
      _invitationFailed = false;
      _invitedUsersFailed = false;
    });
    _refresh();
  }

  Future<void> _copy(String token) async {
    await Clipboard.setData(ClipboardData(text: token));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Invitation code copied.')),
    );
  }

  Future<void> _confirmRegenerate() async {
    if (_regenerating) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        icon: Icon(Icons.autorenew_rounded, color: AppColors.getPrimary(context)),
        title: const Text('Generate New Invite Code?'),
        content: const Text(
          'Your current invite code will become invalid and cannot be used by new '
          'users. Existing invited users will not be affected.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Generate'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted || _regenerating) return;

    setState(() => _regenerating = true);
    try {
      final invitation = await _repository.regenerateInvitation();
      if (!mounted) return;
      // Bumping the request number drops reloads sent before the new code
      // existed, so they cannot put the old one back on screen.
      setState(() {
        _invitationRequest++;
        if (_invitation != null) _replacedTokens.add(_invitation!.token);
        _invitation = invitation;
      });
      _showMessage('New invite code generated successfully!');
    } catch (_) {
      _showMessage('Unable to generate a new code. Please try again.');
      // The server keeps the old code when it fails, but a lost answer (a
      // timeout) may hide a new code it did save: show whichever it has.
      if (mounted) unawaited(_loadInvitation());
    } finally {
      if (mounted) setState(() => _regenerating = false);
    }
  }

  Future<void> _confirmRevoke(InvitedUser user) async {
    if (_revoking) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Revoke invite?'),
        content: Text(
          '${user.fullName} will be marked as revoked. This cannot be undone and '
          'does not give you the invitation back.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Revoke', style: TextStyle(color: AppColors.error)),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    _revoking = true;
    try {
      final revoked = await _repository.revokeInvite(user.id);
      if (mounted) {
        // Show the server's answer now; bumping the request number drops list
        // responses requested before the revoke. The poll is paused while the
        // revoke is in flight, but a poll already in flight when it started can
        // still hand the reload below its older list (ApiClient shares identical
        // GETs); the next tick corrects that.
        setState(() {
          _invitedUsersRequest++;
          _invitedUsers = [
            for (final u in _invitedUsers ?? const <InvitedUser>[]) u.id == user.id ? revoked : u,
          ];
        });
      }
      _showMessage('Invitation revoked.');
    } on InviteNotRevocableException {
      _showMessage('This invitation can no longer be revoked.');
    } catch (_) {
      _showMessage('Unable to revoke the invitation. Please try again.');
      return;
    } finally {
      _revoking = false;
    }
    if (!mounted) return;
    await _refresh();
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final invitation = _invitation;
    return Scaffold(
      backgroundColor: AppColors.getBackground(context),
      appBar: AppBar(title: const Text('Invite Friends')),
      body: invitation != null
          ? _loadedView(context, invitation)
          : _invitationFailed
              ? _errorView(context)
              : const Center(child: CircularProgressIndicator()),
    );
  }

  Widget _errorView(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'Unable to load your invitation. Please try again.',
            textAlign: TextAlign.center,
            style: TextStyle(color: AppColors.getTextSecondary(context)),
          ),
          const SizedBox(height: 16),
          ElevatedButton(onPressed: _retry, child: const Text('Retry')),
        ],
      ),
    );
  }

  Widget _loadedView(BuildContext context, MyInvitation inv) {
    final atLimit = inv.remaining <= 0;
    final now = DateTime.now();
    return RefreshIndicator(
      onRefresh: _refresh,
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Invite friends to join Veryfyd',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 16, color: AppColors.getTextSecondary(context)),
            ),
            const SizedBox(height: 24),
            Center(
              child: Container(
                padding: const EdgeInsets.all(16),
                color: Colors.white,
                child: QrImageView(
                  key: ValueKey('invite-friends-qr-${inv.url}'),
                  data: inv.url,
                  version: QrVersions.auto,
                  size: 220,
                  backgroundColor: Colors.white,
                ),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              inv.token,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: 'monospace',
                fontSize: 22,
                fontWeight: FontWeight.bold,
                letterSpacing: 3,
                color: AppColors.getTextPrimary(context),
              ),
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => _copy(inv.token),
                    icon: const Icon(Icons.copy_rounded),
                    label: const Text('Copy'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: atLimit
                        ? null
                        : () => SharePlus.instance.share(ShareParams(text: inv.url)),
                    icon: const Icon(Icons.share_rounded),
                    label: const Text('Share'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: _regenerating ? null : _confirmRegenerate,
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.getTextPrimary(context),
                side: BorderSide(color: AppColors.getDivider(context)),
              ),
              icon: const Icon(Icons.autorenew_rounded),
              label: const Text('Generate New Code'),
            ),
            const SizedBox(height: 28),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                _counter(context, 'Invite Limit', inv.inviteLimit),
                _counter(context, 'Used', inv.usesCount),
                _counter(context, 'Remaining', inv.remaining),
              ],
            ),
            const SizedBox(height: 16),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                minHeight: 8,
                // Derived from `remaining` (not usesCount) so the bar, the Remaining
                // counter, and the at-limit state can't disagree.
                value: inv.inviteLimit == 0
                    ? 0
                    : (1 - inv.remaining / inv.inviteLimit).clamp(0.0, 1.0).toDouble(),
              ),
            ),
            if (atLimit) ...[
              const SizedBox(height: 16),
              Text(
                'All invitations have been used.',
                textAlign: TextAlign.center,
                style: TextStyle(color: AppColors.getTextSecondary(context)),
              ),
            ],
            const SizedBox(height: 32),
            InvitedUsersSection(
              usesCount: inv.usesCount,
              inviteLimit: inv.inviteLimit,
              users: _invitedUsers,
              loadFailed: _invitedUsersFailed,
              now: now,
              onRetry: _retry,
              onViewDetails: (user) => showInvitedUserDetails(context, user, now),
              onRevoke: _confirmRevoke,
            ),
          ],
        ),
      ),
    );
  }

  Widget _counter(BuildContext context, String label, int value) {
    return Column(
      children: [
        Text(
          '$value',
          style: TextStyle(
            fontSize: 24,
            fontWeight: FontWeight.bold,
            color: AppColors.getPrimary(context),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          label,
          style: TextStyle(fontSize: 13, color: AppColors.getTextSecondary(context)),
        ),
      ],
    );
  }
}
