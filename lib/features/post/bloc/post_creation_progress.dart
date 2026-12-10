import 'post_creation_state.dart';

/// What the user is told while a post is being made: one place for the words
/// and the progress value, so the home button and the create page agree.
class PostCreationProgressView {
  /// Short status, e.g. "Optimizing video".
  final String label;

  /// One word for tight places (the status chip over the post button).
  final String shortLabel;

  /// One line that says what is happening and why it takes time.
  final String hint;

  /// 0..1 for the current step, or null while the step has no measure yet
  /// (a spinner / moving bar instead of a made-up number).
  final double? value;

  /// "Step 1 of 2" for a post with a video, else empty.
  final String step;

  const PostCreationProgressView({
    required this.label,
    required this.shortLabel,
    required this.hint,
    required this.value,
    this.step = '',
  });

  /// "35%" when there is a measure, else empty.
  String get percentText =>
      value == null ? '' : '${(value! * 100).clamp(0, 100).round()}%';
}

/// [hasVideo] is true when the post carries a video, which is the only case
/// with an optimizing step before the upload.
PostCreationProgressView describePostCreationProgress(
  PostCreationInProgress state, {
  bool hasVideo = true,
}) {
  double? measured(double? progress) => progress?.clamp(0.0, 1.0).toDouble();

  switch (state.stage) {
    case PostCreationStage.compressingVideo:
      return PostCreationProgressView(
        label: 'Optimizing video',
        shortLabel: 'Optimizing',
        hint:
            'Making the video smaller so it uploads faster. '
            'Please keep the app open.',
        value: measured(state.progress),
        step: 'Step 1 of 2',
      );
    case PostCreationStage.convertingVideo:
      return const PostCreationProgressView(
        label: 'Converting video',
        shortLabel: 'Converting',
        hint: 'Preparing the video for upload. Please keep the app open.',
        value: null,
        step: 'Step 1 of 2',
      );
    case PostCreationStage.uploadingMedia:
      return PostCreationProgressView(
        label: 'Uploading',
        shortLabel: 'Uploading',
        hint: 'Sending your post. Please keep the app open.',
        value: measured(state.progress),
        step: hasVideo ? 'Step 2 of 2' : '',
      );
    case PostCreationStage.creatingPost:
      return PostCreationProgressView(
        label: 'Posting',
        shortLabel: 'Posting',
        hint: 'Almost done.',
        value: null,
        step: hasVideo ? 'Step 2 of 2' : '',
      );
  }
}
