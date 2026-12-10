import 'package:flutter/material.dart';
import 'package:get_it/get_it.dart';
import 'package:veryfyd/core/constants/colors.dart';
import 'package:veryfyd/features/minor_accounts/models/minor_child_summary.dart';
import 'package:veryfyd/features/minor_accounts/repositories/minor_accounts_repository.dart';

class ManageChildrenPage extends StatefulWidget {
  const ManageChildrenPage({super.key});

  @override
  State<ManageChildrenPage> createState() => _ManageChildrenPageState();
}

class _ManageChildrenPageState extends State<ManageChildrenPage> {
  late Future<List<MinorChildSummary>> _childrenFuture;
  bool _sendingRequest = false;
  String? _requestMessage;

  MinorAccountsRepository get _repository => GetIt.instance<MinorAccountsRepository>();

  @override
  void initState() {
    super.initState();
    _childrenFuture = _repository.getMyChildren();
  }

  Future<void> _refresh() async {
    setState(() {
      _childrenFuture = _repository.getMyChildren();
    });
    await _childrenFuture;
  }

  Future<void> _requestMinorSupport() async {
    if (_sendingRequest) return;
    setState(() {
      _sendingRequest = true;
      _requestMessage = null;
    });

    try {
      final result = await _repository.requestMinorSupport();
      if (!mounted) return;
      setState(() {
        _requestMessage = result.message.isNotEmpty ? result.message : 'Request email sent.';
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(_requestMessage!)),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Unable to send request: $e')),
      );
    } finally {
      if (mounted) {
        setState(() {
          _sendingRequest = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final backgroundColor = AppColors.getBackground(context);
    final cardColor = AppColors.getCardSurface(context);
    final textPrimary = AppColors.getTextPrimary(context);
    final textSecondary = AppColors.getTextSecondary(context);
    final accent = AppColors.getPrimary(context);

    return Scaffold(
      backgroundColor: backgroundColor,
      appBar: AppBar(
        title: const Text('Manage Children'),
        backgroundColor: backgroundColor,
        foregroundColor: textPrimary,
        elevation: 0,
      ),
      body: RefreshIndicator(
        onRefresh: _refresh,
        child: FutureBuilder<List<MinorChildSummary>>(
          future: _childrenFuture,
          builder: (context, snapshot) {
            final isLoading = snapshot.connectionState == ConnectionState.waiting;
            final children = snapshot.data ?? const <MinorChildSummary>[];

            return ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: cardColor,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: AppColors.getDivider(context).withValues(alpha: 0.6)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Children dashboard',
                        style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: textPrimary),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'View linked children here and request the support email if you need to add a minor account.',
                        style: TextStyle(fontSize: 14, color: textSecondary, height: 1.5),
                      ),
                      const SizedBox(height: 16),
                      SizedBox(
                        width: double.infinity,
                        child: ElevatedButton.icon(
                          onPressed: _sendingRequest ? null : _requestMinorSupport,
                          icon: _sendingRequest
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(strokeWidth: 2),
                                )
                              : const Icon(Icons.mail_outline_rounded),
                          label: const Text('Request minor support email'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: accent,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                if (_requestMessage != null) ...[
                  const SizedBox(height: 12),
                  Text(
                    _requestMessage!,
                    style: TextStyle(color: textSecondary),
                  ),
                ],
                const SizedBox(height: 18),
                Text(
                  'Linked children',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: textPrimary),
                ),
                const SizedBox(height: 12),
                if (isLoading)
                  const Center(child: Padding(
                    padding: EdgeInsets.all(24.0),
                    child: CircularProgressIndicator(),
                  ))
                else if (snapshot.hasError)
                  _emptyState(
                    context,
                    title: 'Unable to load children',
                    subtitle: snapshot.error.toString(),
                    icon: Icons.error_outline_rounded,
                  )
                else if (children.isEmpty)
                  _emptyState(
                    context,
                    title: 'No linked children yet',
                    subtitle: 'When a minor account is linked to this account, it will appear here.',
                    icon: Icons.family_restroom_outlined,
                  )
                else
                  ...children.map((child) => Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: _childCard(context, child),
                  )),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _childCard(BuildContext context, MinorChildSummary child) {
    final cardColor = AppColors.getCardSurface(context);
    final textPrimary = AppColors.getTextPrimary(context);
    final textSecondary = AppColors.getTextSecondary(context);
    final dividerColor = AppColors.getDivider(context).withValues(alpha: 0.55);

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: dividerColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                backgroundColor: dividerColor,
                child: Icon(Icons.person_outline_rounded, color: textSecondary),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      child.displayName,
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: textPrimary),
                    ),
                    const SizedBox(height: 2),
                    Text(child.email, style: TextStyle(fontSize: 13, color: textSecondary)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Divider(color: dividerColor, height: 1),
          const SizedBox(height: 12),
          Text('Relationship: ${child.relationshipLabel}', style: TextStyle(color: textPrimary)),
          const SizedBox(height: 4),
          Text('Level: ${child.level}', style: TextStyle(color: textSecondary)),
        ],
      ),
    );
  }

  Widget _emptyState(
    BuildContext context, {
    required String title,
    required String subtitle,
    required IconData icon,
  }) {
    final textPrimary = AppColors.getTextPrimary(context);
    final textSecondary = AppColors.getTextSecondary(context);
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppColors.getCardSurface(context),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.getDivider(context).withValues(alpha: 0.55)),
      ),
      child: Column(
        children: [
          Icon(icon, size: 36, color: textSecondary),
          const SizedBox(height: 12),
          Text(title, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: textPrimary)),
          const SizedBox(height: 6),
          Text(subtitle, textAlign: TextAlign.center, style: TextStyle(color: textSecondary, height: 1.4)),
        ],
      ),
    );
  }
}

