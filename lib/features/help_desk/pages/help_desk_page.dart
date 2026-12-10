import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../../core/constants/colors.dart';
import '../../../shared/widgets/contact_support_dialog.dart';
import '../repositories/help_desk_repository.dart';

const helpDeskMaxAttachments = 5;

typedef HelpDeskEmailSender = Future<void> Function(HelpDeskMessage message);
typedef HelpDeskImagePicker = Future<List<XFile>> Function();

typedef _Attachment = ({XFile file, int bytes});

/// Sends support requests through Veryfyd's configured backend email account.
class HelpDeskPage extends StatefulWidget {
  const HelpDeskPage({
    super.key,
    required this.userName,
    this.sendEmailOverride,
    this.pickImagesOverride,
  });

  /// Username without the leading @; empty when unknown.
  final String userName;
  final HelpDeskEmailSender? sendEmailOverride;
  final HelpDeskImagePicker? pickImagesOverride;

  @override
  State<HelpDeskPage> createState() => _HelpDeskPageState();
}

class _HelpDeskPageState extends State<HelpDeskPage> {
  static const _limitMessage = 'You can attach up to $helpDeskMaxAttachments images.';

  final _subjectController = TextEditingController();
  final _messageController = TextEditingController();
  final List<_Attachment> _attachments = [];
  bool _opening = false;
  bool _picking = false;

  @override
  void initState() {
    super.initState();
    _subjectController.addListener(_onTextChanged);
    _messageController.addListener(_onTextChanged);
  }

  @override
  void dispose() {
    _subjectController.dispose();
    _messageController.dispose();
    super.dispose();
  }

  void _onTextChanged() => setState(() {});

  bool get _canContinue =>
      !_opening &&
      _subjectController.text.trim().isNotEmpty &&
      _messageController.text.trim().isNotEmpty;

  void _showSnackBar(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  int _sizeOf(XFile file) {
    try {
      return File(file.path).lengthSync();
    } on FileSystemException {
      return 0;
    }
  }

  String _formatSize(int bytes) {
    const megabyte = 1024 * 1024;
    if (bytes < megabyte) return '${(bytes / 1024).ceil()} KB';
    return '${(bytes / megabyte).toStringAsFixed(1)} MB';
  }

  Future<void> _addAttachments() async {
    if (_picking || _opening) return;
    if (_attachments.length >= helpDeskMaxAttachments) {
      _showSnackBar(_limitMessage);
      return;
    }

    _picking = true;
    final List<XFile> picked;
    try {
      // The cap is applied below rather than with the picker's `limit`, which rejects a limit of 1.
      picked =
          await (widget.pickImagesOverride?.call() ??
              ImagePicker().pickMultiImage(imageQuality: 80, maxWidth: 1920));
    } catch (_) {
      if (mounted) _showSnackBar("Couldn't open your photos. Please try again.");
      return;
    } finally {
      _picking = false;
    }
    if (!mounted || picked.isEmpty) return;

    final freeSlots = helpDeskMaxAttachments - _attachments.length;
    setState(() {
      _attachments.addAll(picked.take(freeSlots).map((file) => (file: file, bytes: _sizeOf(file))));
    });
    if (picked.length > freeSlots) _showSnackBar(_limitMessage);
  }

  Future<String> _buildBody() async {
    final info = await PackageInfo.fromPlatform();
    final userName = widget.userName.trim();
    final footer = [
      if (userName.isNotEmpty) 'Veryfyd account: @$userName',
      'App ${info.version}',
      defaultTargetPlatform == TargetPlatform.iOS ? 'iOS' : 'Android',
    ].join(' · ');
    return '${_messageController.text.trim()}\n\n--\n$footer';
  }

  Future<void> _sendSupportMessage() async {
    if (!_canContinue || _picking) return;
    setState(() => _opening = true);
    try {
      final email = HelpDeskMessage(
        subject: _subjectController.text.trim(),
        body: await _buildBody(),
        attachmentPaths: _attachments.map((attachment) => attachment.file.path).toList(),
      );
      await (widget.sendEmailOverride?.call(email) ?? HelpDeskRepository().send(email));
      if (mounted) await _showEmailSentDialog();
    } on HelpDeskSendException catch (error) {
      if (mounted) await _showSendFailedDialog(error.message);
    } catch (_) {
      if (mounted) await _showSendFailedDialog("Couldn't send your email. Please try again.");
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  Future<void> _showEmailSentDialog() async {
    final backToFeeds = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder:
          (dialogContext) => PopScope(
            canPop: false,
            child: Dialog(
              backgroundColor: const Color(0xFF222222),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
                side: const BorderSide(color: Color(0xFF3A3A3A)),
              ),
              insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 72,
                      height: 72,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: const Color(0xFFF6D65C), width: 4),
                      ),
                      child: const Icon(Icons.check_rounded, color: Color(0xFFF6D65C), size: 40),
                    ),
                    const SizedBox(height: 16),
                    const Text(
                      'Email sent',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 24,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 10),
                    const Text(
                      'Your message and attachments have been sent to our support team.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Color(0xFFAAAAAA), fontSize: 16, height: 1.5),
                    ),
                    const SizedBox(height: 26),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFFF6D65C),
                          foregroundColor: const Color(0xFF222222),
                          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
                          shape: const StadiumBorder(),
                          textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                        ),
                        onPressed: () => Navigator.pop(dialogContext, true),
                        child: const Text('Back to Feeds'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
    );
    if (!mounted || backToFeeds != true) return;
    Navigator.of(context).pushNamedAndRemoveUntil('/home', (_) => false);
  }

  Future<void> _showSendFailedDialog(String message) {
    return showDialog<void>(
      context: context,
      builder:
          (dialogContext) => AlertDialog(
            backgroundColor: AppColors.getCardSurface(dialogContext),
            title: Text(
              "Couldn't send your email",
              style: TextStyle(color: AppColors.getTextPrimary(dialogContext)),
            ),
            content: Text(
              message,
              style: TextStyle(color: AppColors.getTextSecondary(dialogContext)),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Close')),
              FilledButton(
                onPressed: () async {
                  await Clipboard.setData(const ClipboardData(text: supportEmail));
                  if (!dialogContext.mounted || !mounted) return;
                  Navigator.pop(dialogContext);
                  _showSnackBar('Support email copied.');
                },
                child: const Text('Copy support email'),
              ),
            ],
          ),
    );
  }

  InputDecoration _fieldDecoration(BuildContext context) {
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: BorderSide(color: AppColors.getDivider(context)),
    );
    return InputDecoration(
      filled: true,
      fillColor: AppColors.getCardSurface(context),
      border: border,
      enabledBorder: border,
      focusedBorder: border.copyWith(borderSide: BorderSide(color: AppColors.getPrimary(context))),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
    );
  }

  Widget _sectionLabel(BuildContext context, String label) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        label,
        style: TextStyle(
          color: AppColors.getTextPrimary(context),
          fontSize: 15,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  Widget _toField(BuildContext context) {
    final secondary = AppColors.getTextSecondary(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: AppColors.getCardSurface(context),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.getDivider(context)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('To', style: TextStyle(color: secondary, fontSize: 13)),
                const SizedBox(height: 2),
                Text(
                  supportEmail,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: AppColors.getTextPrimary(context), fontSize: 16),
                ),
                const SizedBox(height: 2),
                Text('Support email is preset.', style: TextStyle(color: secondary, fontSize: 13)),
              ],
            ),
          ),
          Icon(Icons.lock, size: 20, color: secondary),
        ],
      ),
    );
  }

  Widget _attachmentRow(BuildContext context, _Attachment attachment) {
    final name = attachment.file.name;
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: Image.file(
              File(attachment.file.path),
              width: 56,
              height: 56,
              cacheWidth: 112,
              fit: BoxFit.cover,
              errorBuilder:
                  (_, _, _) => Container(
                    width: 56,
                    height: 56,
                    color: AppColors.getCardSurface(context),
                    child: Icon(Icons.image_outlined, color: AppColors.getTextHint(context)),
                  ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: AppColors.getTextPrimary(context),
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  _formatSize(attachment.bytes),
                  style: TextStyle(color: AppColors.getTextSecondary(context), fontSize: 13),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Remove $name',
            icon: Icon(Icons.close, color: AppColors.getTextPrimary(context)),
            onPressed: _opening ? null : () => setState(() => _attachments.remove(attachment)),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final textPrimary = AppColors.getTextPrimary(context);
    final textSecondary = AppColors.getTextSecondary(context);
    final primary = AppColors.getPrimary(context);
    final fieldStyle = TextStyle(color: textPrimary, fontSize: 16);

    return Scaffold(
      backgroundColor: AppColors.getBackground(context),
      appBar: AppBar(
        backgroundColor: AppColors.getBackground(context),
        foregroundColor: textPrimary,
        elevation: 0,
        title: const Text('Help Desk'),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Send a message to our support team.',
                style: TextStyle(color: textSecondary, fontSize: 15),
              ),
              const SizedBox(height: 16),
              _toField(context),
              const SizedBox(height: 20),
              _sectionLabel(context, 'Subject'),
              TextField(
                key: const Key('help-desk-subject'),
                controller: _subjectController,
                enabled: !_opening,
                maxLength: 200,
                textInputAction: TextInputAction.next,
                textCapitalization: TextCapitalization.sentences,
                style: fieldStyle,
                decoration: _fieldDecoration(context),
              ),
              const SizedBox(height: 20),
              _sectionLabel(context, 'Message'),
              TextField(
                key: const Key('help-desk-message'),
                controller: _messageController,
                enabled: !_opening,
                maxLength: 5000,
                minLines: 5,
                maxLines: 8,
                textCapitalization: TextCapitalization.sentences,
                style: fieldStyle,
                decoration: _fieldDecoration(context),
              ),
              const SizedBox(height: 20),
              _sectionLabel(context, 'Attachments'),
              Text(
                'Add photos or screenshots.',
                style: TextStyle(color: textSecondary, fontSize: 14),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: _opening ? null : _addAttachments,
                icon: const Icon(Icons.attach_file),
                label: const Text('Add attachment'),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(48),
                  foregroundColor: primary,
                  side: BorderSide(color: primary),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
              ),
              for (final attachment in _attachments) _attachmentRow(context, attachment),
              const SizedBox(height: 24),
              FilledButton.icon(
                key: const Key('help-desk-continue'),
                onPressed: _canContinue ? _sendSupportMessage : null,
                icon: const Icon(Icons.email),
                label: Text(_opening ? 'Sending...' : 'Send Email'),
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(52),
                  backgroundColor: primary,
                  foregroundColor: AppColors.getOnPrimary(context),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(26)),
                ),
              ),
              const SizedBox(height: 8),
              Center(
                child: Text(
                  'Send directly to our support team. Attachments: up to 5 MB total.',
                  style: TextStyle(color: textSecondary, fontSize: 13),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
