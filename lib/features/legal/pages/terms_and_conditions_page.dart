import 'package:veryfyd/core/constants/app_button_styles.dart';
import 'package:flutter/material.dart';

import '../../../core/constants/colors.dart';

class TermsAndConditionsPage extends StatefulWidget {
  const TermsAndConditionsPage({super.key, this.onAgree});

  final VoidCallback? onAgree;

  @override
  State<TermsAndConditionsPage> createState() => _TermsAndConditionsPageState();
}

class _TermsAndConditionsPageState extends State<TermsAndConditionsPage> {
  final ScrollController _scrollController = ScrollController();
  bool _hasScrolledToBottom = false;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_updateAgreeAvailability);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _updateAgreeAvailability();
    });
  }

  @override
  void dispose() {
    _scrollController
      ..removeListener(_updateAgreeAvailability)
      ..dispose();
    super.dispose();
  }

  void _updateAgreeAvailability() {
    if (!_scrollController.hasClients) return;
    final position = _scrollController.position;
    final hasReachedBottom =
        position.maxScrollExtent <= 0 || position.extentAfter <= 8;
    if (hasReachedBottom == _hasScrolledToBottom) return;
    setState(() => _hasScrolledToBottom = hasReachedBottom);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.getBackground(context),
      appBar: AppBar(
        backgroundColor: AppColors.getBackground(context),
        foregroundColor: AppColors.getTextPrimary(context),
        title: Text(
          'Terms and Conditions',
          style: TextStyle(color: AppColors.getTextPrimary(context)),
        ),
        leading: IconButton(
          icon: const Icon(Icons.close),
          onPressed: () => Navigator.of(context).pop(),
        ),
      ),
      body: Column(
        children: [
          Expanded(
            child: SingleChildScrollView(
              controller: _scrollController,
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Veryfyd Terms and Conditions',
                    style: TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.bold,
                      color: AppColors.getTextPrimary(context),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'These terms describe the rules for using Veryfyd and keeping the platform safe, lawful, and respectful.',
                    style: TextStyle(
                      fontSize: 16,
                      height: 1.5,
                      color: AppColors.getTextSecondary(context),
                    ),
                  ),
                  const SizedBox(height: 16),
                  const _LegalSection(
                    title: 'Verified Community',
                    body:
                        'Veryfyd is a private, secure social media platform exclusively for verified Filipino users. No person may create an account or use the platform without passing strict identity verification protocols designed to ensure authenticity and prevent abuse.',
                  ),
                  const _LegalSection(
                    title: 'Lawful Conduct',
                    body:
                        'In compliance with the Revised Penal Code of the Philippines, Veryfyd strictly prohibits all forms of online fraud, scamming, libel, and defamation, which are punishable offenses under Philippine law.',
                  ),
                  const _LegalSection(
                    title: 'Child Safety and CSAE Policy',
                    body:
                        'Veryfyd is firmly committed to protecting children and preventing exploitation. Veryfyd enforces a zero-tolerance policy against any content involving child abuse, exploitation, or nudity, in line with Republic Act No. 7610, the Special Protection of Children Against Abuse, Exploitation and Discrimination Act, and Republic Act No. 11930, the Anti-Online Sexual Abuse or Exploitation of Children and Anti-Child Sexual Abuse or Exploitation Materials Act.',
                  ),
                  const _LegalSection(
                    title: 'Data Privacy',
                    body:
                        'User data privacy is protected in full compliance with Republic Act No. 10173, or the Data Privacy Act of 2012, ensuring that all personal information is processed lawfully, fairly, and securely.',
                  ),
                  const _LegalSection(
                    title: 'Enforcement',
                    body:
                        'Veryfyd is not, and will never be, a safe haven for law violators or wrongdoers. Any user found violating applicable laws, platform policies, or engaging in harmful conduct will be subject to account termination, reporting to authorities, and legal action if warranted.',
                  ),
                  const _LegalSection(
                    title: 'Platform Purpose',
                    body:
                        'This platform exists to preserve a truthful, respectful, and lawful digital environment for Filipinos, aligned with the Constitution, applicable statutes, and all relevant regulations.',
                  ),
                  const _LegalNotice(
                    text:
                        'By using Veryfyd, you agree to comply with all applicable Philippine laws and platform policies.',
                  ),
                ],
              ),
            ),
          ),
          if (widget.onAgree != null)
            SafeArea(
              top: false,
              child: _AgreeFooter(
                onAgree: widget.onAgree,
                enabled: _hasScrolledToBottom,
              ),
            ),
        ],
      ),
    );
  }
}

class _LegalSection extends StatelessWidget {
  const _LegalSection({required this.title, required this.body});

  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.getCardSurface(context),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.getDivider(context)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.bold,
              color: AppColors.getTextPrimary(context),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            body,
            style: TextStyle(
              fontSize: 16,
              height: 1.6,
              color: AppColors.getTextPrimary(context),
            ),
          ),
        ],
      ),
    );
  }
}

class _LegalNotice extends StatelessWidget {
  const _LegalNotice({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.getPrimary(context).withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: AppColors.getPrimary(context).withValues(alpha: 0.3),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            Icons.warning_rounded,
            color: AppColors.getPrimary(context),
            size: 20,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 16,
                height: 1.5,
                color: AppColors.getTextPrimary(context),
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _AgreeFooter extends StatelessWidget {
  const _AgreeFooter({required this.onAgree, required this.enabled});

  final VoidCallback? onAgree;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.getSurface(context),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.08),
            blurRadius: 8,
            offset: const Offset(0, -2),
          ),
        ],
      ),
      child: SizedBox(
        width: double.infinity,
        child: ElevatedButton(
          onPressed:
              enabled
                  ? () {
                    onAgree?.call();
                    Navigator.of(context).pop();
                  }
                  : null,
          style: AppButtonStyles.primary(context).merge(
            ElevatedButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 16),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
          ),
          child: const Text(
            'Agree',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
          ),
        ),
      ),
    );
  }
}
