import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:veryfyd/features/connection/services/invite_qr_service.dart';
import 'package:veryfyd/features/connection/widgets/invite_qr_sheet.dart';

const _sampleUrl = 'https://veryfyd.com/invite/tok_abc';

class MockInviteQrService extends Mock implements InviteQrService {}

void main() {
  late MockInviteQrService service;

  setUp(() {
    service = MockInviteQrService();
  });

  Future<void> pumpSheet(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: InviteQrSheet(url: _sampleUrl, service: service),
        ),
      ),
    );
  }

  testWidgets('renders a QrImageView with data equal to the passed url',
      (tester) async {
    await pumpSheet(tester);

    // qr_flutter keeps QrImageView.data private, so it can't be read back
    // off the widget directly; the sheet keys the widget by the same url it
    // passes as `data`, giving an observable proxy for the same value.
    expect(find.byType(QrImageView), findsOneWidget);
    expect(
      find.byKey(const ValueKey('invite-qr-$_sampleUrl')),
      findsOneWidget,
    );
  });

  testWidgets(
      'tapping Save image calls saveToGallery(url) once and shows the '
      'success snackbar', (tester) async {
    when(() => service.saveToGallery(_sampleUrl)).thenAnswer((_) async => true);
    await pumpSheet(tester);

    await tester.tap(find.text('Save image'));
    await tester.pumpAndSettle();

    verify(() => service.saveToGallery(_sampleUrl)).called(1);
    expect(find.text('QR code saved to Photos'), findsOneWidget);
  });

  testWidgets('save failure shows the failure snackbar', (tester) async {
    when(() => service.saveToGallery(_sampleUrl))
        .thenAnswer((_) async => false);
    await pumpSheet(tester);

    await tester.tap(find.text('Save image'));
    await tester.pumpAndSettle();

    expect(find.text('Couldn\'t save QR code'), findsOneWidget);
  });

  testWidgets('tapping Share calls shareImage(url) once', (tester) async {
    when(() => service.shareImage(_sampleUrl)).thenAnswer((_) async {});
    await pumpSheet(tester);

    await tester.tap(find.text('Share'));
    await tester.pumpAndSettle();

    verify(() => service.shareImage(_sampleUrl)).called(1);
  });
}
