import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:veryfyd/core/constants/colors.dart';
import 'package:veryfyd/features/group/models/community_audit_log_model.dart';
import 'package:veryfyd/features/group/repositories/group_repository.dart';

class CommunityAuditLogPage extends StatefulWidget {
  final String groupId;
  final GroupRepository repository;

  CommunityAuditLogPage({
    super.key,
    required this.groupId,
    GroupRepository? repository,
  }) : repository = repository ?? GroupRepository();

  @override
  State<CommunityAuditLogPage> createState() => _CommunityAuditLogPageState();
}

class _CommunityAuditLogPageState extends State<CommunityAuditLogPage> {
  static const int _pageSize = 50;
  final ScrollController _scrollController = ScrollController();
  final DateFormat _dateFormat = DateFormat('MMM d, yyyy h:mm a');

  final List<CommunityAuditLog> _logs = <CommunityAuditLog>[];
  bool _isLoading = true;
  bool _isLoadingMore = false;
  bool _hasNextPage = false;
  int _currentPage = 1;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    _load(reset: true);
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_isLoading || _isLoadingMore || !_hasNextPage) return;
    if (_scrollController.position.pixels >=
        _scrollController.position.maxScrollExtent - 240) {
      _load(reset: false);
    }
  }

  Future<void> _load({required bool reset}) async {
    if (reset) {
      setState(() {
        _isLoading = true;
        _errorMessage = null;
        _currentPage = 1;
      });
    } else {
      setState(() => _isLoadingMore = true);
    }

    try {
      final nextPage = reset ? 1 : _currentPage + 1;
      final response = await widget.repository.getCommunityAuditLogs(
        groupId: widget.groupId,
        pageNumber: nextPage,
        pageSize: _pageSize,
      );

      if (!mounted) return;
      setState(() {
        if (reset) {
          _logs
            ..clear()
            ..addAll(response.items);
        } else {
          _logs.addAll(response.items);
        }
        _currentPage = response.currentPage;
        _hasNextPage = response.hasNextPage;
        _isLoading = false;
        _isLoadingMore = false;
        _errorMessage = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _isLoadingMore = false;
        _errorMessage = error.toString();
      });
    }
  }

  Future<void> _refresh() => _load(reset: true);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.getBackground(context),
      appBar: AppBar(title: const Text('Audit Log')),
      body: RefreshIndicator(
        color: AppColors.getPrimary(context),
        onRefresh: _refresh,
        child: _buildBody(context),
      ),
    );
  }

  Widget _buildBody(BuildContext context) {
    if (_isLoading && _logs.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_errorMessage != null && _logs.isEmpty) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(24, 56, 24, 120),
        children: [
          Icon(
            Icons.receipt_long_outlined,
            size: 48,
            color: AppColors.getTextSecondary(context),
          ),
          const SizedBox(height: 16),
          Text(
            'Could not load audit log.',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          Text(
            _errorMessage!,
            textAlign: TextAlign.center,
            style: TextStyle(color: AppColors.getTextSecondary(context)),
          ),
        ],
      );
    }

    if (_logs.isEmpty) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(24, 64, 24, 120),
        children: [
          Icon(
            Icons.history_toggle_off_rounded,
            size: 48,
            color: AppColors.getTextSecondary(context),
          ),
          const SizedBox(height: 16),
          Text(
            'No audit activity yet.',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleMedium,
          ),
        ],
      );
    }

    return ListView.separated(
      controller: _scrollController,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 120),
      itemCount: _logs.length + (_isLoadingMore ? 1 : 0),
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        if (index >= _logs.length) {
          return const Padding(
            padding: EdgeInsets.all(16),
            child: Center(child: CircularProgressIndicator()),
          );
        }

        return _AuditLogTile(log: _logs[index], dateFormat: _dateFormat);
      },
    );
  }
}

class _AuditLogTile extends StatelessWidget {
  final CommunityAuditLog log;
  final DateFormat dateFormat;

  const _AuditLogTile({required this.log, required this.dateFormat});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final targetText = _targetText;
    return Card(
      margin: EdgeInsets.zero,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: BorderSide(color: AppColors.getDivider(context)),
      ),
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: AppColors.getPrimary(context).withValues(alpha: 0.12),
          foregroundColor: AppColors.getPrimary(context),
          child: Icon(_iconForAction(log.actionType), size: 20),
        ),
        title: Text(
          '${log.actorName} ${log.actionLabel}',
          style: theme.textTheme.bodyMedium?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (targetText.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(targetText),
            ],
            if (_valueText.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(_valueText),
            ],
            const SizedBox(height: 4),
            Text(
              dateFormat.format(log.createdAt.toLocal()),
              style: TextStyle(
                color: AppColors.getTextSecondary(context),
                fontSize: 12,
              ),
            ),
          ],
        ),
      ),
    );
  }

  String get _targetText {
    if (log.actionType == 'role_changed') {
      return 'Member: ${log.targetUserName}';
    }

    if (log.actionType == 'member_removed') {
      return 'Member: ${log.targetUserName}';
    }

    final title = log.metadata['postTitle'] ?? log.metadata['title'];
    if (title != null && title.trim().isNotEmpty) {
      return 'Post: $title';
    }

    if (log.targetId.trim().isNotEmpty) {
      return 'Post ID: ${log.targetId}';
    }

    return '';
  }

  String get _valueText {
    if (log.previousValue.isEmpty && log.newValue.isEmpty) {
      return '';
    }
    if (log.previousValue.isEmpty) {
      return 'Set to ${log.newValue}';
    }
    if (log.newValue.isEmpty) {
      return 'Was ${log.previousValue}';
    }
    return '${log.previousValue} -> ${log.newValue}';
  }

  static IconData _iconForAction(String actionType) {
    switch (actionType) {
      case 'role_changed':
        return Icons.manage_accounts_outlined;
      case 'post_deleted':
        return Icons.delete_outline_rounded;
      case 'post_hidden':
      case 'post_shown':
      case 'post_approved':
      case 'post_rejected':
        return Icons.visibility_outlined;
      case 'comments_enabled':
      case 'comments_disabled':
        return Icons.mode_comment_outlined;
      case 'post_pinned':
      case 'post_unpinned':
        return Icons.push_pin_outlined;
      case 'post_locked':
      case 'post_unlocked':
        return Icons.lock_outline_rounded;
      case 'member_removed':
        return Icons.person_remove_outlined;
      default:
        return Icons.receipt_long_outlined;
    }
  }
}
