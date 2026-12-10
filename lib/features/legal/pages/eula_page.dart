import 'package:veryfyd/core/constants/app_button_styles.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/constants/colors.dart';

typedef EulaUrlLauncher = Future<bool> Function(Uri uri);

class EulaPage extends StatefulWidget {
  const EulaPage({
    super.key,
    this.onAgree,
    this.onDecline,
    this.launchUrlOverride,
  });

  final VoidCallback? onAgree;
  final VoidCallback? onDecline;
  final EulaUrlLauncher? launchUrlOverride;

  @override
  State<EulaPage> createState() => _EulaPageState();
}

class _EulaPageState extends State<EulaPage> {
  final ScrollController _scrollController = ScrollController();
  bool _hasScrolledToBottom = false;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_updateAgreeAvailability);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _updateAgreeAvailability();
      }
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
    if (!_scrollController.hasClients) {
      return;
    }

    final position = _scrollController.position;
    final hasReachedBottom =
        position.maxScrollExtent <= 0 || position.extentAfter <= 8;
    if (hasReachedBottom == _hasScrolledToBottom) {
      return;
    }

    setState(() {
      _hasScrolledToBottom = hasReachedBottom;
    });
  }

  Future<void> _launchContact(Uri uri) async {
    var launched = false;
    try {
      launched =
          await widget.launchUrlOverride?.call(uri) ??
          await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      // Some platforms throw instead of returning false when no matching app exists.
    }

    if (!mounted || launched) {
      return;
    }

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          uri.scheme == 'mailto'
              ? 'No email app is available.'
              : 'No phone app is available.',
        ),
      ),
    );
  }

  void _decline() {
    Navigator.of(context).pop();
    widget.onDecline?.call();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: widget.onDecline == null,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) _decline();
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('End User License Agreement'),
          leading: IconButton(
            icon: const Icon(Icons.close),
            onPressed:
                widget.onDecline == null
                    ? () => Navigator.of(context).pop()
                    : _decline,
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
                      'Veryfyd End User License Agreement',
                      style: TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.bold,
                        color: AppColors.getTextPrimary(context),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Version 2  •  Effective Date: October 5, 2026',
                      style: TextStyle(
                        fontSize: 16,
                        height: 1.5,
                        color: AppColors.getTextSecondary(context),
                      ),
                    ),
                    const SizedBox(height: 16),
                    const _LegalSection(
                      body:
                          'This End User License Agreement ("Agreement") is a legal agreement between you ("User," "you," or "your") and Veryfyd Platform Inc. ("Veryfyd," "we," "us," or "our") governing your download, installation, access, and use of the Veryfyd mobile application and related services, including Veryfyd Social and VChat (collectively, the "App").\n\nBy selecting the agreement checkbox and creating an account, by tapping Agree on this Agreement at sign-in, or by accessing or using the App, you agree to this Agreement. If you do not agree, do not use the App.',
                    ),
                    const _LegalSection(
                      title: '1. About Veryfyd',
                      body:
                          'Veryfyd is a social platform on which verified users create profiles, connect with other users, publish posts containing text, images and video, choose who can see each post, comment on and react to posts and comments, join and take part in communities, search for people, hashtags and mentions, save posts, receive notifications of activity, review audience metrics for their own content, invite other people to the platform, manage linked minor accounts, chat through VChat, and report and block other users.\n\nVeryfyd operates a five-level verification system. Access to certain features increases as a user completes stronger identity verification. The safety controls described in Section 12 are available at every level and are never withheld.',
                    ),
                    const _LegalSection(
                      title:
                          '2. Zero Tolerance for Objectionable Content and Abusive Users',
                      body:
                          'Zero tolerance\n\nVeryfyd has zero tolerance for objectionable content and for abusive users.\n\nYou agree not to post objectionable content and not to behave abusively toward any other user. Content that violates this Agreement is removed, and the accounts responsible are suspended or terminated.\n\nVeryfyd reviews every report it receives and acts on reports of objectionable content within twenty-four (24) hours of receiving the report, by removing the content, ejecting the user who provided it, or both.\n\nEvery Veryfyd user, at every user level, can report content and block another user. These controls are not gated behind verification, invitation, connection, or any other condition.\n\nObjectionable content includes, without limitation, content that is unlawful; that harasses, threatens, bullies, intimidates or defames another person; that promotes hatred or violence against a person or group; that is obscene or pornographic; that is sexually exploitative; that depicts, promotes, solicits or sexualizes a child; that promotes self-harm; that is fraudulent, deceptive, or intended to scam another user; or that infringes the rights of another person.',
                    ),
                    const _LegalSection(
                      title: '3. License to Use the App',
                      body:
                          'Subject to this Agreement, Veryfyd grants you a limited, personal, revocable, non-exclusive, non-transferable license to install and use the App on devices you own or control, solely for lawful personal use and in accordance with this Agreement, our Privacy Policy, our community rules, and applicable app store terms.\n\nYou may not sell, rent, lease, sublicense, distribute, copy, modify, reverse engineer, decompile, disassemble, or attempt to derive the source code of the App, except where such a restriction is prohibited by applicable law.',
                    ),
                    const _LegalSection(
                      title: '4. Eligibility and Account Responsibility',
                      body:
                          'You must be at least thirteen (13) years old to hold a Veryfyd account, or older where the law of your country sets a higher minimum age for the use of an online service or for consent to the processing of personal data. You must provide accurate registration and profile information, including your real name and your correct date of birth, and you must keep your account credentials secure. You are responsible for all activity under your account.\n\nRegistration requires a working email address, verified by a six-digit one-time passcode. Veryfyd may require further account-review steps, identity verification, or age-related checks before granting access to particular features, in accordance with Section 7.',
                    ),
                    const _LegalSection(
                      title: '5. Minors and Guardian Controls',
                      body:
                          'Veryfyd provides Manage Children, through which a parent or legal guardian may review linked minor accounts and request support for adding or managing a minor account. A guardian who links a minor account accepts this Agreement on that minor’s behalf and is responsible for that minor’s use of the App. Veryfyd may restrict features, content visibility, discoverability, messaging, and connection capability for a linked minor account, and may apply additional safety controls without notice.\n\nIf you believe an account belongs to a person below the minimum age, or that any content sexualizes or endangers a child, report it immediately using the in-app reporting controls. Veryfyd removes such content, terminates the accounts responsible, preserves records, and reports the matter to the appropriate authorities as required by law.',
                    ),
                    const _LegalSection(
                      title: '6. User Content',
                      body:
                          'You retain ownership of the content you create or upload, including posts, comments, profile information, images, video, reactions and community activity ("User Content").\n\nBy submitting User Content, you grant Veryfyd a worldwide, non-exclusive, royalty-free license to host, store, display, reproduce, process, transmit, moderate and distribute your User Content as needed to operate, secure, improve and provide the App.\n\nYou are responsible for your User Content and must hold all rights necessary to submit it. When you publish a post you select its audience — Public, Connections Only, or Only Me. These settings control ordinary user visibility. They do not limit Veryfyd’s authorized moderation, support, backup, security or legal-access processes, and they are not a representation that content is encrypted.',
                    ),
                    const _LegalSection(
                      title: '7. User Levels and Identity Verification',
                      body:
                          'Veryfyd operates five user levels: Level 1 Standard, Level 2 Validated, Level 3 Trusted, Level 4 Fully Veryfyd, and Level 5 Veryfyd Enterprise. Progressing to a higher level requires submitting stronger identity evidence, which may include a photograph, a recorded video, government-issued identification, a passport, a birth certificate, biometric data such as a fingerprint, in-person attendance at a Veryfyd office, and, for Level 5, business registration documents.\n\nVerification is voluntary\n\nYou are not required to verify your identity. You may remain at your current level and continue to use the features available at that level. Choosing not to submit identity evidence limits feature access; it does not limit the safety controls in Section 12, which are available at every level.\n\nSensitive personal information\n\nGovernment-issued identification numbers, passports, birth certificates and biometric data are sensitive personal information under the Data Privacy Act of 2012 (Republic Act No. 10173). Veryfyd collects and processes this information only with your separate, informed and documented consent, only for the purposes of identity verification, fraud prevention, platform safety and compliance with law, and only for as long as those purposes or the law require. Retention periods, security measures and disposal procedures are set out in the Privacy Policy.\n\nWithdrawing consent\n\nYou may withdraw consent to the processing of identity evidence and request its deletion, subject to the retention that Veryfyd is required or permitted by law to apply for security, fraud prevention, dispute resolution, legal compliance or safety enforcement. Withdrawing consent may reduce your user level and the features available to you.\n\nChanges to your level\n\nVeryfyd may assign, increase, reduce, suspend or revoke a user level where identity evidence is incomplete, expired, inconsistent, falsified or withdrawn; where the account violates this Agreement; or where required by law. Veryfyd will notify you through the App or by email when your level is reduced or revoked, and you may request a review of that decision by contacting Veryfyd through Help and Support. Reduction of a user level may reduce your connection capacity, invitation allowance and access to features.',
                    ),
                    const _LegalSection(
                      title: '8. What Verification Does and Does Not Mean',
                      body:
                          'No warranty of trustworthiness\n\nA Veryfyd user level reflects only the identity evidence a user has submitted and that Veryfyd has been able to check at the time of the check. It is not a rating of a person’s character, honesty, intentions, safety, competence, financial standing or fitness to be met, dealt with or relied upon.\n\nLevel titles such as "Trusted", "Fully Veryfyd" and "Veryfyd Enterprise" describe a verification stage only. Veryfyd does not endorse, recommend or vouch for any user, and gives no warranty as to anything a user says, posts, offers or promises.\n\nYou remain solely responsible for your own decisions about whom you connect with, communicate with, meet in person, or rely on, whatever level that person holds.\n\nVeryfyd verifies documents. It does not, and cannot, verify a person’s future conduct. Treat a user level as one signal among many and exercise the same caution you would exercise anywhere else.',
                    ),
                    const _LegalSection(
                      title: '9. Invitations and Vouching',
                      body:
                          'Users at Level 2 and above receive an invitation allowance and may invite other people to join Veryfyd by sharing an invitation code or QR image. A user who issues an invitation acts as a verificatory (a "Veryfyd Vouch") for the person they intended to invite.\n\n• An invitation may be passed on by its recipient. For this reason, the inviting user may review the invite list and decline a registration attempt made with their invitation where the registrant is not the person they intended to invite.\n\n• An invitation is not a guarantee by the inviting user of the invited person’s identity, conduct or intentions, and does not make the inviting user liable for the invited person’s conduct on the platform.\n\n• Using invitations to onboard fake, duplicate, automated, resold or abusive accounts is a violation of this Agreement.\n\n• Veryfyd may reduce, suspend or withdraw an invitation allowance at any time, including where invitations are being misused or where the invited accounts generate reports.',
                    ),
                    const _LegalSection(
                      title: '10. Prohibited Conduct',
                      body:
                          'You may not use the App to:\n\n• Violate any applicable law or regulation.\n\n• Impersonate another person or misrepresent your identity, age, or affiliation.\n\n• Harass, threaten, bully, abuse, exploit, stalk, defame, scam or harm others.\n\n• Upload illegal, hateful, violent, sexually exploitative, obscene, fraudulent or abusive content.\n\n• Create, upload, share, request or promote child sexual abuse material, child exploitation, grooming, or sexualized content involving minors.\n\n• Submit falsified, altered or stolen identity documents, or identity documents belonging to another person.\n\n• Infringe intellectual property, privacy, publicity or other rights.\n\n• Interfere with the App’s security, integrity, availability, verification or moderation systems.\n\n• Scrape, automate, spam, reverse engineer or otherwise misuse the App.\n\n• Circumvent verification, age, safety, reporting, blocking, community, invitation or account restrictions, including by creating a new account after a block, suspension or termination.\n\nVeryfyd may remove content, limit features, reduce or revoke a user level, suspend accounts, terminate accounts, preserve records, and report activity to the authorities where appropriate or legally required.',
                    ),
                    const _LegalSection(
                      title: '11. Communities',
                      body:
                          'Veryfyd allows users to browse, join, create and take part in communities. Community access may be public, private, invite-only, or subject to approval. Community creators, administrators and moderators may have tools to review posts, approve join requests, invite members, remove members and manage community content. Community participation must comply with this Agreement and any applicable community rules. Community moderation supplements, and does not replace, Veryfyd’s own moderation and the safety controls in Section 12.',
                    ),
                    const _LegalSection(
                      title:
                          '12. Safety Tools: Reporting, Blocking and Moderation',
                      body:
                          'Veryfyd provides the following controls to every user, at every user level:\n\n(a) Reporting\n\nAny post or comment can be reported from its menu. A reason is required: Spam, Harassment, Hate Speech, Scam, Nudity, or Other. Reports are confidential. The identity of the reporting user is not disclosed to the reported account, except where an approved legal or policy process requires it.\n\n(b) Blocking\n\nAny user can be blocked, whether or not that user is one of your connections. Blocking takes effect immediately: the blocked account’s posts, comments and profile are removed from your feed and views without delay, any connection between the accounts is removed, and the blocked account is placed in your Blocked list, where you can review it and, if you choose, unblock it.\n\n(c) Notification to Veryfyd\n\nEvery report, and every block, generates a notification to Veryfyd’s moderation team together with the content concerned, so that the content and the account can be reviewed independently of the action taken by the individual user.\n\n(d) Response\n\nVeryfyd reviews reported content and acts within twenty-four (24) hours of receiving the report. Action may include removing the content, warning the account, reducing or revoking the account’s user level, suspending the account, or terminating it.\n\nVeryfyd does not guarantee that every harmful, inaccurate, unlawful or objectionable item will be detected before it is reported. Reporting and blocking are not a substitute for contacting law enforcement where there is an immediate risk of harm to any person.',
                    ),
                    _PrivacyPolicySection(
                      onPrivacyPolicyTap:
                          () => Navigator.of(
                            context,
                          ).pushNamed('/privacy-policy'),
                    ),
                    const _LegalSection(
                      title:
                          '14. Account Deactivation, Suspension, Termination and Deletion',
                      body:
                          'You may deactivate your account temporarily, or delete it permanently, from Account Settings. Deletion is permanent. Some information may be retained where required or permitted by law, or for security, fraud prevention, dispute resolution, legal compliance or safety enforcement.\n\nVeryfyd may suspend or terminate your access, and may reduce or revoke your user level, if you violate this Agreement, create risk for other users, misuse the App, submit false identity evidence, or where required by law. Where an account is terminated for a violation, Veryfyd may refuse to allow a new account to be created by the same person.',
                    ),
                    const _LegalSection(
                      title: '15. Third-Party Services and App Stores',
                      body:
                          'The App may rely on third-party services, app stores, operating systems, hosting providers, analytics, media processing, notification services, or external links. Your use of third-party services may be subject to their own terms.\n\nIf you downloaded the App from Apple’s App Store, you acknowledge that this Agreement is between you and Veryfyd, not Apple. Apple is not responsible for the App or its content. Apple and its subsidiaries are third-party beneficiaries of this Agreement and may enforce it against you as permitted by Apple’s terms.\n\nIf you downloaded the App from Google Play, your use is also subject to applicable Google Play terms and policies.',
                    ),
                    const _LegalSection(
                      title: '16. Updates and Availability',
                      body:
                          'Veryfyd may update, modify, suspend or discontinue the App or any feature at any time. Updates may be required for continued use. We do not guarantee uninterrupted, secure or error-free availability.',
                    ),
                    const _LegalSection(
                      title: '17. Intellectual Property',
                      body:
                          'The App, its software, design, branding, trademarks, logos, features and related materials are owned by Veryfyd or its licensors. Except for the limited license granted in Section 3, no rights are transferred to you.',
                    ),
                    const _LegalSection(
                      title: '18. Disclaimer of Warranties',
                      body:
                          'The App is provided "as is" and "as available" to the maximum extent permitted by law. Veryfyd disclaims all warranties, express or implied, including warranties of merchantability, fitness for a particular purpose, non-infringement, availability, accuracy or security. Without limiting the foregoing, Veryfyd gives no warranty as to the identity, conduct, trustworthiness or intentions of any user, whatever that user’s verification level.',
                    ),
                    const _LegalSection(
                      title: '19. Limitation of Liability',
                      body:
                          'To the maximum extent permitted by law, Veryfyd will not be liable for indirect, incidental, special, consequential, exemplary or punitive damages, or for loss of data, profits, goodwill or access, arising from your use of or inability to use the App, or from your dealings with any other user.',
                    ),
                    const _LegalSection(
                      title: '20. Indemnity',
                      body:
                          'You agree to defend, indemnify and hold harmless Veryfyd, its officers, employees, contractors, affiliates and service providers from claims, damages, liabilities, losses and expenses arising from your User Content, your misuse of the App, your violation of this Agreement, or your violation of any law or third-party right.',
                    ),
                    const _LegalSection(
                      title: '21. Governing Law and Changes to this Agreement',
                      body:
                          'This Agreement is governed by the laws of the Republic of the Philippines, without regard to conflict-of-law principles. Venue and dispute resolution will be handled in the courts or forum specified by Veryfyd unless applicable law requires otherwise.\n\nWe may update this Agreement from time to time. If changes are material, we will notify you through the App or by other reasonable means, and you will be asked to accept the updated Agreement before continuing to use the App. Continued use after changes become effective means you accept the updated Agreement.',
                    ),
                    _ContactSection(
                      onEmailTap:
                          () => _launchContact(
                            Uri(
                              scheme: 'mailto',
                              path: 'support@veryfyd.com',
                            ),
                          ),
                      onPhoneTap:
                          () => _launchContact(
                            Uri(scheme: 'tel', path: '+639202260721'),
                          ),
                    ),
                  ],
                ),
              ),
            ),
            if (widget.onAgree != null)
              _AgreeFooter(
                onAgree: widget.onAgree,
                onDecline: widget.onDecline,
                enabled: _hasScrolledToBottom,
              ),
          ],
        ),
      ),
    );
  }
}

class _PrivacyPolicySection extends StatelessWidget {
  const _PrivacyPolicySection({required this.onPrivacyPolicyTap});

  final VoidCallback onPrivacyPolicyTap;

  @override
  Widget build(BuildContext context) {
    final textStyle = TextStyle(
      fontSize: 16,
      height: 1.6,
      color: AppColors.getTextPrimary(context),
    );
    final linkStyle = textStyle.copyWith(
      color: AppColors.getPrimary(context),
      decoration: TextDecoration.underline,
      decorationColor: AppColors.getPrimary(context),
    );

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
            '13. Privacy and Data Protection',
            style: textStyle.copyWith(fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          Text.rich(
            TextSpan(
              style: textStyle,
              children: [
                const TextSpan(
                  text: 'Your use of the App is also governed by our ',
                ),
                WidgetSpan(
                  alignment: PlaceholderAlignment.baseline,
                  baseline: TextBaseline.alphabetic,
                  child: Semantics(
                    link: true,
                    child: InkWell(
                      key: const Key('eulaPrivacyPolicyLink'),
                      onTap: onPrivacyPolicyTap,
                      child: Text('Privacy Policy', style: linkStyle),
                    ),
                  ),
                ),
                const TextSpan(text: '.'),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Text(
            'Veryfyd collects and processes information including account details, verification and identity information, profile data, User Content, device and app data, usage activity, safety reports, and technical logs, as described in the Privacy Policy. Veryfyd processes personal data in accordance with the Data Privacy Act of 2012 (Republic Act No. 10173), its Implementing Rules and Regulations, and the issuances of the National Privacy Commission.\n\nYou may exercise your rights as a data subject, including the rights to be informed, to access, to correct, to object, to erasure or blocking, to damages, and to data portability, by contacting our Data Protection Officer using the details in Section 22.',
            style: textStyle,
          ),
        ],
      ),
    );
  }
}

class _ContactSection extends StatelessWidget {
  const _ContactSection({required this.onEmailTap, required this.onPhoneTap});

  final VoidCallback onEmailTap;
  final VoidCallback onPhoneTap;

  @override
  Widget build(BuildContext context) {
    final textStyle = TextStyle(
      fontSize: 16,
      height: 1.6,
      color: AppColors.getTextPrimary(context),
    );
    final linkStyle = textStyle.copyWith(
      color: AppColors.getPrimary(context),
      decoration: TextDecoration.underline,
      decorationColor: AppColors.getPrimary(context),
    );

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
            '22. Contact',
            style: textStyle.copyWith(fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          Text(
            'For questions about this Agreement, or to exercise your rights as a data subject, contact:\n',
            style: textStyle,
          ),
          const SizedBox(height: 4),
          TextButton(
            onPressed: onEmailTap,
            style: TextButton.styleFrom(
              padding: EdgeInsets.zero,
              minimumSize: const Size(48, 48),
              alignment: Alignment.centerLeft,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: Text('Email: support@veryfyd.com', style: linkStyle),
          ),
        ],
      ),
    );
  }
}

class _LegalSection extends StatelessWidget {
  const _LegalSection({this.title, required this.body});

  final String? title;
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
          if (title != null) ...[
            Text(
              title!,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: AppColors.getTextPrimary(context),
              ),
            ),
            const SizedBox(height: 8),
          ],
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

class _AgreeFooter extends StatelessWidget {
  const _AgreeFooter({
    required this.onAgree,
    required this.onDecline,
    required this.enabled,
  });

  final VoidCallback? onAgree;
  final VoidCallback? onDecline;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return Container(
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
      child: SafeArea(
        top: false,
        minimum: const EdgeInsets.all(16),
        child: Row(
          children: [
            if (onDecline != null) ...[
              Expanded(
                child: OutlinedButton(
                  onPressed: () {
                    Navigator.of(context).pop();
                    onDecline?.call();
                  },
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                  ),
                  child: const Text("Don't Agree"),
                ),
              ),
              const SizedBox(width: 12),
            ],
            Expanded(
              child: ElevatedButton(
                onPressed:
                    enabled
                        ? () {
                          Navigator.of(context).pop();
                          onAgree?.call();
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
          ],
        ),
      ),
    );
  }
}
