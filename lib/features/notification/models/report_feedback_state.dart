/// State of a content-owner's one-time feedback thread on a report that got
/// their post/comment deleted, plus the admin's reply if one was sent.
///
/// Backed by admin-service's `GET/POST /reports/{posts|comments}/{id}/my-feedback`.
class ReportFeedbackState {
  final bool eligible;
  final String? reportId;
  final String? actionTaken;
  final String? adminNote;
  final String? userFeedback;
  final DateTime? userFeedbackSubmittedAt;
  final String? adminReply;
  final DateTime? adminReplySentAt;

  const ReportFeedbackState({
    required this.eligible,
    this.reportId,
    this.actionTaken,
    this.adminNote,
    this.userFeedback,
    this.userFeedbackSubmittedAt,
    this.adminReply,
    this.adminReplySentAt,
  });

  factory ReportFeedbackState.fromJson(Map<String, dynamic> json) {
    DateTime? parseDate(dynamic value) {
      if (value is String && value.isNotEmpty) {
        return DateTime.tryParse(value);
      }
      return null;
    }

    return ReportFeedbackState(
      eligible: json['eligible'] as bool? ?? false,
      reportId: json['reportId'] as String?,
      actionTaken: json['actionTaken'] as String?,
      adminNote: json['adminNote'] as String?,
      userFeedback: json['userFeedback'] as String?,
      userFeedbackSubmittedAt: parseDate(json['userFeedbackSubmittedAt']),
      adminReply: json['adminReply'] as String?,
      adminReplySentAt: parseDate(json['adminReplySentAt']),
    );
  }

  bool get hasSubmittedFeedback =>
      userFeedback != null && userFeedback!.trim().isNotEmpty;

  bool get hasAdminReply => adminReply != null && adminReply!.trim().isNotEmpty;

  static const ReportFeedbackState notEligible = ReportFeedbackState(
    eligible: false,
  );
}
