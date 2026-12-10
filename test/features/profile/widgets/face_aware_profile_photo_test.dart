import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:veryfyd/core/api/api_client.dart';
import 'package:veryfyd/features/profile/utils/profile_photo_focus.dart';
import 'package:veryfyd/features/profile/widgets/face_aware_profile_photo.dart';
import 'package:veryfyd/shared/image/repositories/image_repository.dart';
import 'package:veryfyd/shared/image/widgets/app_image.dart';

class _ApiClient extends Mock implements ApiClient {}

class _Finder implements FaceCenterFinder {
  _Finder(this.answer);

  PhotoFocus? answer;
  int calls = 0;

  @override
  Future<PhotoFocus?> find(File file) async {
    calls++;
    return answer;
  }
}

void main() {
  late _ApiClient api;
  late _Finder finder;
  late ProfilePhotoFocusService service;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    ImageRepository.clearAllCache();
    api = _ApiClient();
    when(
      () => api.get(any(), queryParameters: any(named: 'queryParameters')),
    ).thenAnswer(
      (_) async => Response<dynamic>(
        requestOptions: RequestOptions(path: '/multimedia/get-image-url'),
        statusCode: 200,
        data: {'image_url': 'https://example.com/user/photo.jpg'},
      ),
    );
    GetIt.instance.registerSingleton<ApiClient>(api);
    finder = _Finder(
      const PhotoFocus(centerX: 0.5, centerY: 0.25, imageAspect: 0.8),
    );
    service = ProfilePhotoFocusService(
      finder: finder,
      loadFile: (url) async => File('unused'),
    );
  });

  tearDown(() async {
    await GetIt.instance.reset();
    ImageRepository.clearAllCache();
  });

  Widget host({String fileId = 'photo'}) => MaterialApp(
    home: Center(
      child: SizedBox(
        width: 334,
        height: 215,
        child: FaceAwareProfilePhoto(
          fileId: fileId,
          focusService: service,
          imageRepository: ImageRepository(apiClient: api),
        ),
      ),
    ),
  );

  Alignment shownAlignment(WidgetTester tester) =>
      tester.widget<AppImage>(find.byType(AppImage)).alignment;

  testWidgets('crops towards the top until the face is found', (tester) async {
    await tester.pumpWidget(host());

    expect(shownAlignment(tester), ProfilePhotoFocusService.fallbackAlignment);
    await tester.pumpAndSettle();
  });

  testWidgets('moves the crop to the face once it is found', (tester) async {
    await tester.pumpWidget(host());
    await tester.pumpAndSettle();

    expect(finder.calls, 1);
    // A 4:5 photo with the face high up, in a wide box: kept near the top.
    expect(shownAlignment(tester).y, closeTo(-0.86, 0.02));
    expect(shownAlignment(tester).y, isNot(0));
  });

  testWidgets('a photo with no face keeps the top-biased crop', (tester) async {
    finder.answer = null;
    await tester.pumpWidget(host());
    await tester.pumpAndSettle();

    expect(shownAlignment(tester), ProfilePhotoFocusService.fallbackAlignment);
  });

  testWidgets('a photo already checked is framed on the first build', (
    tester,
  ) async {
    await service.focusFor(fileId: 'photo', imageUrl: 'https://x/photo');
    finder.calls = 0;

    await tester.pumpWidget(host());
    await tester.pump();

    expect(finder.calls, 0);
    expect(shownAlignment(tester).y, lessThan(-0.5));
  });

  testWidgets('no photo means no check', (tester) async {
    await tester.pumpWidget(host(fileId: ''));
    await tester.pumpAndSettle();

    expect(finder.calls, 0);
    verifyNever(
      () => api.get(any(), queryParameters: any(named: 'queryParameters')),
    );
  });
}
