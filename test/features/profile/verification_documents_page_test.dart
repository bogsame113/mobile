import 'dart:async';
import 'dart:io';

import 'package:bloc_test/bloc_test.dart';
import 'package:dio/dio.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:mocktail/mocktail.dart';
import 'package:veryfyd/features/auth/bloc/auth_bloc.dart';
import 'package:veryfyd/features/auth/bloc/auth_event.dart';
import 'package:veryfyd/features/auth/bloc/auth_state.dart';
import 'package:veryfyd/features/profile/pages/verification_documents_page.dart';
import 'package:veryfyd/features/profile/repositories/verification_repository.dart';

class _MockVerificationRepository extends Mock
    implements VerificationRepository {}

class _MockImagePicker extends Mock implements ImagePicker {}

class _MockAuthBloc extends MockBloc<AuthEvent, AuthState>
    implements AuthBloc {}

VerificationRecord _emptyRecord() => const VerificationRecord(
  documents: [],
  attachments: [],
  manualVideoFileId: '',
  manualVideoStatus: 'NOT_YET_STARTED',
  targetLevel: null,
  submissions: {},
);

void main() {
  late _MockVerificationRepository repository;
  late _MockImagePicker imagePicker;
  late _MockAuthBloc authBloc;

  setUpAll(() {
    registerFallbackValue(File('id.jpg'));
    registerFallbackValue(ImageSource.gallery);
  });

  setUp(() {
    repository = _MockVerificationRepository();
    imagePicker = _MockImagePicker();
    authBloc = _MockAuthBloc();
    when(
      () => authBloc.state,
    ).thenReturn(const AuthAuthenticatedState(userLevel: 1));
    when(
      () => repository.getMyDocuments(),
    ).thenAnswer((_) async => _emptyRecord());
  });

  Widget _page({ImagePicker? picker}) => BlocProvider<AuthBloc>.value(
    value: authBloc,
    child: MaterialApp(
      home: VerificationDocumentsPage(
        repository: repository,
        imagePicker: picker,
      ),
    ),
  );

  testWidgets('My Documents keeps rows visible while lookup is pending', (
    tester,
  ) async {
    final pendingRecord = Completer<VerificationRecord>();
    when(
      () => repository.getMyDocuments(),
    ).thenAnswer((_) => pendingRecord.future);

    await tester.pumpWidget(_page());
    await tester.tap(find.text('View My Documents'));
    await tester.pump();

    expect(find.text('Government ID 1'), findsOneWidget);
    expect(find.text('Government ID 2'), findsOneWidget);
    expect(find.text('Passport'), findsOneWidget);
    expect(find.text('Manual video'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNWidgets(4));
    expect(find.text('Missing'), findsNothing);
    expect(find.text('Upload'), findsNothing);

    pendingRecord.complete(_emptyRecord());
    await tester.pumpAndSettle();
    expect(find.text('Missing'), findsNWidgets(4));
  });

  testWidgets(
    'saved document opens its signed image without extra API lookups',
    (tester) async {
      when(() => repository.getMyDocuments()).thenAnswer(
        (_) async => const VerificationRecord(
          documents: [
            VerificationDocument(
              documentType: 'identification_card',
              slot: 1,
              fileId: 'verification/id/u/a.png',
              status: 'PENDING',
              imageUrl:
                  'https://media.test/user/verification/id/u/a.png?sig=test',
            ),
          ],
          attachments: [],
          manualVideoFileId: '',
          manualVideoStatus: 'NOT_YET_STARTED',
          targetLevel: null,
          submissions: {},
        ),
      );
      await tester.pumpWidget(_page());
      await tester.pumpAndSettle();
      await tester.tap(find.text('View My Documents'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Government ID 1'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      final image = tester.widget<Image>(find.byType(Image));
      expect((image.image as NetworkImage).url, contains('?sig=test'));
      verify(() => repository.getMyDocuments()).called(1);
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
    },
  );

  testWidgets('failed document lookup leaves rows with quiet retry states', (
    tester,
  ) async {
    when(
      () => repository.getMyDocuments(),
    ).thenThrow(Exception('network unavailable'));

    await tester.pumpWidget(_page());
    await tester.pumpAndSettle();
    await tester.tap(find.text('View My Documents'));
    await tester.pumpAndSettle();

    expect(find.text('Government ID 1'), findsOneWidget);
    expect(find.text('Government ID 2'), findsOneWidget);
    expect(find.text('Passport'), findsOneWidget);
    expect(find.text('Manual video'), findsOneWidget);
    expect(find.text('Unavailable'), findsNWidgets(4));
    expect(find.text('Missing'), findsNothing);
    expect(find.text('Retry'), findsNWidgets(4));

    await tester.tap(find.text('Retry').first);
    await tester.pumpAndSettle();
    verify(() => repository.getMyDocuments()).called(2);
    expect(find.text('Unavailable'), findsNWidgets(4));
  });

  testWidgets('Level 5 users can upload confirmed empty base slots', (
    tester,
  ) async {
    when(
      () => authBloc.state,
    ).thenReturn(const AuthAuthenticatedState(userLevel: 5));

    await tester.pumpWidget(_page());
    await tester.pumpAndSettle();
    await tester.tap(find.text('View My Documents'));
    await tester.pumpAndSettle();

    expect(find.text('Upload'), findsNWidgets(4));
    final idRow = find.ancestor(
      of: find.text('Government ID 1'),
      matching: find.byType(ListTile),
    );
    await tester.tap(find.descendant(of: idRow, matching: find.text('Upload')));
    await tester.pumpAndSettle();

    expect(find.text('Primary ID Type'), findsOneWidget);
  });

  testWidgets(
    'empty base slots stay uploadable while another level is pending',
    (tester) async {
      when(
        () => authBloc.state,
      ).thenReturn(const AuthAuthenticatedState(userLevel: 2));
      when(() => repository.getMyDocuments()).thenAnswer(
        (_) async => VerificationRecord(
          documents: const [],
          attachments: const [],
          manualVideoFileId: '',
          manualVideoStatus: 'NOT_YET_STARTED',
          targetLevel: 3,
          submissions: {
            3: VerificationSubmission(targetLevel: 3, status: 'PENDING'),
          },
        ),
      );

      await tester.pumpWidget(_page());
      await tester.pumpAndSettle();
      await tester.tap(find.text('View My Documents'));
      await tester.pumpAndSettle();

      expect(find.text('Upload'), findsNWidgets(4));
      expect(find.text('Level 3 Application Under Review'), findsOneWidget);
    },
  );

  testWidgets('rejected next level shows remarks and correction action', (
    tester,
  ) async {
    when(() => repository.getMyDocuments()).thenAnswer(
      (_) async => VerificationRecord(
        documents: const [],
        attachments: const [],
        manualVideoFileId: '',
        manualVideoStatus: 'NOT_YET_STARTED',
        targetLevel: 2,
        submissions: {
          2: const VerificationSubmission(
            targetLevel: 2,
            status: 'FAILED',
            remarks: 'Use two different government IDs.',
          ),
        },
      ),
    );

    await tester.pumpWidget(_page());
    await tester.pumpAndSettle();
    await tester.tap(find.text('View My Documents'));
    await tester.pumpAndSettle();

    expect(find.text('Rejected'), findsOneWidget);
    expect(find.text('Use two different government IDs.'), findsOneWidget);
    expect(find.text('Correct Level 2 Application'), findsOneWidget);
  });

  testWidgets('populated base slot stays locked even when its review failed', (
    tester,
  ) async {
    when(() => repository.getMyDocuments()).thenAnswer(
      (_) async => VerificationRecord(
        documents: const [
          VerificationDocument(
            documentType: 'identification_card',
            slot: 1,
            fileId: 'saved-id',
            status: 'FAILED',
            idType: GovernmentIdType.driverLicense,
          ),
        ],
        attachments: const [],
        manualVideoFileId: '',
        manualVideoStatus: 'NOT_YET_STARTED',
        targetLevel: null,
        submissions: const {},
      ),
    );

    await tester.pumpWidget(_page());
    await tester.pumpAndSettle();
    await tester.tap(find.text('View My Documents'));
    await tester.pumpAndSettle();

    expect(find.text('Upload'), findsNWidgets(3));
    final idRow = find.ancestor(
      of: find.text('Government ID 1'),
      matching: find.byType(ListTile),
    );
    expect(
      find.descendant(of: idRow, matching: find.text('Failed')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: idRow, matching: find.text('Upload')),
      findsNothing,
    );
  });

  testWidgets('direct missing-slot upload returns to refreshed documents', (
    tester,
  ) async {
    var documentLookups = 0;
    when(() => repository.getMyDocuments()).thenAnswer((_) async {
      documentLookups++;
      if (documentLookups == 1) return _emptyRecord();
      return VerificationRecord(
        documents: const [
          VerificationDocument(
            documentType: 'identification_card',
            slot: 1,
            fileId: 'new-id',
            status: 'PENDING',
            idType: GovernmentIdType.driverLicense,
            attachmentDetail: '12345',
          ),
        ],
        attachments: const [],
        manualVideoFileId: '',
        manualVideoStatus: 'NOT_YET_STARTED',
        targetLevel: null,
        submissions: const {},
      );
    });
    when(
      () => imagePicker.pickImage(
        source: any(named: 'source'),
        imageQuality: any(named: 'imageQuality'),
      ),
    ).thenAnswer((_) async => XFile('/tmp/id.jpg'));
    when(
      () => repository.uploadGovernmentIdCard(
        slot: 1,
        idType: GovernmentIdType.driverLicense,
        attachmentDetail: '12345',
        file: any(named: 'file'),
      ),
    ).thenAnswer(
      (_) async => const VerificationDocument(
        documentType: 'identification_card',
        slot: 1,
        fileId: 'new-id',
        status: 'PENDING',
        idType: GovernmentIdType.driverLicense,
        attachmentDetail: '12345',
      ),
    );

    await tester.pumpWidget(_page(picker: imagePicker));
    await tester.pumpAndSettle();
    await tester.tap(find.text('View My Documents'));
    await tester.pumpAndSettle();
    final idRow = find.ancestor(
      of: find.text('Government ID 1'),
      matching: find.byType(ListTile),
    );
    await tester.tap(find.descendant(of: idRow, matching: find.text('Upload')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byWidgetPredicate(
        (widget) =>
            widget is RadioListTile<GovernmentIdType> &&
            widget.value == GovernmentIdType.driverLicense,
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    expect(find.text('Upload Primary ID'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '12345');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Take a Photo or Choose from Gallery'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Choose from Gallery'));
    await tester.pumpAndSettle();

    expect(find.text('My Documents'), findsNWidgets(2));
    expect(find.text('Pending'), findsOneWidget);
    expect(documentLookups, 2);
  });

  testWidgets('regular-flow slot conflict refreshes the document record', (
    tester,
  ) async {
    var documentLookups = 0;
    when(() => repository.getMyDocuments()).thenAnswer((_) async {
      documentLookups++;
      return _emptyRecord();
    });
    when(
      () => imagePicker.pickImage(
        source: any(named: 'source'),
        imageQuality: any(named: 'imageQuality'),
      ),
    ).thenAnswer((_) async => XFile('/tmp/id.jpg'));
    when(
      () => repository.uploadGovernmentIdCard(
        slot: 1,
        idType: GovernmentIdType.driverLicense,
        attachmentDetail: '12345',
        file: any(named: 'file'),
      ),
    ).thenThrow(
      DioException(
        requestOptions: RequestOptions(path: '/auth/me/verification/card/1'),
        response: Response(
          requestOptions: RequestOptions(path: '/auth/me/verification/card/1'),
          statusCode: 409,
        ),
      ),
    );

    await tester.pumpWidget(_page(picker: imagePicker));
    await tester.pumpAndSettle();
    await tester.tap(find.text('View My Documents'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Apply for Level Up · Level 2'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byWidgetPredicate(
        (widget) =>
            widget is RadioListTile<GovernmentIdType> &&
            widget.value == GovernmentIdType.driverLicense,
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '12345');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Take a Photo or Choose from Gallery'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Choose from Gallery'));
    await tester.pumpAndSettle();

    expect(find.text('This document was already saved.'), findsOneWidget);
    expect(find.text('Upload Primary ID'), findsOneWidget);
    expect(documentLookups, 2);
  });

  testWidgets('changing a selected card type invalidates its saved upload', (
    tester,
  ) async {
    when(
      () => imagePicker.pickImage(
        source: any(named: 'source'),
        imageQuality: any(named: 'imageQuality'),
      ),
    ).thenAnswer((_) async => XFile('/tmp/id.jpg'));
    when(
      () => repository.uploadGovernmentIdCard(
        slot: 1,
        idType: GovernmentIdType.driverLicense,
        attachmentDetail: '12345',
        file: any(named: 'file'),
      ),
    ).thenAnswer(
      (_) async => VerificationDocument(
        documentType: 'identification_card',
        slot: 1,
        fileId: 'id-card.jpg',
        status: 'PENDING',
        idType: GovernmentIdType.driverLicense,
        attachmentDetail: '12345',
        attachmentType: AttachmentType.card,
      ),
    );

    await tester.pumpWidget(_page(picker: imagePicker));
    await tester.pumpAndSettle();
    await tester.tap(find.text('View My Documents'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Apply for Level Up · Level 2'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byWidgetPredicate(
        (widget) =>
            widget is RadioListTile<GovernmentIdType> &&
            widget.value == GovernmentIdType.driverLicense,
      ),
    );
    await tester.pumpAndSettle();
    final next = tester.widget<ElevatedButton>(
      find.ancestor(
        of: find.text('Next'),
        matching: find.byType(ElevatedButton),
      ),
    );
    next.onPressed!();
    await tester.pumpAndSettle();
    expect(find.text('Upload Primary ID'), findsOneWidget);
    expect(find.byType(TextField), findsOneWidget);
    await tester.enterText(find.byType(TextField), '12345');
    tester.testTextInput.hide();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Take a Photo or Choose from Gallery'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Choose from Gallery'));
    await tester.pumpAndSettle();
    expect(find.text('Photo and ID number saved'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byWidgetPredicate(
        (widget) =>
            widget is RadioListTile<GovernmentIdType> &&
            widget.value == GovernmentIdType.philhealthId,
      ),
    );
    await tester.pumpAndSettle();
    final changedTypeNext = tester.widget<ElevatedButton>(
      find.ancestor(
        of: find.text('Next'),
        matching: find.byType(ElevatedButton),
      ),
    );
    changedTypeNext.onPressed!();
    await tester.pumpAndSettle();

    expect(find.text('Photo and ID number saved'), findsNothing);
    expect(find.text('ID Number'), findsOneWidget);
    final nextButton = tester.widget<ElevatedButton>(
      find.ancestor(
        of: find.text('Next'),
        matching: find.byType(ElevatedButton),
      ),
    );
    expect(nextButton.onPressed, isNull);
  });

  testWidgets('user can start the next level verification flow', (
    tester,
  ) async {
    await tester.pumpWidget(_page());
    await tester.pumpAndSettle();

    await tester.tap(find.text('View My Documents'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Apply for Level Up · Level 2'));
    await tester.pumpAndSettle();

    expect(find.text('Primary ID Type'), findsOneWidget);
    expect(find.text("Driver's License"), findsOneWidget);
    expect(find.text('PhilSys National ID (PhilID)'), findsOneWidget);
    expect(find.text('PhilHealth ID'), findsOneWidget);
  });

  testWidgets('card photo step is gated until the selected ID is uploaded', (
    tester,
  ) async {
    await tester.pumpWidget(_page());
    await tester.pumpAndSettle();

    await tester.tap(find.text('View My Documents'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Apply for Level Up · Level 2'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byWidgetPredicate(
        (widget) =>
            widget is RadioListTile<GovernmentIdType> &&
            widget.value == GovernmentIdType.driverLicense,
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();

    expect(find.text('Upload Primary ID'), findsOneWidget);
    expect(find.byType(TextField), findsOneWidget);
    final nextButton = tester.widget<ElevatedButton>(
      find.ancestor(
        of: find.text('Next'),
        matching: find.byType(ElevatedButton),
      ),
    );
    expect(nextButton.onPressed, isNull);
  });
}
