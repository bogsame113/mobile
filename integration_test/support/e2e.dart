import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show FlutterTimeline;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:veryfyd/core/api/request_budget.dart';

import 'budget_check.dart';
import 'report.dart';
import 'timeline_summary.dart';

/// Thrown inside a measured step when there is nothing to measure (no comments screen for this account, no Posts tab...).
/// The step is recorded as SKIPPED (no data), never as a pass.
class NoData implements Exception {
  const NoData(this.message);
  final String message;
}

/// What the flows share: waiting, measuring a step, and handing the results to the driver.
///
/// Requests are counted with the app's own [RequestBudget] (per normalized endpoint, last minute),
/// so a step must take well under a minute. Only paths and counts are kept.
class E2e {
  E2e(
    this.binding,
    this.tester, {
    required this.budgets,
    required this.secrets,
    this.timelineSteps = const {},
  });

  final IntegrationTestWidgetsFlutterBinding binding;
  final WidgetTester tester;
  final Map<String, dynamic> budgets;

  /// Steps (`flow/step`) to record a VM timeline for (Phase 0 of the frame plan). Traced steps run slower: never use them for the frame baseline.
  final Set<String> timelineSteps;

  /// Summaries of the traced steps (`flow.step.timeline`), made on the device so only a small map travels to the driver.
  final Map<String, dynamic> timelines = {};

  /// Never allowed into a note or a report.
  final List<String> secrets;
  final List<StepResult> steps = [];
  final List<Violation> violations = [];

  static Map<String, dynamic> loadBudgets(String path) {
    if (path.isEmpty) return const {};
    try {
      return jsonDecode(File(path).readAsStringSync()) as Map<String, dynamic>;
    } catch (_) {
      return const {}; // no budgets: every step is record only
    }
  }

  /// The texts on screen (labels, messages), for a failure note. Secrets are removed.
  String visibleTexts({int max = 20}) {
    final out = <String>[];
    for (final element in find.byType(Text).evaluate()) {
      final w = element.widget as Text;
      final t = (w.data ?? w.textSpan?.toPlainText() ?? '').trim();
      if (t.isNotEmpty && !out.contains(t)) out.add(redact(t, secrets));
      if (out.length >= max) break;
    }
    return out.join(' | ');
  }

  /// Pumps until [finder] matches or [timeout] passes. True when it matched.
  Future<bool> waitFor(
    Finder finder, {
    Duration timeout = const Duration(seconds: 60),
  }) async {
    final end = DateTime.now().add(timeout);
    while (DateTime.now().isBefore(end)) {
      if (finder.evaluate().isNotEmpty) return true;
      await tester.pump(const Duration(milliseconds: 200));
    }
    return finder.evaluate().isNotEmpty;
  }

  /// Pumps until no new request has been counted for [quiet], at most [max].
  Future<void> settleNetwork({
    Duration quiet = const Duration(milliseconds: 1500),
    Duration max = const Duration(seconds: 12),
  }) async {
    int total() => RequestBudget.snapshot().values.fold(0, (a, b) => a + b);
    var last = total();
    var since = DateTime.now();
    final end = DateTime.now().add(max);
    while (DateTime.now().isBefore(end)) {
      await tester.pump(const Duration(milliseconds: 200));
      final now = total();
      if (now != last) {
        last = now;
        since = DateTime.now();
      } else if (DateTime.now().difference(since) >= quiet) {
        return;
      }
    }
  }

  /// Runs [body] as one measured step: requests per endpoint, frame summary, elapsed time.
  /// The body returns a note for the report (counts or yes/no facts, never user data), or null.
  Future<StepResult> measure(
    String flow,
    String step,
    Future<String?> Function() body,
  ) async {
    RequestBudget.enabled = true;
    RequestBudget.reset();
    final key = '$flow.$step';
    // ignore: avoid_print
    print('E2E_STEP $flow/$step begin');
    final watch = Stopwatch()..start();
    String? note;
    var status = 'ok';
    try {
      Future<void> run() => binding.watchPerformance(() async {
        note = await body();
        await settleNetwork();
      }, reportKey: key);
      if (timelineSteps.contains('$flow/$step')) {
        // The framework times its own frames, phases and (with debugProfileBuildsEnabled) widget builds; no VM service needed.
        FlutterTimeline.debugCollectionEnabled = true;
        FlutterTimeline.debugReset();
        try {
          await run();
        } finally {
          final blocks = FlutterTimeline.debugCollect().timedBlocks;
          FlutterTimeline.debugCollectionEnabled = false;
          timelines['$key.timeline'] = summarizeTimeline({
            'traceEvents': [
              for (final b in blocks) {'ph': 'X', 'name': b.name, 'ts': b.start, 'dur': b.duration, 'pid': 1, 'tid': 1},
            ],
          });
        }
      } else {
        await run();
      }
    } on NoData catch (skipped) {
      status = 'skipped';
      note = skipped.message;
    } catch (error) {
      status = 'failed';
      note =
          'failed: ${error.runtimeType}: ${error.toString().split('\n').first}';
    }
    watch.stop();
    // ignore: avoid_print
    print(
      'E2E_STEP $flow/$step $status ${watch.elapsedMilliseconds} ms ${note == null ? '' : redact(note!, secrets)}',
    );
    final counts = RequestBudget.snapshot();
    final raw = binding.reportData?[key];
    final frames = <String, num>{
      if (raw is Map)
        for (final e in raw.entries)
          if (e.value is num) e.key as String: e.value as num,
    };
    final found = checkBudget(
      flow: flow,
      step: step,
      counts: counts,
      budgets: budgets,
    );
    violations.addAll(found);
    final result = StepResult(
      flow: flow,
      step: step,
      status: status,
      note: redact(note ?? '', secrets),
      counts: counts,
      frames: frames,
      elapsedMs: watch.elapsedMilliseconds,
    );
    steps.add(result);
    return result;
  }

  /// A flow that has no data to measure is skipped, never passed.
  void skip(String flow, String step, String note) {
    steps.add(
      StepResult(
        flow: flow,
        step: step,
        status: 'skipped',
        note: redact(note, secrets),
      ),
    );
  }

  void fail(String flow, String step, String note) {
    steps.add(
      StepResult(
        flow: flow,
        step: step,
        status: 'failed',
        note: redact(note, secrets),
      ),
    );
  }

  /// Hands everything to the driver (the Mac side writes the report files).
  void publish() {
    binding.reportData = <String, dynamic>{
      // the summaries of traced steps travel with the results; the driver turns them into a readable page
      ...timelines,
      'e2e_steps': [for (final s in steps) s.toJson()],
      'e2e_violations': [for (final v in violations) v.toString()],
      'e2e_failed': [for (final s in steps.where((s) => s.status == 'failed')) '${s.flow}/${s.step}'],
    };
  }
}
