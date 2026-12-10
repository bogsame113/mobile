/// Turns a Flutter timeline (the `traceEvents` of one measured step) into what Phase 0 of the frame plan needs:
/// how late the frames were, which phase (BUILD / LAYOUT / PAINT...) and which widgets took the time in the slow frames.
/// Pure Dart: runs on the Mac in the driver and in unit tests. Only event names and durations are read: no arguments,
/// so nothing about a user can end up in the output.
///
/// Needs the Dart stream (`Frame` events, and widget names when `debugProfileBuildsEnabled` is on).
class _Iv {
  _Iv(this.name, this.ts, this.dur, this.tid) : self = dur.toDouble();
  final String name;
  final num ts;
  final num dur;
  final String tid;
  double self; // dur minus its direct children, in microseconds
  num get end => ts + dur;
}

const _phases = {'BUILD', 'LAYOUT', 'PAINT', 'COMPOSITING', 'COMPOSITING BITS', 'FINALIZE TREE', 'UPDATING RENDER OBJECTS'};

List<_Iv> _intervals(List<dynamic> events) {
  final sorted = [for (final e in events) if (e is Map && e['ts'] is num && e['name'] is String) e]
    ..sort((a, b) => (a['ts'] as num).compareTo(b['ts'] as num));
  final out = <_Iv>[];
  final open = <String, List<Map>>{};
  for (final e in sorted) {
    final tid = '${e['pid']}:${e['tid']}';
    switch (e['ph']) {
      case 'X':
        final dur = e['dur'];
        if (dur is num) out.add(_Iv(e['name'] as String, e['ts'] as num, dur, tid));
      case 'B':
        open.putIfAbsent(tid, () => []).add(e);
      case 'E':
        final stack = open[tid];
        if (stack != null && stack.isNotEmpty) {
          final b = stack.removeLast();
          out.add(_Iv(b['name'] as String, b['ts'] as num, (e['ts'] as num) - (b['ts'] as num), tid));
        }
    }
  }
  return out;
}

Map<String, dynamic> summarizeTimeline(Map<String, dynamic> timeline, {double lateMs = 16, int top = 12}) {
  final events = timeline['traceEvents'];
  if (events is! List) return {'note': 'no traceEvents', 'frames': 0};
  final ivs = _intervals(events);
  final frames = ivs.where((i) => i.name == 'Frame').toList()..sort((a, b) => a.ts.compareTo(b.ts));
  if (ivs.isEmpty) return {'note': 'no events in the timeline', 'frames': 0};
  if (frames.isEmpty) return _wholeStep(ivs, events.length, top);

  var onTime = 0, late8 = 0, late30 = 0, lateMore = 0;
  final slow = <_Iv>[];
  for (final f in frames) {
    final over = f.dur / 1000 - lateMs;
    if (over <= 0) {
      onTime++;
    } else {
      slow.add(f);
      if (over < 8) {
        late8++;
      } else if (over < 30) {
        late30++;
      } else {
        lateMore++;
      }
    }
  }

  final byName = <String, List<double>>{};
  final phaseMs = <String, double>{};
  final worstFrames = <Map<String, dynamic>>[];
  for (final f in slow) {
    final inside = ivs.where((i) => !identical(i, f) && i.tid == f.tid && i.ts >= f.ts && i.end <= f.end).toList()
      ..sort((a, b) {
        final c = a.ts.compareTo(b.ts);
        return c != 0 ? c : b.dur.compareTo(a.dur);
      });
    final stack = <_Iv>[];
    for (final i in inside) {
      while (stack.isNotEmpty && stack.last.end <= i.ts) {
        stack.removeLast();
      }
      if (stack.isNotEmpty) stack.last.self -= i.dur;
      stack.add(i);
    }
    final own = <String, double>{};
    for (final i in inside) {
      if (_phases.contains(i.name)) {
        phaseMs[i.name] = (phaseMs[i.name] ?? 0) + i.dur / 1000;
      } else {
        byName.putIfAbsent(i.name, () => []).add(i.self / 1000);
        own[i.name] = (own[i.name] ?? 0) + i.self / 1000;
      }
    }
    final best = own.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    worstFrames.add({
      'ms': double.parse((f.dur / 1000).toStringAsFixed(1)),
      'top': [for (final e in best.take(3)) {'name': e.key, 'selfMs': double.parse(e.value.toStringAsFixed(1))}],
    });
  }
  worstFrames.sort((a, b) => (b['ms'] as double).compareTo(a['ms'] as double));

  final ranked = byName.entries
      .map((e) => {
            'name': e.key,
            'count': e.value.length,
            'selfMs': double.parse(e.value.fold<double>(0, (a, b) => a + b).toStringAsFixed(1)),
            'maxSelfMs': double.parse(e.value.fold<double>(0, (a, b) => a > b ? a : b).toStringAsFixed(1)),
          })
      .toList()
    ..sort((a, b) => (b['selfMs'] as double).compareTo(a['selfMs'] as double));

  return {
    'frames': frames.length,
    'lateMs': lateMs,
    'lateFrames': slow.length,
    'distribution': {'on_time': onTime, 'late_under_8ms': late8, 'late_8_to_30ms': late30, 'late_over_30ms': lateMore},
    'slowFramePhasesMs': {for (final e in phaseMs.entries) e.key: double.parse(e.value.toStringAsFixed(1))},
    'topSelfEvents': ranked.take(top).toList(),
    'worstFrames': worstFrames.take(5).toList(),
  };
}

/// A readable page for the owner: per step, how the late frames split, where the time went, and which requests repeat.
String buildTimelineMarkdown({
  required String stamp,
  required Map<String, Map<String, dynamic>> steps,
  required Map<String, List<String>> repeats,
}) {
  final b = StringBuffer()
    ..writeln('# Timeline culprits $stamp')
    ..writeln()
    ..writeln('Traced runs are slower than normal ones (tracing and widget profiling cost time): use them to see *where* the time goes, '
        'not for the frame percentages of the report.')
    ..writeln();
  steps.forEach((step, s) {
    b.writeln('## $step');
    if (s['mode'] == 'whole step') {
      b.writeln('\n${s['note']}.\n');
      final phases = s['phasesMs'] as Map;
      if (phases.isNotEmpty) b.writeln('Time by phase: ${phases.entries.map((e) => '${e.key} ${e.value} ms').join(', ')}.\n');
      b
        ..writeln('| Widget or event | Count | Self time (ms) | Longest (ms) |')
        ..writeln('|---|---:|---:|---:|');
      for (final e in (s['topSelfEvents'] as List)) {
        b.writeln('| ${e['name']} | ${e['count']} | ${e['selfMs']} | ${e['maxSelfMs']} |');
      }
      b
        ..writeln()
        ..writeln('Built most often: ${(s['mostBuilt'] as List).join(', ')}.')
        ..writeln();
      final rep = repeats[step];
      if (rep != null && rep.isNotEmpty) b.writeln('Repeated requests in this step: ${rep.join(', ')}.\n');
      return;
    }
    if (s['frames'] == 0) {
      b.writeln('\n${s['note']} (events: ${s['eventCount']}, intervals: ${s['intervals']}).');
      final names = s['namesSeen'];
      if (names is List && names.isNotEmpty) b.writeln('\nNames seen: ${names.join(', ')}.');
      b.writeln();
      return;
    }
    final d = s['distribution'] as Map;
    b
      ..writeln()
      ..writeln('${s['frames']} frames, ${s['lateFrames']} later than ${s['lateMs']} ms: '
          '${d['late_under_8ms']} by under 8 ms, ${d['late_8_to_30ms']} by 8-30 ms, ${d['late_over_30ms']} by over 30 ms.')
      ..writeln();
    final phases = s['slowFramePhasesMs'] as Map;
    if (phases.isNotEmpty) {
      b.writeln('Time by phase in the slow frames: ${phases.entries.map((e) => '${e.key} ${e.value} ms').join(', ')}.\n');
    }
    b
      ..writeln('| Widget or event | Count | Self time (ms) | Longest (ms) |')
      ..writeln('|---|---:|---:|---:|');
    for (final e in (s['topSelfEvents'] as List)) {
      b.writeln('| ${e['name']} | ${e['count']} | ${e['selfMs']} | ${e['maxSelfMs']} |');
    }
    b
      ..writeln()
      ..writeln('Worst frames: ${(s['worstFrames'] as List).map((f) => '${f['ms']} ms (${(f['top'] as List).map((t) => '${t['name']} ${t['selfMs']}').join(', ')})').join('; ')}')
      ..writeln();
    final rep = repeats[step];
    if (rep != null && rep.isNotEmpty) b.writeln('Repeated requests in this step: ${rep.join(', ')}.\n');
  });
  return b.toString();
}

/// No frame markers (the framework timed widget builds but not frames): the whole step as one window. Phases are totals, widgets get
/// their own time without their children, so the biggest self time is where a build spends it. Counts show who rebuilds the most.
Map<String, dynamic> _wholeStep(List<_Iv> ivs, int eventCount, int top) {
  final sorted = [...ivs]..sort((a, b) {
      final c = a.ts.compareTo(b.ts);
      return c != 0 ? c : b.dur.compareTo(a.dur);
    });
  final stack = <_Iv>[];
  for (final i in sorted) {
    while (stack.isNotEmpty && stack.last.end <= i.ts) {
      stack.removeLast();
    }
    if (stack.isNotEmpty) stack.last.self -= i.dur;
    stack.add(i);
  }
  final byName = <String, List<double>>{};
  final phaseMs = <String, double>{};
  for (final i in sorted) {
    if (_phases.contains(i.name)) {
      phaseMs[i.name] = (phaseMs[i.name] ?? 0) + i.dur / 1000;
    } else {
      byName.putIfAbsent(i.name, () => []).add(i.self / 1000);
    }
  }
  final ranked = byName.entries
      .map((e) => {
            'name': e.key,
            'count': e.value.length,
            'selfMs': double.parse(e.value.fold<double>(0, (a, b) => a + b).toStringAsFixed(1)),
            'maxSelfMs': double.parse(e.value.fold<double>(0, (a, b) => a > b ? a : b).toStringAsFixed(1)),
          })
      .toList()
    ..sort((a, b) => (b['selfMs'] as double).compareTo(a['selfMs'] as double));
  final mostRebuilt = byName.entries.toList()..sort((a, b) => b.value.length.compareTo(a.value.length));
  return {
    'mode': 'whole step',
    'note': 'no frame markers: the whole step is one window, so these are totals over the step, not over the slow frames',
    'frames': 0,
    'eventCount': eventCount,
    'intervals': ivs.length,
    'phasesMs': {for (final e in phaseMs.entries) e.key: double.parse(e.value.toStringAsFixed(1))},
    'topSelfEvents': ranked.take(top).toList(),
    'mostBuilt': [for (final e in mostRebuilt.take(top)) '${e.key} x${e.value.length}'],
  };
}
