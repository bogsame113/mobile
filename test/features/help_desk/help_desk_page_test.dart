import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:veryfyd/features/help_desk/repositories/help_desk_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:veryfyd/features/help_desk/pages/help_desk_page.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    PackageInfo.setMockInitialValues(
      appName: 'Veryfyd',
      packageName: 'com.veryfyd.app',
      version: '1.2.3',
      buildNumber: '45',
      buildSignature: '',
    );
    tempDir = Directory.systemTemp.createTempSync('help_desk_test');
  });

  tearDown(() => tempDir.deleteSync(recursive: true));

  // A real file on disk, so the page can read its size.
  XFile image(String name, {int bytes = 2048}) {
    final file = File('${tempDir.path}${Platform.pathSeparator}$name')
      ..writeAsBytesSync(List.filled(bytes, 0));
    return XFile(file.path);
  }

  Future<void> pumpPage(
    WidgetTester tester, {
    String userName = 'mexample',
    HelpDeskEmailSender? sender,
    HelpDeskImagePicker? picker,
  }) async {
    // Tall enough that five attachments and the button are on screen without scrolling.
    tester.view.physicalSize = const Size(400, 1500);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        routes: {'/home': (_) => const Scaffold(body: Text('Feeds destination'))},
        home: HelpDeskPage(
          userName: userName,
          sendEmailOverride: sender,
          pickImagesOverride: picker,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> fillForm(
    WidgetTester tester, {
    String subject = 'Account verification',
    String message = 'I need help.',
  }) async {
    await tester.enterText(find.byKey(const Key('help-desk-subject')), subject);
    await tester.enterText(find.byKey(const Key('help-desk-message')), message);
    await tester.pumpAndSettle();
  }

  FilledButton continueButton(WidgetTester tester) =>
      tester.widget<FilledButton>(find.byKey(const Key('help-desk-continue')));

  testWidgets('shows the preset support address and does not let the user edit it', (tester) async {
    await pumpPage(tester);

    expect(find.text('Help Desk'), findsOneWidget);
    expect(find.text('Send a message to our support team.'), findsOneWidget);
    expect(find.text('support@veryfyd.com'), findsOneWidget);
    expect(find.text('Support email is preset.'), findsOneWidget);
    expect(find.byIcon(Icons.lock), findsOneWidget);
    // Only Subject and Message are editable; the address is not in a text field.
    expect(find.byType(TextField), findsNWidgets(2));
    expect(find.widgetWithText(TextField, 'support@veryfyd.com'), findsNothing);
  });

  testWidgets('Send Email stays disabled until subject and message are both filled', (
    tester,
  ) async {
    await pumpPage(tester);
    expect(continueButton(tester).onPressed, isNull);

    await fillForm(tester, subject: 'Account verification', message: '   ');
    expect(continueButton(tester).onPressed, isNull);

    await fillForm(tester, subject: '   ', message: 'I need help.');
    expect(continueButton(tester).onPressed, isNull);

    await fillForm(tester);
    expect(continueButton(tester).onPressed, isNotNull);
  });

  testWidgets('submits the subject, message, footer and images to support', (tester) async {
    final first = image('a.png');
    final second = image('b.png');
    HelpDeskMessage? sent;
    await pumpPage(
      tester,
      sender: (email) async {
        sent = email;
        return;
      },
      picker: () async => [first, second],
    );

    await tester.tap(find.text('Add attachment'));
    await tester.pumpAndSettle();
    await fillForm(tester, subject: '  Account verification  ', message: '  I need help.  ');
    await tester.tap(find.byKey(const Key('help-desk-continue')));
    await tester.pumpAndSettle();

    expect(sent, isNotNull);
    expect(sent!.subject, 'Account verification');
    expect(sent!.body, 'I need help.\n\n--\nVeryfyd account: @mexample · App 1.2.3 · Android');
    expect(sent!.attachmentPaths, [first.path, second.path]);
  });

  testWidgets('leaves the account out of the footer when there is no username', (tester) async {
    HelpDeskMessage? sent;
    await pumpPage(
      tester,
      userName: '',
      sender: (email) async {
        sent = email;
        return;
      },
    );

    await fillForm(tester);
    await tester.tap(find.byKey(const Key('help-desk-continue')));
    await tester.pumpAndSettle();

    expect(sent!.body, 'I need help.\n\n--\nApp 1.2.3 · Android');
    expect(sent!.attachmentPaths, isEmpty);
  });

  testWidgets('names iOS in the footer on an iPhone', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    HelpDeskMessage? sent;
    await pumpPage(
      tester,
      sender: (email) async {
        sent = email;
        return;
      },
    );

    await fillForm(tester);
    await tester.tap(find.byKey(const Key('help-desk-continue')));
    await tester.pumpAndSettle();
    // Must be cleared inside the test body, or the framework fails the test.
    debugDefaultTargetPlatformOverride = null;

    expect(sent!.body, endsWith('App 1.2.3 · iOS'));
  });

  testWidgets('lists picked images with name and size, and removes one', (tester) async {
    await pumpPage(
      tester,
      picker:
          () async => [image('shot.png', bytes: 2048), image('big.png', bytes: 3 * 1024 * 1024)],
    );

    await tester.tap(find.text('Add attachment'));
    await tester.pumpAndSettle();

    expect(find.text('shot.png'), findsOneWidget);
    expect(find.text('2 KB'), findsOneWidget);
    expect(find.text('big.png'), findsOneWidget);
    expect(find.text('3.0 MB'), findsOneWidget);

    await tester.tap(find.byTooltip('Remove shot.png'));
    await tester.pumpAndSettle();

    expect(find.text('shot.png'), findsNothing);
    expect(find.text('big.png'), findsOneWidget);
  });

  testWidgets('keeps at most five images and says so', (tester) async {
    var pickerCalls = 0;
    await pumpPage(
      tester,
      picker: () async {
        pickerCalls++;
        return [for (var i = 1; i <= 6; i++) image('img$i.png')];
      },
    );

    await tester.tap(find.text('Add attachment'));
    await tester.pumpAndSettle();

    expect(find.byIcon(Icons.close), findsNWidgets(5));
    expect(find.text('img5.png'), findsOneWidget);
    expect(find.text('img6.png'), findsNothing);
    expect(find.text('You can attach up to 5 images.'), findsOneWidget);

    // Clear the first message so the next assertion can only be satisfied by a new one.
    ScaffoldMessenger.of(tester.element(find.byType(HelpDeskPage))).clearSnackBars();
    await tester.pumpAndSettle();
    expect(find.text('You can attach up to 5 images.'), findsNothing);

    // With five attached, tapping again does not even open the gallery.
    await tester.tap(find.text('Add attachment'));
    await tester.pumpAndSettle();

    expect(pickerCalls, 1);
    expect(find.byIcon(Icons.close), findsNWidgets(5));
    expect(find.text('You can attach up to 5 images.'), findsOneWidget);
  });

  testWidgets('tells the user when the photo gallery cannot open', (tester) async {
    await pumpPage(
      tester,
      picker: () async => throw PlatformException(code: 'photo_access_denied'),
    );

    await tester.tap(find.text('Add attachment'));
    await tester.pumpAndSettle();

    expect(find.text("Couldn't open your photos. Please try again."), findsOneWidget);
    expect(find.byIcon(Icons.close), findsNothing);
  });

  testWidgets('Add attachment works again after the photo gallery fails once', (tester) async {
    var calls = 0;
    await pumpPage(
      tester,
      picker: () async {
        calls++;
        if (calls == 1) throw PlatformException(code: 'photo_access_denied');
        return [image('retry.png')];
      },
    );

    await tester.tap(find.text('Add attachment'));
    await tester.pumpAndSettle();

    expect(find.text("Couldn't open your photos. Please try again."), findsOneWidget);
    expect(find.byIcon(Icons.close), findsNothing);

    await tester.tap(find.text('Add attachment'));
    await tester.pumpAndSettle();

    expect(calls, 2);
    expect(find.text('retry.png'), findsOneWidget);
  });

  testWidgets('confirmed email send shows confirmation and returns to feeds', (tester) async {
    var handedOff = false;
    await pumpPage(
      tester,
      sender: (_) async {
        handedOff = true;
      },
      picker: () async => [image('shot.png')],
    );

    await tester.tap(find.text('Add attachment'));
    await tester.pumpAndSettle();
    await fillForm(tester);
    await tester.tap(find.byKey(const Key('help-desk-continue')));
    await tester.pumpAndSettle();

    expect(handedOff, isTrue);
    expect(find.text('Account verification'), findsOneWidget);
    expect(find.text('I need help.'), findsOneWidget);
    expect(find.text('shot.png'), findsOneWidget);
    expect(find.text('Email sent'), findsOneWidget);
    expect(
      find.text('Your message and attachments have been sent to our support team.'),
      findsOneWidget,
    );
    expect(find.byType(SnackBar), findsNothing);
    expect(find.byType(AlertDialog), findsNothing);
    expect(continueButton(tester).onPressed, isNull);
    await tester.tap(find.text('Back to Feeds'));
    await tester.pumpAndSettle();
    expect(find.text('Feeds destination'), findsOneWidget);
    expect(find.byType(HelpDeskPage), findsNothing);
    expect(Navigator.of(tester.element(find.text('Feeds destination'))).canPop(), isFalse);
  });

  testWidgets('when the support request fails, shows the support address and copies it', (
    tester,
  ) async {
    String? clipboardText;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (
      call,
    ) async {
      if (call.method == 'Clipboard.setData') {
        clipboardText = (call.arguments as Map)['text'] as String?;
      }
      return null;
    });
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );

    await pumpPage(
      tester,
      sender: (_) async => throw Exception('no email app'),
      picker: () async => [image('shot.png')],
    );

    await tester.tap(find.text('Add attachment'));
    await tester.pumpAndSettle();
    await fillForm(tester);
    await tester.tap(find.byKey(const Key('help-desk-continue')));
    await tester.pumpAndSettle();

    expect(find.text("Couldn't send your email"), findsOneWidget);
    expect(find.text('Email sent'), findsNothing);
    expect(find.text("Couldn't send your email. Please try again."), findsOneWidget);
    expect(find.text('Close'), findsOneWidget);

    await tester.tap(find.text('Copy support email'));
    await tester.pumpAndSettle();

    expect(clipboardText, 'support@veryfyd.com');
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('Support email copied.'), findsOneWidget);
    // The user's draft survives the failure.
    expect(find.text('Account verification'), findsOneWidget);
    expect(find.text('I need help.'), findsOneWidget);
    expect(find.text('shot.png'), findsOneWidget);
  });

  testWidgets('Close on the send-failed dialog just closes it', (tester) async {
    await pumpPage(
      tester,
      sender: (_) async => throw Exception('no email app'),
      picker: () async => [image('shot.png')],
    );

    await tester.tap(find.text('Add attachment'));
    await tester.pumpAndSettle();
    await fillForm(tester);
    await tester.tap(find.byKey(const Key('help-desk-continue')));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);

    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();

    expect(find.byType(AlertDialog), findsNothing);
    expect(find.byType(SnackBar), findsNothing);
    expect(find.text('Account verification'), findsOneWidget);
    expect(find.text('I need help.'), findsOneWidget);
    expect(find.text('shot.png'), findsOneWidget);
    expect(continueButton(tester).onPressed, isNotNull);
  });

  testWidgets('a second tap in the same frame opens the request once', (tester) async {
    var calls = 0;
    final gate = Completer<void>();
    await pumpPage(
      tester,
      sender: (_) {
        calls++;
        return gate.future;
      },
    );
    await fillForm(tester);

    await tester.tap(find.byKey(const Key('help-desk-continue')));
    await tester.tap(find.byKey(const Key('help-desk-continue')), warnIfMissed: false);
    await tester.pump();

    expect(calls, 1);

    gate.complete();
    await tester.pumpAndSettle();
  });

  testWidgets('Send Email is disabled while the request is sending', (tester) async {
    final gate = Completer<void>();
    await pumpPage(tester, sender: (_) => gate.future);
    await fillForm(tester);
    expect(continueButton(tester).onPressed, isNotNull);

    await tester.tap(find.byKey(const Key('help-desk-continue')));
    await tester.pump();
    expect(continueButton(tester).onPressed, isNull);
    expect(find.text('Email sent'), findsNothing);

    gate.complete();
    await tester.pumpAndSettle();
    expect(find.text('Email sent'), findsOneWidget);
    expect(continueButton(tester).onPressed, isNull);
  });

  testWidgets('a second tap on Add attachment does not open the gallery twice', (tester) async {
    var calls = 0;
    final gate = Completer<List<XFile>>();
    await pumpPage(
      tester,
      picker: () {
        calls++;
        return gate.future;
      },
    );

    await tester.tap(find.text('Add attachment'));
    await tester.pump();
    await tester.tap(find.text('Add attachment'));
    await tester.pump();

    expect(calls, 1);

    gate.complete([image('a.png'), image('b.png')]);
    await tester.pumpAndSettle();

    expect(find.byIcon(Icons.close), findsNWidgets(2));
  });

  testWidgets('adding to a partly full list keeps only what fits', (tester) async {
    var round = 0;
    await pumpPage(
      tester,
      picker: () async {
        round++;
        return [for (var i = 1; i <= 3; i++) image('r${round}_$i.png')];
      },
    );

    await tester.tap(find.text('Add attachment'));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.close), findsNWidgets(3));
    expect(find.text('You can attach up to 5 images.'), findsNothing);

    await tester.tap(find.text('Add attachment'));
    await tester.pumpAndSettle();

    expect(find.byIcon(Icons.close), findsNWidgets(5));
    expect(find.text('r2_2.png'), findsOneWidget);
    expect(find.text('r2_3.png'), findsNothing);
    expect(find.text('You can attach up to 5 images.'), findsOneWidget);

    await tester.tap(find.byTooltip('Remove r1_1.png'));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.close), findsNWidgets(4));

    await tester.tap(find.text('Add attachment'));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.close), findsNWidgets(5));
  });

  testWidgets('a cancelled pick changes nothing', (tester) async {
    await pumpPage(tester, picker: () async => <XFile>[]);

    await tester.tap(find.text('Add attachment'));
    await tester.pumpAndSettle();

    expect(find.byIcon(Icons.close), findsNothing);
    expect(find.byType(SnackBar), findsNothing);
  });
}
