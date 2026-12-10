import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'report.dart';

void main() {
  const steps = [
    StepResult(
      flow: 'f1',
      step: 'login',
      counts: {'/auth/login': 1, '/post/posts': 2},
      frames: {
        'average_frame_build_time_millis': 3.2,
        'worst_frame_build_time_millis': 18.0,
        'missed_frame_build_budget_count': 1,
        'frame_count': 120,
      },
      elapsedMs: 4200,
    ),
    StepResult(
      flow: 'f2',
      step: 'scroll',
      status: 'skipped',
      note: 'only 3 posts in Recent (need 15)',
    ),
  ];

  test(
    'the report keeps counts and timings and marks a skipped flow, never as ok',
    () {
      final report = buildReport(
        stamp: '2026-11-05-1200',
        device: 'iOS simulator',
        steps: steps,
        violations: const [],
      );
      expect(report['skipped'], ['f2/scroll']);
      final md = buildMarkdown(report);
      expect(md, contains('SKIPPED (no data)'));
      expect(md, contains('| f1 | login | ok | 3 | 4200 |'));
      expect(md, contains('`/post/posts`: 2'));
    },
  );

  test(
    'the report has no place for secrets: no such key or word in what we write',
    () {
      final report = buildReport(
        stamp: 's',
        device: 'd',
        steps: steps,
        violations: const ['f1/login /post/posts: 5 requests, budget 4'],
      );
      final text = (jsonEncode(report) + buildMarkdown(report)).toLowerCase();
      for (final word in [
        'token',
        'cookie',
        'password',
        'authorization',
        'secret',
        '@',
      ]) {
        expect(text.contains(word), isFalse, reason: 'found "$word"');
      }
    },
  );

  test('redact removes every secret from a note', () {
    expect(
      redact('login as a@b.c with pw123 failed', ['a@b.c', 'pw123']),
      'login as *** with *** failed',
    );
    expect(redact('nothing to hide', ['', 'x1']), 'nothing to hide');
  });

  test('a step survives a round trip through json', () {
    final again = StepResult.fromJson(
      jsonDecode(jsonEncode(steps.first.toJson())) as Map<String, dynamic>,
    );
    expect(again.counts, steps.first.counts);
    expect(again.totalRequests, 3);
    expect(again.frames['frame_count'], 120);
  });
}
