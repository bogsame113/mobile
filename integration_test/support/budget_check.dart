/// Budget comparison for the e2e flows. Pure Dart: no Flutter, no device.
///
/// `budgets` has the shape `flow -> step -> endpoint -> max requests`, where a
/// `null` limit means "record only" and never fails. The key `_total` limits the sum of all requests of the step.
class Violation {
  const Violation(this.flow, this.step, this.endpoint, this.count, this.limit);

  final String flow;
  final String step;
  final String endpoint;
  final int count;
  final int limit;

  @override
  String toString() => '$flow/$step $endpoint: $count requests, budget $limit';
}

List<Violation> checkBudget({
  required String flow,
  required String step,
  required Map<String, int> counts,
  required Map<String, dynamic> budgets,
}) {
  final flowLimits = budgets[flow];
  final stepLimits = flowLimits is Map ? flowLimits[step] : null;
  if (stepLimits is! Map) return const [];
  final out = <Violation>[];
  // `_total` is a limit on all requests of the step, so an endpoint that is new (and has no limit of its own) still counts.
  final totalLimit = stepLimits['_total'];
  final total = counts.values.fold(0, (a, b) => a + b);
  if (totalLimit is int && total > totalLimit) {
    out.add(Violation(flow, step, '_total', total, totalLimit));
  }
  counts.forEach((endpoint, count) {
    final limit = stepLimits[endpoint];
    if (limit is int && count > limit) {
      out.add(Violation(flow, step, endpoint, count, limit));
    }
  });
  out.sort((a, b) => a.endpoint.compareTo(b.endpoint));
  return out;
}
