import 'package:flutter_test/flutter_test.dart';
import 'package:veryfyd/core/api/request_budget.dart';

void main() {
  late DateTime clock;
  late List<String> reports;

  setUp(() {
    clock = DateTime(2026, 10, 12, 12);
    reports = [];
    RequestBudget.reset();
    RequestBudget.enabled = true;
    RequestBudget.now = () => clock;
    RequestBudget.report = reports.add;
  });

  tearDown(() {
    RequestBudget.reset();
    RequestBudget.now = DateTime.now;
  });

  test('ids in a path count as one endpoint', () {
    expect(
      RequestBudget.normalize(
        '/connection/connection-count/3f2a9c1e-5b7d-4e8a-9c21-7d4e5f6a8b90?x=1',
      ),
      '/connection/connection-count/:id',
    );
    expect(RequestBudget.normalize('/posts/42/comments'), '/posts/:n/comments');
  });

  test('stays quiet within the budget', () {
    for (var i = 0; i < 40; i++) {
      RequestBudget.record('/connection/get-all-connections');
    }
    expect(reports, isEmpty);
    expect(RequestBudget.snapshot()['/connection/get-all-connections'], 40);
  });

  test('reports an endpoint over its budget once', () {
    for (var i = 0; i < 60; i++) {
      RequestBudget.record('/connection/get-all-connections');
    }
    expect(reports.length, 1);
    expect(reports.single, contains('/connection/get-all-connections'));
    expect(reports.single, contains('budget 40'));
  });

  test('a minute later the count starts again', () {
    for (var i = 0; i < 60; i++) {
      RequestBudget.record('/a');
    }
    clock = clock.add(const Duration(minutes: 2));
    for (var i = 0; i < 5; i++) {
      RequestBudget.record('/a');
    }
    expect(RequestBudget.snapshot()['/a'], 5);
  });

  test('does nothing when it is switched off', () {
    RequestBudget.enabled = false;
    for (var i = 0; i < 100; i++) {
      RequestBudget.record('/a');
    }
    expect(reports, isEmpty);
    expect(RequestBudget.snapshot(), isEmpty);
  });

  test('a custom limit is respected', () {
    for (var i = 0; i < 4; i++) {
      RequestBudget.record('/stream', limit: 3);
    }
    expect(reports.length, 1);
  });
  test('the picture address call has its own, higher budget', () {
    for (var i = 0; i < 41; i++) {
      RequestBudget.record('/multimedia/get-image-url');
    }
    expect(reports, isEmpty, reason: 'a feed shows more than 40 pictures a minute');

    for (var i = 0; i < 110; i++) {
      RequestBudget.record('/multimedia/get-image-url');
    }
    expect(reports, hasLength(1));
    expect(reports.single, contains('budget 150'));
  });

  test('another endpoint keeps the default budget', () {
    for (var i = 0; i < 41; i++) {
      RequestBudget.record('/post/posts');
    }
    expect(reports, hasLength(1));
    expect(reports.single, contains('budget 40'));
  });
}
