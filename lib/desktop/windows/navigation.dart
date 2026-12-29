import 'package:flutter/widgets.dart';

/// Navigation reuses mounted GetX pages. Creating another copy can attach two
/// lists to the same controller. Stop at a guarded route even if it is hidden.
class WindowsNavigation extends NavigatorObserver {
  int continuationRevision = 0;
  final _routes = <Route<dynamic>>[];

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _routes.add(route);
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _forget(route);
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _forget(route);
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    if (oldRoute == null) return;
    final index = _routes.indexOf(oldRoute);
    if (index < 0) return;
    if (newRoute == null) {
      _routes.removeAt(index);
    } else {
      _routes[index] = newRoute;
    }
  }

  void _forget(Route<dynamic> route) {
    _routes.remove(route);
    final path = route.settings.name?.split('?').first;
    if (path == '/videoV' || path == '/history' || path == '/later') {
      continuationRevision++;
    }
  }

  /// A null destination means the first route. Open a missing page only
  /// through the supplied callback, after checking the active pop scope.
  bool select({String? destination, VoidCallback? open}) {
    final nav = navigator;
    if (nav == null || _routes.isEmpty) return false;
    final active = _routes.last;
    if (active.willHandlePopInternally ||
        (!active.isFirst &&
            active.popDisposition == RoutePopDisposition.doNotPop)) {
      nav.maybePop();
      return false;
    }
    final target = destination == null
        ? _routes.first
        : _routes.reversed
              .where(
                (route) => route.settings.name?.split('?').first == destination,
              )
              .firstOrNull;
    if (target == null) {
      open?.call();
      return false;
    }
    nav.popUntil(
      (route) =>
          route == target ||
          route.isFirst ||
          route.willHandlePopInternally ||
          route.popDisposition == RoutePopDisposition.doNotPop,
    );
    return target.isCurrent;
  }
}

final windowsNavigation = WindowsNavigation();
