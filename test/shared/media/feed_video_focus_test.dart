import 'package:flutter_test/flutter_test.dart';
import 'package:veryfyd/shared/media/feed_video_focus.dart';

void main() {
  late FeedVideoFocus focus;
  const a = 'a';
  const b = 'b';
  const c = 'c';

  void report(Object owner, double fraction) => focus.report(
    owner,
    fraction,
    playFraction: 0.6,
    keepFraction: 0.42,
  );

  setUp(() => focus = FeedVideoFocus());

  test('nothing is focused until a video is visible enough', () {
    report(a, 0.5);
    expect(focus.focused.value, isNull);

    report(a, 0.6);
    expect(focus.focused.value, a);
  });

  test('the most visible video wins', () {
    report(a, 0.7);
    report(b, 0.9);

    expect(focus.focused.value, b);
  });

  test('a playing video keeps focus down to its keep fraction', () {
    report(a, 0.9);
    report(a, 0.5);
    expect(focus.focused.value, a);

    report(a, 0.4);
    expect(focus.focused.value, isNull);
  });

  test('a more visible video takes focus from a fading one', () {
    report(a, 0.9);
    report(a, 0.5);
    report(b, 0.65);

    expect(focus.focused.value, b);
  });

  test('a barely visible video does not steal focus', () {
    report(a, 0.8);
    report(b, 0.7);

    expect(focus.focused.value, a);
  });

  test('on a tie the current video keeps focus', () {
    report(a, 0.8);
    report(b, 0.8);

    expect(focus.focused.value, a);
  });

  test('on a tie with no current video the newest one wins', () {
    report(a, 0.8);
    report(b, 0.8);
    focus.remove(a);
    report(c, 0.8);
    focus.remove(b);
    report(a, 0.8);

    expect(focus.focused.value, isIn([a, c]));
  });

  test('removing the focused video hands focus to the next one', () {
    report(a, 0.9);
    report(b, 0.7);

    focus.remove(a);

    expect(focus.focused.value, b);
  });

  test('zero visibility forgets the video', () {
    report(a, 0.9);
    report(a, 0);

    expect(focus.focused.value, isNull);
  });

  test('notifies listeners only when focus changes', () {
    var notifications = 0;
    focus.focused.addListener(() => notifications++);

    report(a, 0.9);
    report(a, 0.8);
    report(a, 0.85);
    report(b, 0.95);

    expect(notifications, 2);
  });
}
