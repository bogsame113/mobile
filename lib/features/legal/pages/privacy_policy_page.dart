import 'package:veryfyd/core/constants/app_button_styles.dart';
import 'package:flutter/material.dart';
import '../../../core/constants/colors.dart';

class PrivacyPolicyPage extends StatefulWidget {
  final VoidCallback? onAgree;

  const PrivacyPolicyPage({super.key, this.onAgree});

  @override
  State<PrivacyPolicyPage> createState() => _PrivacyPolicyPageState();
}

class _PrivacyPolicyPageState extends State<PrivacyPolicyPage> {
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
          'Privacy Policy',
          style: TextStyle(color: AppColors.getTextPrimary(context)),
        ),
        leading: IconButton(
          icon: const Icon(Icons.close),
          onPressed: () => Navigator.of(context).pop(),
        ),
      ),
      body: Column(
        children: [
          // Privacy Policy Content
          Expanded(
            child: SingleChildScrollView(
              controller: _scrollController,
              padding: const EdgeInsets.all(16.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Data Privacy Policy',
                    style: TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.bold,
                      color: AppColors.getTextPrimary(context),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(16.0),
                    decoration: BoxDecoration(
                      color: AppColors.getCardSurface(context),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: AppColors.getDivider(context)),
                    ),
                    child: Text(
                      'The Republic Act 10173 or the Data Protection Act of 2012 (DPA for brevity) sets out principles that must be followed when processing personal information of any kind. In compliance with the requirements of the DPA, all trustees, officers, members and staffs of God\'s People\'s Initiative (GPI for brevity) are required to give their express consent on the use and retention of their personal and sensitive personal information. Please be guided accordingly by the following provisions:\n\n'
                      '(1) Authorization to access, use, and retain personal and sensitive personal information. This is to authorize GPI, its trustees, officers, administrators, and such other responsible employees, to use, access, share and retain my personal information and sensitive personal information, for any legal purpose as may be allowed by law such as but not limited to the exercise of the people thru Republic Act 6735 or the Initiative and Referendum Act or by judicial process.\n\n'
                      '(2) Lastly, undertaking to maintain confidentiality of sensitive or proprietary information of GPDSI/ Clients and Employees\' personal and sensitive personal information. I hereby undertake under pain of administrative sanctions and pertinent penalties under the Data Privacy Act of 2012, or under any such existing and applicable laws, to maintain the confidentiality of sensitive and proprietary information about the GPI\'s organizations and partners, as well as, all personal information or sensitive personal information, of every data subject that may come into my possession or knowledge. I hereby undertake never to reveal, divulge, or share any such information to any entity or person, except for purposes mandated by law, or upon a valid order of a judicial or quasi-judicial body or officer, and in such other cases where the consent of the data subjects was obtained.',
                      style: TextStyle(
                        fontSize: 16,
                        height: 1.6,
                        color: AppColors.getTextPrimary(context),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'By agreeing to this Privacy Policy, you consent to the collection, use, and processing of your personal information in accordance with the Data Privacy Act of 2012.',
                    style: TextStyle(
                      fontSize: 16,
                      height: 1.5,
                      fontStyle: FontStyle.italic,
                      color: AppColors.getTextSecondary(context),
                    ),
                  ),
                ],
              ),
            ),
          ),

          // Agree Button
          if (widget.onAgree != null)
            SafeArea(
              top: false,
              child: Container(
                padding: const EdgeInsets.all(16.0),
                decoration: BoxDecoration(
                  color: AppColors.getCardSurface(context),
                  boxShadow: [
                    BoxShadow(
                      color: AppColors.getTextPrimary(
                        context,
                      ).withValues(alpha: 0.12),
                      spreadRadius: 1,
                      blurRadius: 3,
                      offset: const Offset(0, -1),
                    ),
                  ],
                ),
                child: SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed:
                        _hasScrolledToBottom
                            ? () {
                              widget.onAgree?.call();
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
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
