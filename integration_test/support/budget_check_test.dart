import 'package:flutter_test/flutter_test.dart';

import 'budget_check.dart';

void main() {
  const budgets = {
    'f2': {
      'scroll': {'/post/posts': 4, '/multimedia/get-image-url': null},
    },
  };

  test('under or equal to the limit is fine', () {
    expect(
      checkBudget(
        flow: 'f2',
        step: 'scroll',
        counts: {'/post/posts': 3},
        budgets: budgets,
      ),
      isEmpty,
    );
    expect(
      checkBudget(
        flow: 'f2',
        step: 'scroll',
        counts: {'/post/posts': 4},
        budgets: budgets,
      ),
      isEmpty,
    );
  });

  test('over the limit names the endpoint, the count and the limit', () {
    final v = checkBudget(
      flow: 'f2',
      step: 'scroll',
      counts: {'/post/posts': 5},
      budgets: budgets,
    );
    expect(v, hasLength(1));
    expect(v.single.toString(), 'f2/scroll /post/posts: 5 requests, budget 4');
  });

  test('a null limit is record only and never fails', () {
    expect(
      checkBudget(
        flow: 'f2',
        step: 'scroll',
        counts: {'/multimedia/get-image-url': 9999},
        budgets: budgets,
      ),
      isEmpty,
    );
  });

  test('an endpoint, a step or a flow without a limit never fails', () {
    expect(
      checkBudget(
        flow: 'f2',
        step: 'scroll',
        counts: {'/other': 50},
        budgets: budgets,
      ),
      isEmpty,
    );
    expect(
      checkBudget(
        flow: 'f2',
        step: 'nope',
        counts: {'/post/posts': 50},
        budgets: budgets,
      ),
      isEmpty,
    );
    expect(
      checkBudget(
        flow: 'f9',
        step: 'scroll',
        counts: {'/post/posts': 50},
        budgets: budgets,
      ),
      isEmpty,
    );
    expect(
      checkBudget(
        flow: 'f2',
        step: 'scroll',
        counts: {'/post/posts': 50},
        budgets: const {},
      ),
      isEmpty,
    );
  });

  test(
    'the first run records only: the shipped budgets.json shape has no limits',
    () {
      const empty = {'f1_start_login_feed': {}, 'f2_feed_scroll': {}};
      expect(
        checkBudget(
          flow: 'f1_start_login_feed',
          step: 'x',
          counts: {'/a': 100},
          budgets: empty,
        ),
        isEmpty,
      );
    },
  );

  test('_total limits all the requests of a step, so a new endpoint without its own limit still counts', () {
    const withTotal = {
      'f1': {
        'login': {'_total': 10, '/auth/login': 1},
      },
    };
    expect(checkBudget(flow: 'f1', step: 'login', counts: {'/auth/login': 1, '/a': 4, '/b': 5}, budgets: withTotal), isEmpty);
    final v = checkBudget(flow: 'f1', step: 'login', counts: {'/auth/login': 1, '/new-call': 10}, budgets: withTotal);
    expect(v.single.toString(), 'f1/login _total: 11 requests, budget 10');
  });
}
