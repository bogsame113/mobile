import 'package:veryfyd/core/constants/app_button_styles.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:veryfyd/core/constants/colors.dart';
import 'package:veryfyd/features/post/models/creator_studio_dashboard_model.dart';
import 'package:veryfyd/features/post/models/creator_studio_trend.dart';
import 'package:veryfyd/features/post/pages/hashtag_posts_page.dart';
import 'package:veryfyd/features/post/repositories/post_repository.dart';
import 'package:veryfyd/features/post/widgets/creator_studio_trend_chart.dart';

class CreatorStudioDashboardPage extends StatefulWidget {
  const CreatorStudioDashboardPage({super.key});

  @override
  State<CreatorStudioDashboardPage> createState() =>
      _CreatorStudioDashboardPageState();
}

class _CreatorStudioDashboardPageState
    extends State<CreatorStudioDashboardPage> {
  final PostRepository _repository = PostRepository();
  final NumberFormat _compactNumberFormat = NumberFormat.compact();
  final DateFormat _publishedAtFormat = DateFormat('MMM d, h:mm a');

  CreatorStudioDashboard? _dashboard;
  bool _isLoading = true;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _loadDashboard();
  }

  Future<void> _loadDashboard() async {
    if (!mounted) return;
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final dashboard = await _repository.getCreatorStudioDashboard();
      if (!mounted) return;
      setState(() {
        _dashboard = dashboard;
        _isLoading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _errorMessage = _buildFriendlyError(error);
        _isLoading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final dashboard = _dashboard;

    return Scaffold(
      backgroundColor: AppColors.getBackground(context),
      appBar: AppBar(
        title: const Text('Creator Studio'),
        backgroundColor: AppColors.getBackground(context),
        foregroundColor: AppColors.getTextPrimary(context),
        elevation: 0,
      ),
      body: RefreshIndicator(
        onRefresh: _loadDashboard,
        color: AppColors.primary,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          children: [
            _buildHeader(context, dashboard),
            const SizedBox(height: 16),
            if (_isLoading && dashboard == null)
              const Padding(
                padding: EdgeInsets.only(top: 56),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_errorMessage != null && dashboard == null)
              _buildErrorState(context)
            else if (dashboard == null || dashboard.totalPosts == 0)
              _buildEmptyState(context)
            else ...[
              _buildOverviewGrid(context, dashboard),
              const SizedBox(height: 16),
              _buildTrendSection(context, dashboard),
              const SizedBox(height: 16),
              _buildAudienceSection(context, dashboard),
              const SizedBox(height: 16),
              _buildHashtagSection(context, dashboard),
              const SizedBox(height: 16),
              _buildTopPostsSection(context, dashboard),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildHeader(BuildContext context, CreatorStudioDashboard? dashboard) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF101828), Color(0xFF1F2937), Color(0xFF7C2D12)],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.insights_rounded, color: Colors.white, size: 24),
              SizedBox(width: 10),
              Text(
                'Creator Studio Lite',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            'Track views, playback completion, shares, and your best-performing posts in one place.',
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.82),
              fontSize: 13.5,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _headerPill(
                label:
                    dashboard == null
                        ? 'Loading overview'
                        : '${_formatCompact(dashboard.totalPosts)} posts tracked',
              ),
              _headerPill(
                label:
                    dashboard?.lastPublishedAt != null
                        ? 'Latest post ${DateFormat('MMM d').format(dashboard!.lastPublishedAt!.toLocal())}'
                        : 'Ready for creator insights',
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _headerPill({required String label}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
      ),
      child: Text(
        label,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 12.5,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  Widget _buildOverviewGrid(
    BuildContext context,
    CreatorStudioDashboard dashboard,
  ) {
    return Wrap(
      spacing: 12,
      runSpacing: 12,
      children: [
        _buildOverviewCard(
          context,
          icon: Icons.grid_view_rounded,
          label: 'Posts',
          value: _formatCompact(dashboard.totalPosts),
          detail: '${_formatCompact(dashboard.mediaPostsCount)} with media',
        ),
        _buildOverviewCard(
          context,
          icon: Icons.visibility_outlined,
          label: 'Views',
          value: _formatCompact(dashboard.totalViews),
          detail: '${_formatCompact(dashboard.uniqueViewers)} unique viewers',
        ),
        _buildOverviewCard(
          context,
          icon: Icons.share_outlined,
          label: 'Share Actions',
          value: _formatCompact(dashboard.totalShareActions),
          detail: '${_formatCompact(dashboard.totalComments)} comments',
        ),
        _buildOverviewCard(
          context,
          icon: Icons.play_circle_outline_rounded,
          label: 'Completion',
          value: '${dashboard.averageCompletionRate.toStringAsFixed(1)}%',
          detail:
              '${_formatCompact(dashboard.completedWatchSessions)} completed of ${_formatCompact(dashboard.totalWatchSessions)} sessions',
        ),
        _buildOverviewCard(
          context,
          icon: Icons.trending_up_rounded,
          label: 'Engagement rate',
          value: '${dashboard.engagementRate.toStringAsFixed(1)}%',
          detail:
              '${_formatCompact(dashboard.totalReactions)} reactions • ${_formatCompact(dashboard.totalComments)} comments • ${_formatCompact(dashboard.totalShareActions)} shares',
          fullWidth: true,
        ),
      ],
    );
  }

  Widget _buildOverviewCard(
    BuildContext context, {
    required IconData icon,
    required String label,
    required String value,
    required String detail,
    bool fullWidth = false,
  }) {
    final screenWidth = MediaQuery.of(context).size.width;
    final cardWidth = fullWidth ? screenWidth - 32 : (screenWidth - 44) / 2;

    return Container(
      width: cardWidth,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.getCardSurface(context),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.getDivider(context)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: AppColors.primary),
          const SizedBox(height: 14),
          Text(
            value,
            style: TextStyle(
              color: AppColors.getTextPrimary(context),
              fontSize: 22,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            label,
            style: TextStyle(
              color: AppColors.getTextPrimary(context),
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            detail,
            style: TextStyle(
              color: AppColors.getTextSecondary(context),
              fontSize: 12.5,
              height: 1.35,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTrendSection(
    BuildContext context,
    CreatorStudioDashboard dashboard,
  ) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
      decoration: BoxDecoration(
        color: AppColors.getCardSurface(context),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.getDivider(context)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Performance trend',
            style: TextStyle(
              color: AppColors.getTextPrimary(context),
              fontSize: 16,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Views, reactions, comments, and shares of your top posts by publish date.',
            style: TextStyle(
              color: AppColors.getTextSecondary(context),
              fontSize: 12.5,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 16),
          CreatorStudioTrendChart(
            points: buildCreatorStudioTrend(dashboard.topPosts),
            gridColor: AppColors.getDivider(context),
            labelColor: AppColors.getTextSecondary(context),
          ),
        ],
      ),
    );
  }

  Widget _buildAudienceSection(
    BuildContext context,
    CreatorStudioDashboard dashboard,
  ) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.getCardSurface(context),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.getDivider(context)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Audience health',
            style: TextStyle(
              color: AppColors.getTextPrimary(context),
              fontSize: 16,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'These signals come from playback progress and engagement across your posts.',
            style: TextStyle(
              color: AppColors.getTextSecondary(context),
              fontSize: 12.5,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _metricChip(
                context,
                icon: Icons.groups_2_outlined,
                label:
                    '${_formatCompact(dashboard.uniqueViewers)} unique viewers',
              ),
              _metricChip(
                context,
                icon: Icons.slow_motion_video_outlined,
                label:
                    '${_formatCompact(dashboard.totalWatchSessions)} watch sessions',
              ),
              _metricChip(
                context,
                icon: Icons.flag_circle_outlined,
                label:
                    '${_formatCompact(dashboard.completedWatchSessions)} completed sessions',
              ),
              _metricChip(
                context,
                icon: Icons.favorite_border_rounded,
                label: '${_formatCompact(dashboard.totalReactions)} reactions',
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _metricChip(
    BuildContext context, {
    required IconData icon,
    required String label,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.getBackground(context),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: AppColors.primary),
          const SizedBox(width: 8),
          Text(
            label,
            style: TextStyle(
              color: AppColors.getTextPrimary(context),
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTopPostsSection(
    BuildContext context,
    CreatorStudioDashboard dashboard,
  ) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.getCardSurface(context),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.getDivider(context)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Top-performing posts',
            style: TextStyle(
              color: AppColors.getTextPrimary(context),
              fontSize: 16,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Ranked by views, shares, reactions, comments, and playback completion.',
            style: TextStyle(
              color: AppColors.getTextSecondary(context),
              fontSize: 12.5,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 14),
          if (dashboard.topPosts.isEmpty)
            Text(
              'No post performance data yet. Publish a few posts and watch this section fill in.',
              style: TextStyle(
                color: AppColors.getTextSecondary(context),
                fontSize: 13,
              ),
            )
          else
            ...dashboard.topPosts.asMap().entries.map(
              (entry) => Padding(
                padding: EdgeInsets.only(
                  bottom: entry.key == dashboard.topPosts.length - 1 ? 0 : 12,
                ),
                child: _buildTopPostCard(
                  context,
                  rank: entry.key + 1,
                  item: entry.value,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildHashtagSection(
    BuildContext context,
    CreatorStudioDashboard dashboard,
  ) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.getCardSurface(context),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.getDivider(context)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Hashtag momentum',
            style: TextStyle(
              color: AppColors.getTextPrimary(context),
              fontSize: 16,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'See which hashtags are driving views, shares, reactions, and watch completion.',
            style: TextStyle(
              color: AppColors.getTextSecondary(context),
              fontSize: 12.5,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 14),
          if (dashboard.topHashtags.isEmpty)
            Text(
              'No hashtag performance data yet. Add hashtags to posts to start tracking momentum here.',
              style: TextStyle(
                color: AppColors.getTextSecondary(context),
                fontSize: 13,
              ),
            )
          else
            ...dashboard.topHashtags.asMap().entries.map(
              (entry) => Padding(
                padding: EdgeInsets.only(
                  bottom:
                      entry.key == dashboard.topHashtags.length - 1 ? 0 : 12,
                ),
                child: _buildHashtagCard(
                  context,
                  rank: entry.key + 1,
                  item: entry.value,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildHashtagCard(
    BuildContext context, {
    required int rank,
    required CreatorStudioHashtagInsight item,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => _openHashtagPosts(item.hashtag),
        borderRadius: BorderRadius.circular(18),
        child: Ink(
          decoration: BoxDecoration(
            color: AppColors.getBackground(context),
            borderRadius: BorderRadius.circular(18),
          ),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 34,
                      height: 34,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: AppColors.primary.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        '$rank',
                        style: const TextStyle(
                          color: AppColors.primary,
                          fontWeight: FontWeight.w700,
                          fontSize: 15,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.hashtag,
                            style: TextStyle(
                              color: AppColors.getTextPrimary(context),
                              fontSize: 15.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '${_formatCompact(item.postCount)} tagged posts • ${_formatCompact(item.mediaPostsCount)} with media',
                            style: TextStyle(
                              color: AppColors.getTextSecondary(context),
                              fontSize: 12.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Icon(
                      Icons.arrow_forward_ios_rounded,
                      color: AppColors.getTextHint(context),
                      size: 16,
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _metricChip(
                      context,
                      icon: Icons.visibility_outlined,
                      label: '${_formatCompact(item.totalViews)} views',
                    ),
                    _metricChip(
                      context,
                      icon: Icons.share_outlined,
                      label: '${_formatCompact(item.totalShareActions)} shares',
                    ),
                    _metricChip(
                      context,
                      icon: Icons.favorite_border_rounded,
                      label: '${_formatCompact(item.totalReactions)} reactions',
                    ),
                    _metricChip(
                      context,
                      icon: Icons.mode_comment_outlined,
                      label: '${_formatCompact(item.totalComments)} comments',
                    ),
                    _metricChip(
                      context,
                      icon: Icons.play_circle_outline_rounded,
                      label:
                          '${item.averageCompletionRate.toStringAsFixed(1)}% completion',
                    ),
                    _metricChip(
                      context,
                      icon: Icons.bolt_rounded,
                      label:
                          '${item.performanceScore.toStringAsFixed(0)} momentum',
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

  Widget _buildTopPostCard(
    BuildContext context, {
    required int rank,
    required CreatorStudioTopPost item,
  }) {
    final post = item.post;
    final title =
        post.title.trim().isNotEmpty
            ? post.title.trim()
            : _excerpt(post.content.trim(), fallback: 'Untitled post');
    final subtitle =
        post.content.trim().isNotEmpty &&
                title !=
                    _excerpt(post.content.trim(), fallback: 'Untitled post')
            ? _excerpt(post.content.trim())
            : null;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.getBackground(context),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 34,
                height: 34,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: AppColors.primary.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  '$rank',
                  style: const TextStyle(
                    color: AppColors.primary,
                    fontWeight: FontWeight.w700,
                    fontSize: 15,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: AppColors.getTextPrimary(context),
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      _publishedAtFormat.format(post.publishedAt.toLocal()),
                      style: TextStyle(
                        color: AppColors.getTextSecondary(context),
                        fontSize: 12.5,
                      ),
                    ),
                  ],
                ),
              ),
              if (post.isPinned)
                const Icon(
                  Icons.push_pin_rounded,
                  color: AppColors.primary,
                  size: 18,
                ),
            ],
          ),
          if (subtitle != null) ...[
            const SizedBox(height: 10),
            Text(
              subtitle,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: AppColors.getTextSecondary(context),
                fontSize: 13,
                height: 1.4,
              ),
            ),
          ],
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _metricChip(
                context,
                icon: Icons.visibility_outlined,
                label: '${_formatCompact(item.totalViews)} views',
              ),
              _metricChip(
                context,
                icon: Icons.share_outlined,
                label: '${_formatCompact(item.totalShareActions)} shares',
              ),
              _metricChip(
                context,
                icon: Icons.play_circle_outline_rounded,
                label:
                    '${item.averageCompletionRate.toStringAsFixed(1)}% completion',
              ),
              _metricChip(
                context,
                icon: Icons.bar_chart_rounded,
                label: '${item.performanceScore.toStringAsFixed(0)} score',
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildErrorState(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 56),
      child: Column(
        children: [
          Icon(
            Icons.insights_outlined,
            size: 56,
            color: AppColors.getTextHint(context),
          ),
          const SizedBox(height: 12),
          Text(
            'Unable to load creator dashboard',
            style: TextStyle(
              color: AppColors.getTextPrimary(context),
              fontSize: 18,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            _errorMessage ?? 'Please try again.',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: AppColors.getTextSecondary(context),
              fontSize: 13.5,
              height: 1.45,
            ),
          ),
          const SizedBox(height: 16),
          ElevatedButton(
            onPressed: _loadDashboard,
            style: AppButtonStyles.primary(context),
            child: const Text('Retry'),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 56),
      child: Column(
        children: [
          Icon(
            Icons.dashboard_customize_outlined,
            size: 56,
            color: AppColors.getTextHint(context),
          ),
          const SizedBox(height: 12),
          Text(
            'Your creator dashboard is ready',
            style: TextStyle(
              color: AppColors.getTextPrimary(context),
              fontSize: 18,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Publish posts and videos to start collecting views, shares, and playback completion data.',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: AppColors.getTextSecondary(context),
              fontSize: 13.5,
              height: 1.45,
            ),
          ),
        ],
      ),
    );
  }

  String _formatCompact(int value) {
    return _compactNumberFormat.format(value);
  }

  String _excerpt(String value, {String fallback = ''}) {
    if (value.isEmpty) return fallback;
    if (value.length <= 96) return value;
    return '${value.substring(0, 93).trimRight()}...';
  }

  Future<void> _openHashtagPosts(String hashtag) async {
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => HashtagPostsPage(hashtag: hashtag),
      ),
    );
  }

  String _buildFriendlyError(Object error) {
    final message = error.toString();
    if (message.contains('404')) {
      return 'The creator dashboard endpoint is not available yet on this environment.';
    }
    if (message.contains('401')) {
      return 'Your session expired. Please sign in again.';
    }
    return 'We could not fetch your studio metrics right now.';
  }
}
