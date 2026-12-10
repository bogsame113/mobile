import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:veryfyd/features/post/widgets/web_preview_card.dart';

String _page(String title) =>
    '<html><head><title>$title</title>'
    '<meta property="og:title" content="$title">'
    '<meta property="og:description" content="About $title"></head></html>';

Widget _card(String url) =>
    MaterialApp(home: Scaffold(body: WebPreviewCard(url: url, onTap: () {})));

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 3; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  setUp(clearWebPreviewCache);
  tearDown(clearWebPreviewCache);

  testWidgets('a link is fetched once however often its card is mounted', (tester) async {
    var gets = 0;
    await http.runWithClient(
      () async {
        await tester.pumpWidget(_card('https://example.com/a'));
        await _settle(tester);
        expect(find.text('Linked A'), findsOneWidget);

        await tester.pumpWidget(const SizedBox()); // scrolled away
        await tester.pumpWidget(_card('https://example.com/a')); // scrolled back
        await _settle(tester);

        expect(find.text('Linked A'), findsOneWidget);
        expect(gets, 1);
      },
      () => MockClient((request) async {
        gets++;
        return http.Response(_page('Linked A'), 200);
      }),
    );
  });

  testWidgets('cards mounted together share one fetch', (tester) async {
    var gets = 0;
    await http.runWithClient(
      () async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Column(
                children: [
                  WebPreviewCard(url: 'https://example.com/a', onTap: () {}),
                  WebPreviewCard(url: 'https://example.com/a', onTap: () {}),
                ],
              ),
            ),
          ),
        );
        await _settle(tester);

        expect(find.text('Linked A'), findsNWidgets(2));
        expect(gets, 1);
      },
      () => MockClient((request) async {
        gets++;
        return http.Response(_page('Linked A'), 200);
      }),
    );
  });

  testWidgets('a failed fetch is not kept: the next mount tries again', (tester) async {
    var gets = 0;
    await http.runWithClient(
      () async {
        await tester.pumpWidget(_card('https://example.com/a'));
        await _settle(tester);
        expect(find.byIcon(Icons.link), findsOneWidget, reason: 'the plain link card');
        expect(gets, 1);

        await tester.pumpWidget(const SizedBox());
        await tester.pumpWidget(_card('https://example.com/a'));
        await _settle(tester);

        expect(gets, 2);
        expect(find.text('Linked A'), findsOneWidget);
      },
      () => MockClient((request) async {
        gets++;
        return gets == 1 ? http.Response('', 503) : http.Response(_page('Linked A'), 200);
      }),
    );
  });

  testWidgets('a fetch that never answers is given up after 10 s and not kept', (tester) async {
    var gets = 0;
    await http.runWithClient(
      () async {
        await tester.pumpWidget(_card('https://example.com/a'));
        await tester.pump(const Duration(seconds: 9));
        expect(find.byType(CircularProgressIndicator), findsOneWidget, reason: 'still waiting');

        await tester.pump(const Duration(seconds: 2));
        expect(find.byIcon(Icons.link), findsOneWidget, reason: 'given up: the plain link card');

        await tester.pumpWidget(const SizedBox()); // scrolled away
        await tester.pumpWidget(_card('https://example.com/a')); // scrolled back
        await _settle(tester);

        expect(gets, 2, reason: 'the hung fetch was dropped, so the next mount asked again');
        expect(find.text('Linked A'), findsOneWidget);
      },
      () => MockClient((request) async {
        gets++;
        if (gets == 1) return Completer<http.Response>().future; // never answers
        return http.Response(_page('Linked A'), 200);
      }),
    );
  });

  testWidgets('a link has its own preview', (tester) async {
    var gets = 0;
    await http.runWithClient(
      () async {
        await tester.pumpWidget(_card('https://example.com/a'));
        await _settle(tester);
        await tester.pumpWidget(_card('https://example.com/b'));
        await _settle(tester);

        expect(find.text('Linked b'), findsOneWidget);
        expect(gets, 2);
      },
      () => MockClient((request) async {
        gets++;
        final name = request.url.path == '/a' ? 'Linked A' : 'Linked b';
        return http.Response(_page(name), 200);
      }),
    );
  });

  testWidgets('only the 200 newest links are kept', (tester) async {
    final fetched = <String>[];
    await http.runWithClient(
      () async {
        tester.view.physicalSize = const Size(360, 20000);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: Column(
                  children: [
                    for (var i = 0; i <= 200; i++)
                      WebPreviewCard(url: 'https://example.com/$i', onTap: () {}),
                  ],
                ),
              ),
            ),
          ),
        );
        await _settle(tester);
        expect(fetched, hasLength(201));

        fetched.clear();
        await tester.pumpWidget(const SizedBox());
        await tester.pumpWidget(_card('https://example.com/200'));
        await tester.pumpWidget(_card('https://example.com/0'));
        await _settle(tester);

        expect(fetched, ['/0'], reason: 'link 0 was the oldest of 201 and is fetched again');
      },
      () => MockClient((request) async {
        fetched.add(request.url.path);
        return http.Response(_page('Linked ${request.url.path}'), 200);
      }),
    );
  });
}
