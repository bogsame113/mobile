import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:veryfyd/features/post/bloc/post_creation_bloc.dart';
import 'package:veryfyd/features/post/bloc/post_creation_event.dart';
import 'package:veryfyd/features/post/bloc/post_creation_state.dart';
import 'package:veryfyd/features/post/repositories/post_repository.dart';
import 'package:veryfyd/shared/image-picker/repositories/image_picker_repository.dart';
import 'package:veryfyd/shared/media/video_upload_limits.dart';

class MockPostRepository extends Mock implements PostRepository {}

class MockImagePickerRepository extends Mock implements ImagePickerRepository {}

void main() {
  late MockPostRepository postRepository;
  late MockImagePickerRepository imagePickerRepository;
  late Directory tempDir;
  late File original;
  late List<File> uploaded;

  setUpAll(() {
    registerFallbackValue(File('fallback'));
  });

  setUp(() {
    postRepository = MockPostRepository();
    imagePickerRepository = MockImagePickerRepository();
    tempDir = Directory.systemTemp.createTempSync('video_bloc_test');
    original = File('${tempDir.path}/clip.mp4')..writeAsBytesSync([1, 2, 3, 4]);
    uploaded = [];

    when(
      () => imagePickerRepository.uploadImage(
        any(),
        any(),
        onProgress: any(named: 'onProgress'),
      ),
    ).thenAnswer((invocation) async {
      uploaded.add(invocation.positionalArguments[1] as File);
      return 'file-id';
    });

    // Stop after the uploads: the failure state is enough for these tests.
    when(
      () => postRepository.createPost(
        title: any(named: 'title'),
        content: any(named: 'content'),
        tags: any(named: 'tags'),
        privacy: any(named: 'privacy'),
        imageUrls: any(named: 'imageUrls'),
        mentionedUserIds: any(named: 'mentionedUserIds'),
      ),
    ).thenThrow(Exception('stop after upload'));
    when(
      () => postRepository.createGroupPost(
        groupId: any(named: 'groupId'),
        title: any(named: 'title'),
        content: any(named: 'content'),
        tags: any(named: 'tags'),
        privacy: any(named: 'privacy'),
        imageUrls: any(named: 'imageUrls'),
        mentionedUserIds: any(named: 'mentionedUserIds'),
      ),
    ).thenThrow(Exception('stop after community upload'));
  });

  tearDown(() {
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  PostCreationBloc buildBloc(VideoCompressor compressor) => PostCreationBloc(
    postRepository: postRepository,
    imagePickerRepository: imagePickerRepository,
    videoCompressor: compressor,
  );

  for (final groupId in <String?>[null, 'community-id']) {
    group(
      groupId == null ? 'Regular video posts' : 'Community video posts',
      () {
        Future<List<PostCreationState>> run(
          PostCreationBloc bloc,
          File video,
        ) async {
          final states = <PostCreationState>[];
          final subscription = bloc.stream.listen(states.add);
          bloc.add(
            CreatePostRequested(
              title: 't',
              content: 'c',
              videoFile: video,
              groupId: groupId,
            ),
          );
          await bloc.stream.firstWhere(
            (state) =>
                state is PostCreationFailure || state is PostCreationSuccess,
          );
          await subscription.cancel();
          if (groupId != null && uploaded.isNotEmpty) {
            verify(
              () => postRepository.createGroupPost(
                groupId: groupId,
                title: 't',
                content: 'c',
                tags: any(named: 'tags'),
                privacy: any(named: 'privacy'),
                imageUrls: any(
                  named: 'imageUrls',
                  that: contains('{"id":"file-id","type":"video"}'),
                ),
                mentionedUserIds: any(named: 'mentionedUserIds'),
              ),
            ).called(1);
            verifyNever(
              () => postRepository.createPost(
                title: any(named: 'title'),
                content: any(named: 'content'),
                tags: any(named: 'tags'),
                privacy: any(named: 'privacy'),
                imageUrls: any(named: 'imageUrls'),
                mentionedUserIds: any(named: 'mentionedUserIds'),
              ),
            );
          }
          return states;
        }

        test(
          'uploads the compressed video and deletes it afterwards',
          () async {
            final compressed = File('${tempDir.path}/compressed.mp4')
              ..writeAsBytesSync([1]);
            final bloc = buildBloc((source, {onProgress}) async {
              onProgress?.call(0.5);
              onProgress?.call(1.0);
              return compressed;
            });

            final states = await run(bloc, original);

            expect(uploaded.map((f) => f.path), [compressed.path]);
            expect(compressed.existsSync(), isFalse);
            expect(original.existsSync(), isTrue);
            expect(
              states.whereType<PostCreationInProgress>().map((s) => s.stage),
              contains(PostCreationStage.compressingVideo),
            );
            expect(
              states
                  .whereType<PostCreationInProgress>()
                  .where((s) => s.stage == PostCreationStage.compressingVideo)
                  .map((s) => s.progress),
              containsAll([0.5, 1.0]),
            );
            await bloc.close();
          },
        );

        test('uploads the original mp4 when nothing was compressed', () async {
          final bloc = buildBloc((source, {onProgress}) async => null);

          await run(bloc, original);

          expect(uploaded.map((f) => f.path), [original.path]);
          expect(original.existsSync(), isTrue);
          await bloc.close();
        });

        test(
          'ignores progress reported after compression has finished',
          () async {
            late void Function(double)? lateProgress;
            final bloc = buildBloc((source, {onProgress}) async {
              lateProgress = onProgress;
              return null;
            });

            await run(bloc, original);

            // Must not throw "emit after the event handler completed".
            expect(() => lateProgress?.call(0.9), returnsNormally);
            await bloc.close();
          },
        );

        File sparseFile(String name, int bytes) {
          final file = File('${tempDir.path}/$name');
          final handle = file.openSync(mode: FileMode.write)
            ..truncateSync(bytes);
          handle.closeSync();
          return file;
        }

        test('rejects what is sent when it is 1 GB or more', () async {
          final big = sparseFile('big.mp4', VideoUploadLimits.maxBytes);
          final bloc = buildBloc((source, {onProgress}) async => big);

          final states = await run(bloc, original);

          final failure = states.whereType<PostCreationFailure>().single;
          expect(failure.message, contains('1 GB'));
          verifyNever(
            () => imagePickerRepository.uploadImage(
              any(),
              any(),
              onProgress: any(named: 'onProgress'),
            ),
          );
          expect(uploaded, isEmpty);
          expect(big.existsSync(), isFalse);
          await bloc.close();
        });

        test('a video just under 1 GB goes up', () async {
          final big = sparseFile('under.mp4', VideoUploadLimits.maxBytes - 1);
          final bloc = buildBloc((source, {onProgress}) async => big);

          await run(bloc, original);

          expect(uploaded.map((f) => f.path), [big.path]);
          await bloc.close();
        });

        test(
          'a video of 1 GB or more is refused before any work on it',
          () async {
            final huge = sparseFile('huge.mov', VideoUploadLimits.maxBytes + 1);
            var compressorCalls = 0;
            final bloc = buildBloc((source, {onProgress}) async {
              compressorCalls++;
              return null;
            });

            final states = await run(bloc, huge);

            expect(
              states.whereType<PostCreationFailure>().single.message,
              contains('1 GB'),
            );
            expect(compressorCalls, 0);
            expect(uploaded, isEmpty);
            // The picked file itself is never deleted.
            expect(huge.existsSync(), isTrue);
            await bloc.close();
          },
        );

        test('a long video is not refused for its length', () async {
          // The length is never read: only the weight is judged.
          final heavy = sparseFile('long.mp4', 700 * 1024 * 1024);
          final bloc = buildBloc((source, {onProgress}) async => null);

          await run(bloc, heavy);

          expect(uploaded.map((f) => f.path), [heavy.path]);
          await bloc.close();
        });
      },
    );
  }
}
