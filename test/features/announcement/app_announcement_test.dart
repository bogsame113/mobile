import 'package:flutter_test/flutter_test.dart';
import 'package:veryfyd/features/announcement/models/app_announcement.dart';

void main() {
  Map<String, dynamic> row([Map<String, dynamic> extra = const {}]) => {
    'id': 'a1',
    'title': 'Update available',
    'message': 'Version 1.2.0 is out.',
    'show_once': true,
    'action_destination': 'url',
    'action_label': 'Update now',
    'action_url': 'https://testflight.apple.com/join/x',
    'published_at': '2026-10-20T04:00:00+00:00',
    ...extra,
  };

  test('reads a row from admin-service', () {
    final a = AppAnnouncement.tryParse(row())!;
    expect(a.id, 'a1');
    expect(a.title, 'Update available');
    expect(a.showOnce, isTrue);
    expect(a.hasAction, isTrue);
    expect(a.actionUrl, 'https://testflight.apple.com/join/x');
    expect(a.publishedAt, isNotNull);
  });

  test('a row with no id or no title is skipped', () {
    expect(AppAnnouncement.tryParse(row({'id': ''})), isNull);
    expect(AppAnnouncement.tryParse(row({'title': '  '})), isNull);
    expect(AppAnnouncement.tryParse('nope'), isNull);
    expect(AppAnnouncement.tryParse(null), isNull);
  });

  test('a link that is not https is never opened: the button is dropped', () {
    final a = AppAnnouncement.tryParse(row({'action_url': 'http://evil.test'}))!;
    expect(a.actionDestination, 'none');
    expect(a.hasAction, isFalse);
    expect(a.actionUrl, isNull);
  });

  test('an unknown destination means no button', () {
    final a = AppAnnouncement.tryParse(row({'action_destination': 'deeplink'}))!;
    expect(a.hasAction, isFalse);
  });

  test('a button with no label is not shown', () {
    final a = AppAnnouncement.tryParse(row({'action_label': null}))!;
    expect(a.hasAction, isFalse);
  });

  test("the what's new button needs no link", () {
    final a = AppAnnouncement.tryParse(row({'action_destination': 'whats_new', 'action_url': null}))!;
    expect(a.hasAction, isTrue);
    expect(a.actionUrl, isNull);
  });

  test('the key is the plain id until it is republished, then it carries the revision', () {
    expect(AppAnnouncement.tryParse(row())!.key, 'a1');
    expect(AppAnnouncement.tryParse(row({'revision': 1}))!.key, 'a1');
    expect(AppAnnouncement.tryParse(row({'revision': 3}))!.key, 'a1#3');
    expect(AppAnnouncement.tryParse(row({'revision': 'x'}))!.key, 'a1');
    expect(AppAnnouncement.tryParse(row({'revision': -4}))!.key, 'a1');
  });

  test('show_once defaults to true', () {
    expect(AppAnnouncement.tryParse(row({'show_once': null}))!.showOnce, isTrue);
    expect(AppAnnouncement.tryParse(row({'show_once': false}))!.showOnce, isFalse);
  });
}
