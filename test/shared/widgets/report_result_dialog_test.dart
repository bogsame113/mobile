import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:veryfyd/shared/widgets/report_result_dialog.dart';

void main() {
  testWidgets('post report flow retries, removes post, and keeps modal alive', (
    tester,
  ) async {
    var attempts = 0;
    var showPost = true;
    late StateSetter setHarnessState;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) {
              setHarnessState = setState;
              return Column(
                children: [
                  if (showPost) const Text('Reported post content'),
                  TextButton(
                    onPressed: () {
                      runReportSubmissionFlow(
                        context,
                        contentType: 'Post',
                        submit: () async {
                          attempts++;
                          if (attempts == 1) {
                            throw Exception('network unavailable');
                          }
                        },
                        onSuccess: () {
                          setHarnessState(() => showPost = false);
                        },
                      );
                    },
                    child: const Text('Report post'),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );

    await tester.tap(find.text('Report post'));
    await tester.pumpAndSettle();

    expect(find.text('Unable to Submit Report'), findsOneWidget);
    expect(find.text('Reported post content'), findsOneWidget);

    await tester.tap(find.widgetWithText(ElevatedButton, 'Try Again'));
    await tester.pumpAndSettle();

    expect(find.text('Post Reported'), findsOneWidget);
    expect(find.textContaining('this post has been removed'), findsOneWidget);
    expect(find.widgetWithText(ElevatedButton, 'Done'), findsOneWidget);
    expect(find.text('Reported post content'), findsNothing);
    expect(attempts, 2);

    await tester.tap(find.widgetWithText(ElevatedButton, 'Done'));
    await tester.pumpAndSettle();

    expect(find.text('Post Reported'), findsNothing);
  });

  testWidgets('cancelling a failed post report keeps the post visible', (
    tester,
  ) async {
    var attempts = 0;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder:
                (context) => Column(
                  children: [
                    const Text('Original post content'),
                    TextButton(
                      onPressed: () {
                        runReportSubmissionFlow(
                          context,
                          contentType: 'Post',
                          submit: () async {
                            attempts++;
                            throw Exception('network unavailable');
                          },
                          onSuccess: () => fail('success must not run'),
                        );
                      },
                      child: const Text('Report post'),
                    ),
                  ],
                ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Report post'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ElevatedButton, 'Cancel'));
    await tester.pumpAndSettle();

    expect(attempts, 1);
    expect(find.text('Original post content'), findsOneWidget);
    expect(find.text('Unable to Submit Report'), findsNothing);
    expect(find.text('Post Reported'), findsNothing);
    expect(find.byType(SnackBar), findsNothing);
  });
}
