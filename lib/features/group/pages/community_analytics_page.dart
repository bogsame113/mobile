import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:veryfyd/core/constants/colors.dart';
import 'package:veryfyd/features/group/models/group_analytics_model.dart';
import 'package:veryfyd/features/group/models/group_top_member_model.dart';
import 'package:veryfyd/features/group/repositories/group_repository.dart';
import 'package:veryfyd/features/group/widgets/analytics/analytics_metric_card.dart';
import 'package:veryfyd/features/group/widgets/analytics/engagement_bar_chart.dart';
import 'package:veryfyd/features/group/widgets/analytics/growth_line_chart.dart';
import 'package:veryfyd/features/group/widgets/analytics/trust_score_gauge.dart';
import 'package:veryfyd/features/group/widgets/ranked_members_sheet.dart';
import 'package:veryfyd/features/group/widgets/top_members_strip.dart';
import 'package:veryfyd/features/profile/repositories/verification_repository.dart';

/// Creator-only community analytics dashboard: trust score, member growth,
/// post engagement, and top contributors. Each section loads independently so
/// one failed call never blanks the page.
class CommunityAnalyticsPage extends StatefulWidget {
  final String groupId;
  final GroupRepository repository;
  final VerificationRepository verificationRepository;

  CommunityAnalyticsPage({
    super.key,
    required this.groupId,
    GroupRepository? repository,
    VerificationRepository? verificationRepository,
  }) : repository = repository ?? GroupRepository(),
       verificationRepository = verificationRepository ?? VerificationRepository();

  @override
  State<CommunityAnalyticsPage> createState() => _CommunityAnalyticsPageState();
}

class _CommunityAnalyticsPageState extends State<CommunityAnalyticsPage> {
  final NumberFormat _compact = NumberFormat.compact();

  bool _isLoading = true;

  MemberGrowthAnalytics? _growth;
  GroupEngagementAnalytics? _engagement;
  GroupTrustAnalytics? _trust;
  GroupTopMembersResponse? _topMembers;
  Map<String, bool> _verifiedById = const <String, bool>{};

  // True when a section's call finished (or threw) without producing data, so
  // we show its inline soft-failure affordance instead of hiding silently.
  // Top members is intentionally excluded: a null result hides that card.
  bool _growthFailed = false;
  bool _engagementFailed = false;
  bool _trustFailed = false;

  // Set when every section failed with a permission error (401/403); the page
  // then renders a single owner-only message instead of generic failures.
  bool _permissionDenied = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() {
      _isLoading = true;
      _permissionDenied = false;
    });

    // Kick off all four calls concurrently; each is isolated so one non-503
    // failure degrades only its section instead of blanking the page.
    final results = await Future.wait([
      _safe(() => widget.repository.getGroupTrust(groupId: widget.groupId)),
      _safe(() => widget.repository.getMemberGrowth(groupId: widget.groupId)),
      _safe(() => widget.repository.getGroupEngagement(groupId: widget.groupId)),
      _safe(() => widget.repository.getGroupTopMembers(groupId: widget.groupId)),
    ]);

    final trust = results[0] as _SectionResult<GroupTrustAnalytics>;
    final growth = results[1] as _SectionResult<MemberGrowthAnalytics>;
    final engagement = results[2] as _SectionResult<GroupEngagementAnalytics>;
    final topMembers = results[3] as _SectionResult<GroupTopMembersResponse>;

    // Verified ticks for the top-contributors strip: isolated so its failure
    // never blanks the page (defaults to empty => no ticks).
    final topMemberIds =
        topMembers.value?.members.map((m) => m.userId).toList() ?? const <String>[];
    final verifiedById =
        topMemberIds.isEmpty
            ? const <String, bool>{}
            : await _safeMap(() => widget.verificationRepository.getBulkVerification(topMemberIds));

    if (!mounted) return;
    setState(() {
      _trust = trust.value;
      _trustFailed = trust.failed;
      _growth = growth.value;
      _growthFailed = growth.failed;
      _engagement = engagement.value;
      _engagementFailed = engagement.failed;
      _topMembers = topMembers.value;
      _verifiedById = verifiedById;
      // Defensive: a non-creator who reaches the page gets 401/403 on every
      // section. Only surface the owner-only message when nothing loaded.
      _permissionDenied =
          trust.value == null &&
          growth.value == null &&
          engagement.value == null &&
          topMembers.value == null &&
          [
            trust.statusCode,
            growth.statusCode,
            engagement.statusCode,
            topMembers.statusCode,
          ].any((code) => code == 401 || code == 403);
      _isLoading = false;
    });
  }

  /// Runs [call]; returns the value plus a "failed" flag. A thrown error or a
  /// null result both flag the section as failed (so it shows the soft notice).
  /// Captures the [GroupNetworkException] status code when present so the page
  /// can detect permission errors.
  Future<_SectionResult<T>> _safe<T>(Future<T?> Function() call) async {
    try {
      final value = await call();
      return _SectionResult<T>(value: value, failed: value == null);
    } on GroupNetworkException catch (e) {
      return _SectionResult<T>(value: null, failed: true, statusCode: e.statusCode);
    } catch (_) {
      return _SectionResult<T>(value: null, failed: true);
    }
  }

  /// Like [_safe] but for the verification fetch, which returns a non-null map.
  /// Any failure yields an empty map so verified ticks simply do not render.
  Future<Map<String, bool>> _safeMap(Future<Map<String, bool>> Function() call) async {
    try {
      return await call();
    } catch (_) {
      return const <String, bool>{};
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.getBackground(context),
      appBar: AppBar(
        title: const Text('Community Analytics'),
        backgroundColor: AppColors.getBackground(context),
        foregroundColor: AppColors.getTextPrimary(context),
        elevation: 0,
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        color: AppColors.getPrimary(context),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          children: [
            // Only show the full-page spinner on the initial load when no data
            // is present yet. During pull-to-refresh the existing content stays
            // visible (RefreshIndicator shows its own indicator).
            if (_isLoading &&
                _trust == null &&
                _growth == null &&
                _engagement == null &&
                _topMembers == null)
              const Padding(
                padding: EdgeInsets.only(top: 80),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_permissionDenied)
              Padding(
                padding: const EdgeInsets.only(top: 80),
                child: Center(
                  child: Text(
                    'Only the group owner can view analytics.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: AppColors.getTextSecondary(context), fontSize: 14),
                  ),
                ),
              )
            else ...[
              _buildTrustSection(context),
              const SizedBox(height: 16),
              _buildGrowthSection(context),
              const SizedBox(height: 16),
              _buildEngagementSection(context),
              const SizedBox(height: 16),
              _buildTopContributorsSection(context),
            ],
          ],
        ),
      ),
    );
  }

  Widget _card(BuildContext context, {required Widget child}) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.getCardSurface(context),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.getDivider(context)),
      ),
      child: child,
    );
  }

  Widget _sectionTitle(BuildContext context, String title) {
    return Text(
      title,
      style: TextStyle(
        color: AppColors.getTextPrimary(context),
        fontSize: 16,
        fontWeight: FontWeight.w700,
      ),
    );
  }

  Widget _softFailure(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Row(
        children: [
          Icon(Icons.error_outline_rounded, size: 18, color: AppColors.getTextSecondary(context)),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              "Couldn't load this section.",
              style: TextStyle(color: AppColors.getTextSecondary(context), fontSize: 13),
            ),
          ),
          TextButton(onPressed: _load, child: const Text('Retry')),
        ],
      ),
    );
  }

  Widget _buildTrustSection(BuildContext context) {
    final trust = _trust;
    return _card(
      context,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _sectionTitle(context, 'Trust score'),
          if (_trustFailed || trust == null)
            _softFailure(context)
          else ...[
            const SizedBox(height: 12),
            Center(child: TrustScoreGauge(percent: trust.trustScorePct)),
            const SizedBox(height: 12),
            Text(
              '${_compact.format(trust.verifiedMemberCount)} of '
              '${_compact.format(trust.memberCount)} members identity-verified',
              style: TextStyle(color: AppColors.getTextSecondary(context), fontSize: 13),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _chip(context, 'Email ${_compact.format(trust.breakdown.emailVerified)}'),
                _chip(context, 'Identity ${_compact.format(trust.breakdown.identityVerified)}'),
                _chip(context, 'Unverified ${_compact.format(trust.breakdown.unverified)}'),
              ],
            ),
            if (trust.partial) ...[
              const SizedBox(height: 10),
              Text(
                'Partial data — some verification checks were unavailable.',
                style: TextStyle(color: AppColors.getTextSecondary(context), fontSize: 12.5),
              ),
            ],
          ],
        ],
      ),
    );
  }

  Widget _buildGrowthSection(BuildContext context) {
    final growth = _growth;
    return _card(
      context,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _sectionTitle(context, 'Member growth'),
          if (_growthFailed || growth == null)
            _softFailure(context)
          else ...[
            const SizedBox(height: 6),
            Text(
              '${_compact.format(growth.totalMembers)} members  •  '
              '+${_compact.format(growth.newMembersInWindow)} '
              '(${growth.growthRatePct.toStringAsFixed(1)}%) in ${growth.windowDays}d',
              style: TextStyle(color: AppColors.getTextSecondary(context), fontSize: 13),
            ),
            const SizedBox(height: 14),
            GrowthLineChart(series: growth.series),
          ],
        ],
      ),
    );
  }

  Widget _buildEngagementSection(BuildContext context) {
    final e = _engagement;
    final cardWidth = (MediaQuery.of(context).size.width - 32 - 32 - 12) / 2;
    return _card(
      context,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _sectionTitle(context, 'Post engagement'),
          if (_engagementFailed || e == null)
            _softFailure(context)
          else ...[
            const SizedBox(height: 14),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                AnalyticsMetricCard(
                  icon: Icons.grid_view_rounded,
                  label: 'Posts',
                  value: _compact.format(e.totalPosts),
                  width: cardWidth,
                ),
                AnalyticsMetricCard(
                  icon: Icons.favorite_border_rounded,
                  label: 'Reactions',
                  value: _compact.format(e.totalReactions),
                  width: cardWidth,
                ),
                AnalyticsMetricCard(
                  icon: Icons.mode_comment_outlined,
                  label: 'Comments',
                  value: _compact.format(e.totalComments),
                  width: cardWidth,
                ),
                AnalyticsMetricCard(
                  icon: Icons.visibility_outlined,
                  label: 'Views',
                  value: _compact.format(e.totalViews),
                  width: cardWidth,
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              '${e.avgEngagementPerPost.toStringAsFixed(1)} avg engagement / post  •  '
              '${_compact.format(e.activeAuthors)} active authors',
              style: TextStyle(color: AppColors.getTextSecondary(context), fontSize: 13),
            ),
            const SizedBox(height: 14),
            EngagementBarChart(trend: e.trend),
          ],
        ],
      ),
    );
  }

  Widget _buildTopContributorsSection(BuildContext context) {
    final top = _topMembers;
    // A null result (e.g. HTTP 503 — ranking not ready) hides the whole card,
    // matching getGroupTopMembers's graceful-hide semantics. Other sections
    // keep their soft-failure notice instead.
    if (top == null) {
      return const SizedBox.shrink();
    }
    return _card(
      context,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _sectionTitle(context, 'Top contributors'),
          const SizedBox(height: 12),
          TopMembersStrip(
            topMembers: top.members,
            verifiedById: _verifiedById,
            onSeeAll: () => _openRankedMembers(top.members),
          ),
        ],
      ),
    );
  }

  Widget _chip(BuildContext context, String label) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: AppColors.getBackground(context),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: AppColors.getTextPrimary(context),
          fontSize: 12.5,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  Future<void> _openRankedMembers(List<GroupTopMember> members) async {
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.getBackground(context),
      builder:
          (sheetContext) => RankedMembersSheet(
            groupId: widget.groupId,
            memberCount: members.length,
            topMembers: members,
            groupRepository: widget.repository,
            verificationRepository: widget.verificationRepository,
          ),
    );
  }
}

class _SectionResult<T> {
  final T? value;
  final bool failed;
  final int? statusCode;
  const _SectionResult({required this.value, required this.failed, this.statusCode});
}
