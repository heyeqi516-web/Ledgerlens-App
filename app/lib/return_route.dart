part of 'main.dart';

/// The same layer stays under the finger and through the final settling frame.
/// Reserve part of the controller for the exit so even a long swipe can cancel.
class _ReturnRoute<T> extends PageRouteBuilder<T> {
  _ReturnRoute(WidgetBuilder page, RouteSettings route)
    : super(
        settings: route,
        pageBuilder: (ctx, _, _) => page(ctx),
        transitionDuration: const Duration(milliseconds: 285),
        reverseTransitionDuration: const Duration(milliseconds: 265),
      );
  late final _EdgeObserver _edge = _EdgeObserver(this);
  bool entering = true;
  double side = 1;
  NavigatorState? _gestureOwner;
  @override
  void install() {
    super.install();
    WidgetsBinding.instance.addObserver(_edge);
    animation!.addStatusListener(_status);
  }

  void _status(AnimationStatus s) {
    if (s == AnimationStatus.completed || s == AnimationStatus.dismissed) {
      entering = false;
      if (!_edge.tracking) _end();
    }
  }

  void _end() {
    final nav = _gestureOwner;
    _gestureOwner = null;
    if (nav != null && nav.mounted) nav.didStopUserGesture();
  }

  @override
  void handleStartBackGesture({double progress = 0}) {
    _gestureOwner = navigator;
    super.handleStartBackGesture(progress: progress);
  }

  @override
  void handleCommitBackGesture() {
    // Flutter's default commit restarts the reverse from 1. Preserve
    // the actual controller position and finish the remaining distance.
    if (!isCurrent) {
      _finishCoveredGesture();
      return;
    }
    navigator?.pop();
    if (controller?.isAnimating != true) _end();
  }

  void _finishCoveredGesture() {
    // A sheet or another page can open while Android still owns the swipe.
    // Restore the page underneath it without popping the new destination
    // or reviving a route that is already leaving the stack.
    final c = controller;
    if (isActive && c != null && !c.isAnimating && !c.isCompleted) {
      c.value = 1;
    }
    _end();
  }

  @override
  void handleCancelBackGesture() {
    if (!isCurrent) {
      _finishCoveredGesture();
      return;
    }
    final c = controller;
    if (c == null || c.isCompleted) {
      _end();
      return;
    }
    c.animateTo(
      1,
      curve: Curves.easeOutCubic,
      duration: Duration(milliseconds: (130 + 130 * (1 - c.value)).round()),
    );
  }

  @override
  bool didPop(T? result) {
    final ok = super.didPop(result);
    final c = controller;
    if (ok && c != null && c.value > 0 && !entering) {
      c.animateBack(
        0,
        duration: Duration(milliseconds: (135 + 125 * c.value).round()),
        curve: const Cubic(.24, .1, .23, 1),
      );
    }
    return ok;
  }

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final v = unit(animation.value);
    final d = entering ? 1 - Curves.easeOutCubic.transform(v) : 1 - v;
    final lift = unit(d / .42);
    final dx = entering ? .20 * d : d * (.29 + .77 * d);
    final scale = 1 - .062 * lift;
    return FractionalTranslation(
      translation: Offset(side * dx, 0),
      child: Transform.scale(
        scale: scale,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(28 * lift),
          clipBehavior: lift > 0 ? Clip.antiAlias : Clip.none,
          child: Opacity(
            opacity: entering ? unit(v * 3) : 1,
            child: RepaintBoundary(child: child),
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(_edge);
    animation?.removeStatusListener(_status);
    super.dispose();
  }
}

class _EdgeObserver with WidgetsBindingObserver {
  _EdgeObserver(this.route);
  final _ReturnRoute<dynamic> route;
  bool tracking = false;
  double at(PredictiveBackEvent event) => 1 - .42 * unit(event.progress);
  @override
  bool handleStartBackGesture(PredictiveBackEvent event) {
    if (event.isButtonEvent ||
        !route.isCurrent ||
        !route.popGestureEnabled ||
        route.popGestureInProgress) {
      return false;
    }
    tracking = true;
    route.side = event.swipeEdge == SwipeEdge.left ? 1 : -1;
    route.handleStartBackGesture(progress: at(event));
    return true;
  }

  @override
  void handleUpdateBackGestureProgress(PredictiveBackEvent event) {
    if (tracking) route.handleUpdateBackGestureProgress(progress: at(event));
  }

  @override
  void handleCancelBackGesture() {
    if (!tracking) return;
    tracking = false;
    route.handleCancelBackGesture();
  }

  @override
  void handleCommitBackGesture() {
    if (!tracking) return;
    tracking = false;
    route.handleCommitBackGesture();
  }
}
