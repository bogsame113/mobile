import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:veryfyd/core/api/api_client.dart';
import 'package:veryfyd/core/api/session_cleanup.dart';
import 'package:veryfyd/features/profile/repositories/profile_repository.dart';
import 'package:veryfyd/shared/image/repositories/image_repository.dart';

class _Api extends Mock implements ApiClient {}

class _Images extends Mock implements ImageRepository {}

void main() {
  late _Api api;
  late ProfileRepository repository;
  late int calls;

  setUp(() {
    ProfileRepository.invalidateCurrentProfile();
    api = _Api();
    calls = 0;
    when(() => api.get(any())).thenAnswer((_) async {
      calls++;
      return Response<dynamic>(
        requestOptions: RequestOptions(path: '/profile/current-user/get-full-profile'),
        statusCode: 200,
        data: <String, dynamic>{'id': 'me', 'firstName': 'Ana', 'lastName': 'Cruz'},
      );
    });
    when(() => api.put(any(), data: any(named: 'data'))).thenAnswer(
      (_) async => Response<dynamic>(
        requestOptions: RequestOptions(path: '/'),
        statusCode: 200,
        data: <String, dynamic>{},
      ),
    );
    repository = ProfileRepository(apiClient: api, imageRepository: _Images());
  });

  test('the id, the name and the picture are read from one request', () async {
    expect(await repository.getUserId(), 'me');
    expect(await repository.getUserFullName(), 'Ana Cruz');
    await repository.getUserProfilePicture();
    // Another repository on the same client shares the copy.
    final other = ProfileRepository(apiClient: api, imageRepository: _Images());
    expect(await other.getUserId(), 'me');

    expect(calls, 1);
  });

  test('a client of its own has its own copy', () async {
    await repository.getUserId();
    final otherApi = _Api();
    var otherCalls = 0;
    when(() => otherApi.get(any())).thenAnswer((_) async {
      otherCalls++;
      return Response<dynamic>(
        requestOptions: RequestOptions(path: '/'),
        statusCode: 200,
        data: <String, dynamic>{'id': 'someone-else'},
      );
    });

    final other = ProfileRepository(apiClient: otherApi, imageRepository: _Images());

    expect(await other.getUserId(), 'someone-else');
    expect(otherCalls, 1);
  });

  test('editing the profile, or the end of the session, drops the copy', () async {
    await repository.getUserId();
    await repository.updateNicknamePreference(true);
    await repository.getUserId();
    expect(calls, 2);

    SessionCleanup.run();
    await repository.getUserId();
    expect(calls, 3);
  });

  test('a failed read is not kept', () async {
    when(() => api.get(any())).thenAnswer((_) async {
      calls++;
      throw DioException(requestOptions: RequestOptions(path: '/'));
    });

    expect(await repository.getUserId(), isNull);
    expect(await repository.getUserId(), isNull);

    expect(calls, 2);
  });
  test('a read that starts while an edit is on its way is not kept with the old values', () async {
    var name = 'Ana';
    when(() => api.get(any())).thenAnswer((_) async {
      calls++;
      return Response<dynamic>(
        requestOptions: RequestOptions(path: '/'),
        statusCode: 200,
        data: <String, dynamic>{'id': 'me', 'firstName': name, 'lastName': 'Cruz'},
      );
    });
    final finishEdit = Completer<void>();
    when(() => api.put(any(), data: any(named: 'data'))).thenAnswer((_) async {
      await finishEdit.future;
      name = 'Maria'; // the server has the new value once the edit is done
      return Response<dynamic>(
        requestOptions: RequestOptions(path: '/'),
        statusCode: 200,
        data: <String, dynamic>{},
      );
    });

    final edit = repository.updateNicknamePreference(true);
    await Future<void>.delayed(Duration.zero);
    expect(await repository.getUserFullName(), 'Ana Cruz'); // read during the edit
    finishEdit.complete();
    await edit;

    expect(await repository.getUserFullName(), 'Maria Cruz');
  });
}
