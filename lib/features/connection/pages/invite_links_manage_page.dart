import 'package:veryfyd/core/constants/app_button_styles.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';
import 'package:veryfyd/main.dart';

import '../../../core/constants/colors.dart';
import '../../../core/services/deep_link_service.dart';
import '../../group/models/group_model.dart';
import '../models/invite_link_models.dart';
import '../repositories/invite_link_repository.dart';
import '../widgets/invite_qr_sheet.dart';

/// Creator/admin surface to mint, view, and revoke a community's invite links.
///
/// A plain [StatefulWidget] (no bloc — YAGNI). Entry into this page is already
/// role- and entitlement-gated by the caller (see `group_detail_page`), so it
/// assumes an authorized creator/admin, while still defensively handling a
/// `forbidden` response.
///
/// Active links can be reopened from the management list to copy or share the
/// URL and QR code. Inactive links remain visible for usage history.
class InviteLinksManagePage extends StatefulWidget {
  final Group group;
  final InviteLinkRepository? repository;
  final DateTime Function()? now;

  const InviteLinksManagePage({
    super.key,
    required this.group,
    this.repository,
    this.now,
  });

  @override
  State<InviteLinksManagePage> createState() => _InviteLinksManagePageState();
}

enum _ExpiryPreset { never, h24, d7, d30 }

enum _UsagePreset { unlimited, one, five, twentyFive, custom }

class _InviteLinksManagePageState extends State<InviteLinksManagePage> {
  late final InviteLinkRepository _repository =
      widget.repository ?? getIt<InviteLinkRepository>();

  String get _orgId => widget.group.id;
  DateTime get _nowUtc => (widget.now?.call() ?? DateTime.now()).toUtc();

  // List state.
  bool _loadingList = true;
  bool _listError = false;
  List<InviteLinkListItem> _items = const [];

  // Create-form state.
  _ExpiryPreset _expiryPreset = _ExpiryPreset.never;
  _UsagePreset _usagePreset = _UsagePreset.unlimited;
  final TextEditingController _customUsesController = TextEditingController();
  String? _customUsesError;
  bool _minting = false;

  // Mint-success card.
  InviteLinkMinted? _freshLink;

  // Per-row revoke guard.
  String? _revokingId;

  @override
  void initState() {
    super.initState();
    _loadList();
  }

  @override
  void dispose() {
    _customUsesController.dispose();
    super.dispose();
  }

  Future<void> _loadList() async {
    setState(() {
      _loadingList = true;
      _listError = false;
    });
    try {
      final items = await _repository.listInviteLinks(_orgId);
      if (!mounted) return;
      setState(() {
        final knownTokens = {
          for (final item in _items)
            if (item.token != null && item.token!.isNotEmpty)
              item.id: item.token!,
        };
        _items = [
          for (final item in items)
            if (item.token == null &&
                knownTokens.containsKey(item.id) &&
                item.statusAt(_nowUtc) == InviteLinkListStatus.active)
              InviteLinkListItem(
                id: item.id,
                token: knownTokens[item.id],
                useCount: item.useCount,
                maxUses: item.maxUses,
                expiresAt: item.expiresAt,
                revokedAt: item.revokedAt,
                createdByUserId: item.createdByUserId,
                createdAt: item.createdAt,
              )
            else
              item,
        ];
        _loadingList = false;
        if (_freshLink != null) {
          final freshItems = _items.where((item) => item.id == _freshLink!.id);
          if (freshItems.isNotEmpty &&
              freshItems.first.statusAt(_nowUtc) !=
                  InviteLinkListStatus.active) {
            _freshLink = null;
          }
        }
      });
    } on InviteLinkException {
      if (!mounted) return;
      setState(() {
        _listError = true;
        _loadingList = false;
      });
    }
  }

  DateTime? _resolveExpiry() {
    final now = _nowUtc;
    switch (_expiryPreset) {
      case _ExpiryPreset.never:
        return null;
      case _ExpiryPreset.h24:
        return now.add(const Duration(hours: 24));
      case _ExpiryPreset.d7:
        return now.add(const Duration(days: 7));
      case _ExpiryPreset.d30:
        return now.add(const Duration(days: 30));
    }
  }

  /// Resolves the selected usage limit. Returns `null` (with no error) for
  /// unlimited or a valid finite limit; when [_UsagePreset.custom] is selected
  /// and the entry is invalid, sets [_customUsesError] and signals failure via
  /// [ok] == false so the caller aborts the mint.
  ({bool ok, int? maxUses}) _resolveMaxUses() {
    switch (_usagePreset) {
      case _UsagePreset.unlimited:
        return (ok: true, maxUses: null);
      case _UsagePreset.one:
        return (ok: true, maxUses: 1);
      case _UsagePreset.five:
        return (ok: true, maxUses: 5);
      case _UsagePreset.twentyFive:
        return (ok: true, maxUses: 25);
      case _UsagePreset.custom:
        final raw = _customUsesController.text.trim();
        final parsed = int.tryParse(raw);
        if (parsed == null || parsed < 1) {
          setState(
            () => _customUsesError = 'Enter a whole number of 1 or more.',
          );
          return (ok: false, maxUses: null);
        }
        return (ok: true, maxUses: parsed);
    }
  }

  Future<void> _createLink() async {
    if (_minting) return;

    final usage = _resolveMaxUses();
    if (!usage.ok) return;

    setState(() {
      _minting = true;
      _customUsesError = null;
    });

    try {
      final minted = await _repository.mintInviteLink(
        _orgId,
        expiresAt: _resolveExpiry(),
        maxUses: usage.maxUses,
      );
      if (!mounted) return;
      setState(() {
        _freshLink = minted;
        _minting = false;
        // Prepend the new link to the list as an Active row (it can't be shown
        // by a re-fetch with its token, but it belongs in the list view).
        _items = [
          InviteLinkListItem(
            id: minted.id,
            token: minted.token,
            useCount: minted.useCount,
            maxUses: minted.maxUses,
            expiresAt: minted.expiresAt,
            revokedAt: null,
            createdByUserId: '',
            createdAt: minted.createdAt,
          ),
          ..._items,
        ];
      });
    } on InviteLinkException catch (e) {
      if (!mounted) return;
      setState(() => _minting = false);
      switch (e.code) {
        case 'forbidden':
          _showSnack('You do not have permission to create invite links.');
          break;
        case 'organization_not_found':
          _showSnack('This community could not be found.');
          break;
        default:
          _showSnack('Couldn\'t create the link. Please try again.');
      }
    }
  }

  Future<void> _confirmAndRevoke(InviteLinkListItem item) async {
    if (_revokingId != null) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder:
          (ctx) => AlertDialog(
            title: const Text('Turn off this link?'),
            content: const Text(
              'Anyone who has it will no longer be able to join.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: const Text('Cancel'),
              ),
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(true),
                style: TextButton.styleFrom(
                  foregroundColor: AppColors.errorColor(context),
                ),
                child: const Text('Turn off'),
              ),
            ],
          ),
    );

    if (confirmed != true || !mounted) return;

    setState(() => _revokingId = item.id);
    try {
      await _repository.revokeInviteLink(_orgId, item.id);
      if (!mounted) return;
      final revokedAt = _nowUtc;
      setState(() {
        _items = [
          for (final current in _items)
            if (current.id == item.id)
              InviteLinkListItem(
                id: current.id,
                useCount: current.useCount,
                maxUses: current.maxUses,
                expiresAt: current.expiresAt,
                revokedAt: revokedAt,
                createdByUserId: current.createdByUserId,
                createdAt: current.createdAt,
              )
            else
              current,
        ];
        if (_freshLink?.id == item.id) _freshLink = null;
      });
      // Re-fetch the list (not optimistic) so the row reflects the server.
      await _loadList();
    } on InviteLinkException catch (e) {
      if (!mounted) return;
      _showSnack(
        e.code == 'forbidden'
            ? 'You do not have permission to revoke this link.'
            : 'Couldn\'t turn off the link. Please try again.',
      );
    } finally {
      if (mounted) setState(() => _revokingId = null);
    }
  }

  void _copyLink(String url) {
    Clipboard.setData(ClipboardData(text: url));
    _showSnack('Link copied');
  }

  Future<void> _shareLink(String url) async {
    await SharePlus.instance.share(ShareParams(text: url));
  }

  bool _ensureFreshLinkActive(InviteLinkMinted link) {
    final matchingItems = _items.where((item) => item.id == link.id);
    final isActive =
        matchingItems.isNotEmpty
            ? matchingItems.first.statusAt(_nowUtc) ==
                InviteLinkListStatus.active
            : (link.expiresAt == null || link.expiresAt!.isAfter(_nowUtc)) &&
                (link.maxUses == null || link.useCount < link.maxUses!);
    if (isActive) return true;

    setState(() => _freshLink = null);
    _showSnack('This invite link is no longer active.');
    return false;
  }

  bool _ensureListItemActive(InviteLinkListItem item) {
    final currentItems = _items.where((current) => current.id == item.id);
    final current = currentItems.isEmpty ? item : currentItems.first;
    if (current.statusAt(_nowUtc) == InviteLinkListStatus.active &&
        current.token?.isNotEmpty == true) {
      return true;
    }

    setState(() {});
    _showSnack('This invite link is no longer active.');
    return false;
  }

  void _showLinkDetails(InviteLinkListItem item) {
    if (!_ensureListItemActive(item)) return;

    final token = item.token;
    if (token == null || token.trim().isEmpty) {
      _showSnack('The link is unavailable. Create a new link to share it.');
      return;
    }

    final url = DeepLinkService.buildInviteUrl(token);
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.getBackground(context),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder:
          (sheetContext) => SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Invite link',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: AppColors.getTextPrimary(sheetContext),
                    ),
                  ),
                  const SizedBox(height: 16),
                  SelectableText(
                    url,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: AppColors.getTextPrimary(sheetContext),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () {
                            if (_ensureListItemActive(item)) _copyLink(url);
                          },
                          icon: const Icon(Icons.copy_rounded, size: 18),
                          label: const Text('Copy'),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: ElevatedButton.icon(
                          onPressed: () {
                            if (_ensureListItemActive(item)) _shareLink(url);
                          },
                          icon: const Icon(Icons.ios_share_rounded, size: 18),
                          label: const Text('Share'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: () {
                      if (!_ensureListItemActive(item)) return;
                      Navigator.of(sheetContext).pop();
                      InviteQrSheet.show(
                        context,
                        url: DeepLinkService.buildInviteAppUrl(token),
                      );
                    },
                    icon: const Icon(Icons.qr_code_rounded, size: 18),
                    label: const Text('Show QR code'),
                  ),
                ],
              ),
            ),
          ),
    );
  }

  void _showSnack(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.getBackground(context),
      appBar: AppBar(title: const Text('Invite via link')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            widget.group.name,
            style: TextStyle(
              fontSize: 13,
              color: AppColors.getTextSecondary(context),
            ),
          ),
          const SizedBox(height: 12),
          _buildCreateSection(context),
          if (_freshLink != null) ...[
            const SizedBox(height: 16),
            _buildFreshLinkCard(context, _freshLink!),
          ],
          const SizedBox(height: 24),
          Text(
            'Active & past links',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w600,
              color: AppColors.getTextPrimary(context),
            ),
          ),
          const SizedBox(height: 8),
          _buildListSection(context),
        ],
      ),
    );
  }

  Widget _buildCreateSection(BuildContext context) {
    return Card(
      color: AppColors.getCardSurface(context),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Create a new link',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: AppColors.getTextPrimary(context),
              ),
            ),
            const SizedBox(height: 16),
            _fieldLabel(context, 'Expires'),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                _expiryChip(context, 'Never', _ExpiryPreset.never),
                _expiryChip(context, '24h', _ExpiryPreset.h24),
                _expiryChip(context, '7d', _ExpiryPreset.d7),
                _expiryChip(context, '30d', _ExpiryPreset.d30),
              ],
            ),
            const SizedBox(height: 16),
            _fieldLabel(context, 'Usage limit'),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                _usageChip(context, 'Unlimited', _UsagePreset.unlimited),
                _usageChip(context, '1', _UsagePreset.one),
                _usageChip(context, '5', _UsagePreset.five),
                _usageChip(context, '25', _UsagePreset.twentyFive),
                _usageChip(context, 'Custom', _UsagePreset.custom),
              ],
            ),
            if (_usagePreset == _UsagePreset.custom) ...[
              const SizedBox(height: 12),
              TextField(
                controller: _customUsesController,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: InputDecoration(
                  labelText: 'Max uses',
                  hintText: 'e.g. 10',
                  errorText: _customUsesError,
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
              ),
            ],
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: _minting ? null : _createLink,
                child:
                    _minting
                        ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: AppButtonStyles.disabledForeground,
                          ),
                        )
                        : const Text('Create link'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFreshLinkCard(BuildContext context, InviteLinkMinted link) {
    final url = DeepLinkService.buildInviteUrl(link.token);
    final qrUrl = DeepLinkService.buildInviteAppUrl(link.token);
    return Card(
      color: AppColors.getCardSurface(context),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: AppColors.getPrimary(context)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Your new link',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: AppColors.getTextPrimary(context),
              ),
            ),
            const SizedBox(height: 12),
            SelectableText(
              url,
              style: TextStyle(color: AppColors.getTextPrimary(context)),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () {
                      if (_ensureFreshLinkActive(link)) _copyLink(url);
                    },
                    icon: const Icon(Icons.copy_rounded, size: 18),
                    label: const Text('Copy'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: () {
                      if (_ensureFreshLinkActive(link)) _shareLink(url);
                    },
                    icon: const Icon(Icons.ios_share_rounded, size: 18),
                    label: const Text('Share'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: () {
                  if (_ensureFreshLinkActive(link)) {
                    InviteQrSheet.show(context, url: qrUrl);
                  }
                },
                icon: const Icon(Icons.qr_code_rounded, size: 18),
                label: const Text('QR code'),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.info_outline_rounded,
                  size: 16,
                  color: AppColors.warningColor(context),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'You can reopen any active link below to share it again.',
                    style: TextStyle(
                      fontSize: 12,
                      color: AppColors.getTextSecondary(context),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildListSection(BuildContext context) {
    if (_loadingList) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 32),
        child: Center(child: CircularProgressIndicator()),
      );
    }

    if (_listError) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 24),
        child: Column(
          children: [
            Text(
              'Couldn\'t load invite links.',
              style: TextStyle(color: AppColors.getTextSecondary(context)),
            ),
            const SizedBox(height: 12),
            OutlinedButton(onPressed: _loadList, child: const Text('Retry')),
          ],
        ),
      );
    }

    if (_items.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 24),
        child: Center(
          child: Text(
            'No invite links yet.',
            style: TextStyle(color: AppColors.getTextSecondary(context)),
          ),
        ),
      );
    }

    final now = _nowUtc;
    return Column(
      children: [for (final item in _items) _buildLinkRow(context, item, now)],
    );
  }

  Widget _buildLinkRow(
    BuildContext context,
    InviteLinkListItem item,
    DateTime now,
  ) {
    final status = item.statusAt(now);
    final isActive = status == InviteLinkListStatus.active;
    final canShare = isActive && item.token?.isNotEmpty == true;
    final isRevoking = _revokingId == item.id;

    return Opacity(
      opacity: isActive ? 1.0 : 0.6,
      child: Card(
        color: AppColors.getCardSurface(context),
        child: InkWell(
          onTap: canShare ? () => _showLinkDetails(item) : null,
          borderRadius: BorderRadius.circular(12),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _statusChip(context, status),
                      const SizedBox(height: 6),
                      Text(
                        _usesLabel(item),
                        style: TextStyle(
                          color: AppColors.getTextPrimary(context),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        _expiryLabel(item, now),
                        style: TextStyle(
                          fontSize: 12,
                          color: AppColors.getTextSecondary(context),
                        ),
                      ),
                      if (item.createdAt != null) ...[
                        const SizedBox(height: 2),
                        Text(
                          'Created ${DateFormat.yMMMd().format(item.createdAt!.toLocal())}',
                          style: TextStyle(
                            fontSize: 12,
                            color: AppColors.getTextHint(context),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (isActive)
                  isRevoking
                      ? const Padding(
                        padding: EdgeInsets.all(8),
                        child: SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      )
                      : Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (canShare) const Icon(Icons.chevron_right_rounded),
                          TextButton(
                            onPressed: () => _confirmAndRevoke(item),
                            style: TextButton.styleFrom(
                              foregroundColor: AppColors.errorColor(context),
                            ),
                            child: const Text('Revoke'),
                          ),
                        ],
                      ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  String _usesLabel(InviteLinkListItem item) {
    if (item.maxUses == null) {
      return '${item.useCount} uses';
    }
    return '${item.useCount} / ${item.maxUses} uses';
  }

  String _expiryLabel(InviteLinkListItem item, DateTime now) {
    final expiresAt = item.expiresAt;
    if (expiresAt == null) return 'Never expires';
    final diff = expiresAt.difference(now);
    if (diff.isNegative) return 'Expired';
    if (diff.inDays >= 1) return 'Expires in ${diff.inDays}d';
    if (diff.inHours >= 1) return 'Expires in ${diff.inHours}h';
    return 'Expires soon';
  }

  Widget _statusChip(BuildContext context, InviteLinkListStatus status) {
    final (label, color) = switch (status) {
      InviteLinkListStatus.active => ('Active', AppColors.getPrimary(context)),
      InviteLinkListStatus.expired => (
        'Expired',
        AppColors.getTextSecondary(context),
      ),
      InviteLinkListStatus.exhausted => (
        'Exhausted',
        AppColors.warningColor(context),
      ),
      InviteLinkListStatus.revoked => (
        'Revoked',
        AppColors.errorColor(context),
      ),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
  }

  Widget _fieldLabel(BuildContext context, String text) {
    return Text(
      text,
      style: TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w500,
        color: AppColors.getTextSecondary(context),
      ),
    );
  }

  Widget _expiryChip(BuildContext context, String label, _ExpiryPreset preset) {
    return ChoiceChip(
      label: Text(label),
      selected: _expiryPreset == preset,
      onSelected:
          _minting ? null : (_) => setState(() => _expiryPreset = preset),
    );
  }

  Widget _usageChip(BuildContext context, String label, _UsagePreset preset) {
    return ChoiceChip(
      label: Text(label),
      selected: _usagePreset == preset,
      onSelected:
          _minting
              ? null
              : (_) => setState(() {
                _usagePreset = preset;
                _customUsesError = null;
              }),
    );
  }
}
