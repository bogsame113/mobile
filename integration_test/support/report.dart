/// Result model and report writers for the e2e flows. Pure Dart: used by the
/// flows (on the device) and by the driver (on the Mac).
///
/// A report holds endpoint paths, counts and timings only. No tokens, cookies,
/// request bodies, credentials or user data may be put in it.
class StepResult {
  const StepResult({
    required this.flow,
    required this.step,
    this.status = 'ok',
    this.note = '',
    this.counts = const {},
    this.frames = const {},
    this.elapsedMs = 0,
  });

  final String flow;
  final String step;

  /// `ok`, `skipped` (no data to measure: never a pass) or `failed`.
  final String status;
  final String note;
  final Map<String, int> counts;
  final Map<String, num> frames;
  final int elapsedMs;

  int get totalRequests => counts.values.fold(0, (a, b) => a + b);

  Map<String, dynamic> toJson() => {
    'flow': flow,
    'step': step,
    'status': status,
    'note': note,
    'elapsedMs': elapsedMs,
    'totalRequests': totalRequests,
    'counts': counts,
    'frames': frames,
  };

  factory StepResult.fromJson(Map<String, dynamic> json) => StepResult(
    flow: json['flow'] as String,
    step: json['step'] as String,
    status: (json['status'] as String?) ?? 'ok',
    note: (json['note'] as String?) ?? '',
    elapsedMs: (json['elapsedMs'] as num?)?.toInt() ?? 0,
    counts: {
      for (final e in ((json['counts'] as Map?) ?? const {}).entries)
        e.key as String: (e.value as num).toInt(),
    },
    frames: {
      for (final e in ((json['frames'] as Map?) ?? const {}).entries)
        e.key as String: e.value as num,
    },
  );
}

/// Removes every given secret from [text]; used on notes before they are stored.
String redact(String text, Iterable<String> secrets) {
  var out = text;
  for (final secret in secrets) {
    if (secret.isNotEmpty) out = out.replaceAll(secret, '***');
  }
  return out;
}

Map<String, dynamic> buildReport({
  required String stamp,
  required String device,
  required List<StepResult> steps,
  required List<String> violations,
}) => {
  'stamp': stamp,
  'device': device,
  'api': 'https://api.veryfyd.com/v1',
  'steps': [for (final s in steps) s.toJson()],
  'skipped': [
    for (final s in steps.where((s) => s.status == 'skipped'))
      '${s.flow}/${s.step}',
  ],
  'budgetViolations': violations,
};

String buildMarkdown(Map<String, dynamic> report) {
  final steps = [
    for (final s in (report['steps'] as List))
      StepResult.fromJson(Map<String, dynamic>.from(s as Map)),
  ];
  final b = StringBuffer()
    ..writeln('# E2E performance report ${report['stamp']}')
    ..writeln()
    ..writeln('Device: ${report['device']} — API: ${report['api']}')
    ..writeln()
    ..writeln('| Flow | Step | Status | Requests | Time (ms) | Frames | Note |')
    ..writeln('|---|---|---|---:|---:|---|---|');
  for (final s in steps) {
    final f = s.frames;
    final frames = f.isEmpty
        ? '-'
        : 'avg ${_n(f['average_frame_build_time_millis'])} ms, worst ${_n(f['worst_frame_build_time_millis'])} ms, '
              'missed ${_n(f['missed_frame_build_budget_count'])}/${_n(f['frame_count'])}';
    b.writeln(
      '| ${s.flow} | ${s.step} | ${s.status == 'skipped' ? 'SKIPPED (no data)' : s.status} | '
      '${s.totalRequests} | ${s.elapsedMs} | $frames | ${s.note.replaceAll('|', '/')} |',
    );
  }
  final violations = (report['budgetViolations'] as List).cast<String>();
  b
    ..writeln()
    ..writeln(
      violations.isEmpty
          ? 'Budgets: no violations (limits that are null are record only).'
          : 'Budget violations:',
    );
  for (final v in violations) {
    b.writeln('- $v');
  }
  b
    ..writeln()
    ..writeln('## Requests per endpoint');
  for (final s in steps.where((s) => s.counts.isNotEmpty)) {
    b.writeln('\n**${s.flow} / ${s.step}**\n');
    final sorted = s.counts.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    for (final e in sorted) {
      b.writeln('- `${e.key}`: ${e.value}');
    }
  }
  return b.toString();
}

String _n(num? v) => v == null ? '?' : (v is int ? '$v' : v.toStringAsFixed(1));
