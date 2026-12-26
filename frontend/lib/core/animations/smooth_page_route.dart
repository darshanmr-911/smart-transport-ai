import 'package:material_ui/material_ui.dart';

/// Coordinated slide + fade transitions for entering and leaving a module.
class SmoothSlideFadeRoute<T> extends PageRouteBuilder<T> {
  SmoothSlideFadeRoute({required this.page})
    : super(
        transitionDuration: const Duration(milliseconds: 460),
        reverseTransitionDuration: const Duration(milliseconds: 320),
        pageBuilder: (context, animation, secondaryAnimation) => page,
        transitionsBuilder: (context, animation, secondaryAnimation, child) {
          final curved = CurvedAnimation(
            parent: animation,
            curve: Curves.easeOutQuart,
            reverseCurve: Curves.easeInQuart,
          );
          final offsetTween = Tween<Offset>(
            begin: const Offset(0.075, 0.015),
            end: Offset.zero,
          );
          final underlay = CurvedAnimation(
            parent: secondaryAnimation,
            curve: Curves.easeOutCubic,
            reverseCurve: Curves.easeInCubic,
          );
          return SlideTransition(
            position: Tween<Offset>(
              begin: Offset.zero,
              end: const Offset(-0.025, 0),
            ).animate(underlay),
            child: FadeTransition(
              opacity: curved,
              child: ScaleTransition(
                scale: Tween<double>(begin: 0.965, end: 1).animate(curved),
                child: SlideTransition(
                  position: offsetTween.animate(curved),
                  child: child,
                ),
              ),
            ),
          );
        },
      );

  final Widget page;
}
