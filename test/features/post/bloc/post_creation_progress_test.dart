import 'package:flutter_test/flutter_test.dart';
import 'package:veryfyd/features/post/bloc/post_creation_progress.dart';
import 'package:veryfyd/features/post/bloc/post_creation_state.dart';

void main() {
  PostCreationProgressView view(
    PostCreationStage stage, {
    double? progress,
    bool hasVideo = true,
  }) => describePostCreationProgress(
    PostCreationInProgress(stage: stage, progress: progress),
    hasVideo: hasVideo,
  );

  group('optimizing the video', () {
    test('shows the real percent as it moves', () {
      final shown = view(PostCreationStage.compressingVideo, progress: 0.356);

      expect(shown.label, 'Optimizing video');
      expect(shown.value, closeTo(0.356, 1e-9));
      expect(shown.percentText, '36%');
      expect(shown.step, 'Step 1 of 2');
    });

    test('has no number until the encoder reports one', () {
      final shown = view(PostCreationStage.compressingVideo);

      // A bar that moves, not a "0%" that never changes.
      expect(shown.value, isNull);
      expect(shown.percentText, isEmpty);
    });

    test('keeps the value inside 0..100%', () {
      expect(
        view(PostCreationStage.compressingVideo, progress: 1.4).percentText,
        '100%',
      );
      expect(
        view(PostCreationStage.compressingVideo, progress: -0.2).percentText,
        '0%',
      );
    });

    test('has a one word label for the small status chip', () {
      expect(view(PostCreationStage.compressingVideo).shortLabel, 'Optimizing');
      expect(view(PostCreationStage.convertingVideo).shortLabel, 'Converting');
      expect(view(PostCreationStage.uploadingMedia).shortLabel, 'Uploading');
      expect(view(PostCreationStage.creatingPost).shortLabel, 'Posting');
      for (final stage in PostCreationStage.values) {
        expect(view(stage).shortLabel.contains(' '), isFalse);
      }
    });

    test('says why it takes time', () {
      final hint = view(PostCreationStage.compressingVideo).hint;

      expect(hint, contains('smaller'));
      expect(hint, contains('keep the app open'));
    });
  });

  group('the steps that follow', () {
    test('converting has no measure', () {
      final shown = view(PostCreationStage.convertingVideo);

      expect(shown.value, isNull);
      expect(shown.step, 'Step 1 of 2');
    });

    test('uploading shows its own percent and is step 2 of a video post', () {
      final shown = view(PostCreationStage.uploadingMedia, progress: 0.5);

      expect(shown.label, 'Uploading');
      expect(shown.percentText, '50%');
      expect(shown.step, 'Step 2 of 2');
    });

    test('a post without a video is not numbered', () {
      final shown = view(
        PostCreationStage.uploadingMedia,
        progress: 0.5,
        hasVideo: false,
      );

      expect(shown.step, isEmpty);
    });

    test('posting is the last step', () {
      final shown = view(PostCreationStage.creatingPost);

      expect(shown.label, 'Posting');
      expect(shown.step, 'Step 2 of 2');
    });
  });
}
