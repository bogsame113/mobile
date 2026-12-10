import 'package:veryfyd/core/constants/app_button_styles.dart';
import 'package:flutter/material.dart';
import '../../../core/constants/colors.dart';
import '../models/report_feedback_state.dart';
import '../repositories/report_feedback_repository.dart';

/// Lets the owner of a deleted post/comment send one-time feedback asking
/// why it was removed, and see the admin's reply once one comes in.
///
/// Reached by tapping a "Reported" notification — see
/// NotificationsPage._handleNotificationTap. Eligibility (still "Deleted",
/// owned by the caller, not yet submitted) is decided server-side by
/// ReportFeedbackRepository.getFeedbackState, not by the notification
/// itself, since the report's state may have changed since the
/// notification was sent (e.g. later restored).
class ReportFeedbackPage extends StatefulWidget {
  final String entityType; // 'post' or 'comment'
  final String entityId;

  const ReportFeedbackPage({
    super.key,
    required this.entityType,
    required this.entityId,
  });

  @override
  State<ReportFeedbackPage> createState() => _ReportFeedbackPageState();
}

class _ReportFeedbackPageState extends State<ReportFeedbackPage> {
  final ReportFeedbackRepository _repository = ReportFeedbackRepository();
  final TextEditingController _controller = TextEditingController();

  bool _loading = true;
  bool _submitting = false;
  String? _errorMessage;
  ReportFeedbackState _state = ReportFeedbackState.notEligible;

  @override
  void initState() {
    super.initState();
    _loadState();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _loadState() async {
    setState(() {
      _loading = true;
      _errorMessage = null;
    });
    final state = await _repository.getFeedbackState(
      entityType: widget.entityType,
      entityId: widget.entityId,
    );
    if (!mounted) return;
    setState(() {
      _state = state;
      _loading = false;
    });
  }

  Future<void> _submit() async {
    final message = _controller.text.trim();
    if (message.isEmpty || _submitting) return;

    setState(() {
      _submitting = true;
      _errorMessage = null;
    });

    try {
      final updated = await _repository.submitFeedback(
        entityType: widget.entityType,
        entityId: widget.entityId,
        message: message,
      );
      if (!mounted) return;
      setState(() {
        _state = updated;
        _submitting = false;
      });
    } on ReportFeedbackException catch (e) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _errorMessage = e.message;
      });
      // Backend rejects double-submits even if this client's view was
      // stale (e.g. submitted from another device) — refresh so the UI
      // reflects reality instead of staying stuck on an enabled form.
      await _loadState();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.getBackground(context),
      appBar: AppBar(title: const Text('Report Feedback')),
      body: SafeArea(
        child: _loading ? _buildLoading() : _buildContent(context),
      ),
    );
  }

  Widget _buildLoading() {
    return const Center(child: CircularProgressIndicator());
  }

  Widget _buildContent(BuildContext context) {
    if (!_state.eligible) {
      return _buildNotEligible(context);
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if ((_state.adminNote ?? '').trim().isNotEmpty) ...[
            Text(
              'Admin note',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: AppColors.getTextSecondary(context),
              ),
            ),
            const SizedBox(height: 6),
            _buildNoteBox(context, _state.adminNote!, Icons.info_outline),
            const SizedBox(height: 20),
          ],
          Text(
            'Your feedback',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: AppColors.getTextSecondary(context),
            ),
          ),
          const SizedBox(height: 6),
          _buildFeedbackInput(context),
          if (_errorMessage != null) ...[
            const SizedBox(height: 8),
            Text(
              _errorMessage!,
              style: const TextStyle(color: Colors.redAccent, fontSize: 12.5),
            ),
          ],
          if (_state.hasAdminReply) ...[
            const SizedBox(height: 20),
            Text(
              'Admin reply',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: AppColors.getTextSecondary(context),
              ),
            ),
            const SizedBox(height: 6),
            _buildNoteBox(
              context,
              _state.adminReply!,
              Icons.reply_rounded,
              accent: true,
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildNotEligible(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.check_circle_outline,
              size: 40,
              color: AppColors.getTextSecondary(context),
            ),
            const SizedBox(height: 12),
            Text(
              'No feedback needed here right now.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 14,
                color: AppColors.getTextSecondary(context),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildNoteBox(
    BuildContext context,
    String text,
    IconData icon, {
    bool accent = false,
  }) {
    final color = accent ? Colors.redAccent : AppColors.getTextSecondary(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: accent
            ? Colors.redAccent.withValues(alpha: 0.08)
            : AppColors.getCardSurface(context),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: accent ? Colors.redAccent.withValues(alpha: 0.3) : AppColors.getDivider(context),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: TextStyle(fontSize: 13.5, color: AppColors.getTextPrimary(context)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFeedbackInput(BuildContext context) {
    final submitted = _state.hasSubmittedFeedback;

    if (submitted) {
      return _buildNoteBox(
        context,
        _state.userFeedback!,
        Icons.check_circle_outline,
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: _controller,
          enabled: !_submitting,
          maxLines: 5,
          maxLength: 2000,
          decoration: InputDecoration(
            hintText: 'Ask the admin why this was removed…',
            filled: true,
            fillColor: AppColors.getCardSurface(context),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide(color: AppColors.getDivider(context)),
            ),
          ),
        ),
        const SizedBox(height: 12),
        ElevatedButton(
          onPressed: _submitting ? null : _submit,
          child:
              _submitting
                  ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: AppButtonStyles.disabledForeground,
                    ),
                  )
                  : const Text('Send'),
        ),
      ],
    );
  }
}
