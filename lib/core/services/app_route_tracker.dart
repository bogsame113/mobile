import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

class AppRouteTracker extends NavigatorObserver {
  final ValueNotifier<String?> currentRouteName = ValueNotifier<String?>(null);
  String? _pendingRouteName;
  bool _routeUpdateScheduled = false;

  void _updateRouteName(String? routeName) {
    final normalizedRouteName = routeName?.trim();
    if (currentRouteName.value == normalizedRouteName &&
        _pendingRouteName == normalizedRouteName) {
      return;
    }

    _pendingRouteName = normalizedRouteName;
    if (_routeUpdateScheduled) return;

    final scheduler = SchedulerBinding.instance;
    _routeUpdateScheduled = true;
    scheduler.addPostFrameCallback((_) {
      _routeUpdateScheduled = false;
      final pending = _pendingRouteName;
      _pendingRouteName = null;
      if (currentRouteName.value != pending) {
        currentRouteName.value = pending;
      }
    });
    scheduler.ensureVisualUpdate();
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didPush(route, previousRoute);
    _updateRouteName(route.settings.name);
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didPop(route, previousRoute);
    _updateRouteName(previousRoute?.settings.name);
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    super.didReplace(newRoute: newRoute, oldRoute: oldRoute);
    _updateRouteName(newRoute?.settings.name);
  }
}
