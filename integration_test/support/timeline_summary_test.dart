import 'package:flutter_test/flutter_test.dart';

import 'timeline_summary.dart';

Map<String, dynamic> x(String name, num ts, num dur, {int tid = 1}) => {'ph': 'X', 'name': name, 'ts': ts, 'dur': dur, 'pid': 1, 'tid': tid};

void main() {
  // frame A: 40 ms, BUILD 30 (PostCard 18 incl. Image 8), PAINT 5.  frame B: 10 ms (on time).  frame C: 20 ms.
  final timeline = {
    'traceEvents': [
      x('Frame', 0, 40000),
      x('BUILD', 1000, 30000),
      x('PostCard', 2000, 18000),
      x('Image', 3000, 8000),
      x('Profile', 21000, 6000),
      x('PAINT', 31000, 5000),
      x('Frame', 100000, 10000),
      x('BUILD', 101000, 5000),
      x('Frame', 200000, 20000),
      x('BUILD', 201000, 12000),
      x('PostCard', 201500, 9000),
      x('Frame', 5000, 40000, tid: 2), // another thread: must not be mixed in
    ],
  };

  test('counts frames and how late they are', () {
    final s = summarizeTimeline(timeline);
    expect(s['frames'], 4);
    expect(s['lateFrames'], 3);
    // the 40 ms frames are 24 ms over the 16 ms line (two of them: one per thread), the 20 ms one is 4 over, the 10 ms one is on time
    expect(s['distribution'], {'on_time': 1, 'late_under_8ms': 1, 'late_8_to_30ms': 2, 'late_over_30ms': 0});
  });

  test('time goes to phases, and widgets get their own time without their children', () {
    final s = summarizeTimeline(timeline);
    final phases = s['slowFramePhasesMs'] as Map;
    expect(phases['BUILD'], 42.0); // 30 + 12
    expect(phases['PAINT'], 5.0);
    final top = s['topSelfEvents'] as List;
    final postCard = top.firstWhere((e) => e['name'] == 'PostCard') as Map;
    expect(postCard['count'], 2);
    expect(postCard['selfMs'], 10.0 + 9.0); // 18 - 8 (Image) in frame A, 9 in frame C
    final image = top.firstWhere((e) => e['name'] == 'Image') as Map;
    expect(image['selfMs'], 8.0);
    expect(top.first['name'], 'PostCard'); // the biggest self time first
  });

  test('reads B and E pairs as well as complete events', () {
    final s = summarizeTimeline({
      'traceEvents': [
        {'ph': 'B', 'name': 'Frame', 'ts': 0, 'pid': 1, 'tid': 1},
        {'ph': 'B', 'name': 'Widget', 'ts': 1000, 'pid': 1, 'tid': 1},
        {'ph': 'E', 'name': 'Widget', 'ts': 31000, 'pid': 1, 'tid': 1},
        {'ph': 'E', 'name': 'Frame', 'ts': 32000, 'pid': 1, 'tid': 1},
      ],
    });
    expect(s['lateFrames'], 1);
    expect((s['topSelfEvents'] as List).single['selfMs'], 30.0);
  });

  test('says so when there is nothing to read, and keeps no event arguments', () {
    expect(summarizeTimeline({})['note'], 'no traceEvents');
    expect(summarizeTimeline({'traceEvents': <dynamic>[]})['note'], 'no events in the timeline');
    final s = summarizeTimeline({
      'traceEvents': [
        {...x('Frame', 0, 40000), 'args': {'secret': 'user@example.com'}},
        {...x('Thing', 100, 9000), 'args': {'secret': 'user@example.com'}},
      ],
    });
    expect(s.toString().contains('user@example.com'), isFalse);
  });

  test('the readable page lists the culprits and the repeated requests', () {
    final md = buildTimelineMarkdown(stamp: 's', steps: {'f4/open_profile': summarizeTimeline(timeline)}, repeats: {'f4/open_profile': ['connection-count/:id x3']});
    expect(md, contains('## f4/open_profile'));
    expect(md, contains('| PostCard | 2 |'));
    expect(md, contains('connection-count/:id x3'));
  });

  test('without frame markers it reads the whole step: self time per widget and who is built most', () {
    final s = summarizeTimeline({
      'traceEvents': [
        x('BUILD', 0, 30000),
        x('Profile', 1000, 20000),
        x('Text', 2000, 4000),
        x('Text', 8000, 4000),
        x('Padding', 14000, 2000),
      ],
    });
    expect(s['mode'], 'whole step');
    expect((s['phasesMs'] as Map)['BUILD'], 30.0);
    final top = s['topSelfEvents'] as List;
    expect(top.first['name'], 'Profile'); // 20 ms minus its children (4 + 4 + 2) = 10 ms
    expect(top.first['selfMs'], 10.0);
    expect((s['mostBuilt'] as List).first, 'Text x2');
  });
}
