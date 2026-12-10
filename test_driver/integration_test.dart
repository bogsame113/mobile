import 'dart:convert';
import 'dart:io';

import 'package:integration_test/integration_test_driver.dart';

import '../integration_test/support/report.dart';
import '../integration_test/support/timeline_summary.dart';

/// Runs on the Mac. Turns what the flows measured into `reports/<stamp>.json` and `.md`.
/// Only paths, counts and timings are written: no tokens, cookies, request bodies or credentials.
Future<void> main() {
  return integrationDriver(
    responseDataCallback: (data) async {
      if (data == null) return;
      final steps = [
        for (final s in (data['e2e_steps'] as List? ?? const []))
          StepResult.fromJson(Map<String, dynamic>.from(s as Map)),
      ];
      if (steps.isEmpty) return; // a smoke run measures nothing
      final dir0 = Directory(Platform.environment['E2E_REPORT_DIR'] ?? 'reports');
      await dir0.create(recursive: true);
      final stamp0 = Platform.environment['E2E_STAMP'] ?? DateTime.now().toIso8601String();
      // traced steps: a readable page of where the time went in the slow frames, and which requests repeat
      final traced = <String, Map<String, dynamic>>{
        for (final entry in data.entries)
          if (entry.key.endsWith('.timeline') && entry.value is Map)
            entry.key.substring(0, entry.key.length - '.timeline'.length).replaceFirst('.', '/'):
                // the device already summarized it; a raw timeline (traceEvents) is summarized here
                (entry.value as Map).containsKey('traceEvents')
                    ? summarizeTimeline(Map<String, dynamic>.from(entry.value as Map))
                    : Map<String, dynamic>.from(entry.value as Map),
      };
      if (traced.isNotEmpty) {
        final repeats = <String, List<String>>{
          for (final s in steps)
            '${s.flow}/${s.step}': [
              for (final e in s.counts.entries)
                if (e.value > 1) '${e.key.replaceFirst('https://api.veryfyd.com/v1', '')} x${e.value}',
            ],
        };
        await File('${dir0.path}/timeline-$stamp0.json').writeAsString(const JsonEncoder.withIndent('  ').convert(traced));
        await File('${dir0.path}/timeline-$stamp0.md').writeAsString(buildTimelineMarkdown(stamp: stamp0, steps: traced, repeats: repeats));
        stdout.writeln('E2E timeline written: ${dir0.path}/timeline-$stamp0.md');
      }
      final stamp = Platform.environment['E2E_STAMP'] ?? DateTime.now().toIso8601String();
      final report = buildReport(
        stamp: stamp,
        device: Platform.environment['E2E_DEVICE_LABEL'] ?? 'iOS simulator',
        steps: steps,
        violations: [for (final v in (data['e2e_violations'] as List? ?? const [])) '$v'],
      );
      final dir = Directory(Platform.environment['E2E_REPORT_DIR'] ?? 'reports');
      await dir.create(recursive: true);
      await File('${dir.path}/$stamp.json').writeAsString(const JsonEncoder.withIndent('  ').convert(report));
      await File('${dir.path}/$stamp.md').writeAsString(buildMarkdown(report));
      stdout.writeln('E2E report written: ${dir.path}/$stamp.md');
      final failed = [for (final f in (data['e2e_failed'] as List? ?? const [])) '$f'];
      if (failed.isNotEmpty || (report['budgetViolations'] as List).isNotEmpty) {
        stdout.writeln('E2E result: FAILED steps=$failed budgetViolations=${(report['budgetViolations'] as List).length}');
        exit(1);
      }
      stdout.writeln('E2E result: ok (skipped: ${(report['skipped'] as List).length})');
    },
  );
}
