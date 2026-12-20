import 'package:material_ui/material_ui.dart';

/// Smooth slide + fade page route transition between screens.
class SmoothSlideFadeRoute<T> extends PageRouteBuilder<T> {
  SmoothSlideFadeRoute({required this.page})
      : super(
          transitionDuration: const Duration(milliseconds: 340),
          reverseTransitionDuration: const Duration(milliseconds: 260),
          pageBuilder: (context, animation, secondaryAnimation) => page,
          transitionsBuilder: (context, animation, secondaryAnimation, child) {
            final curved = CurvedAnimation(
              parent: animation,
              curve: Curves.easeOutCubic,
              reverseCurve: Curves.easeInCubic,
            );
            final offsetTween = Tween<Offset>(
              begin: const Offset(0.04, 0.025),
              end: Offset.zero,
            );
            return FadeTransition(
              opacity: curved,
              child: SlideTransition(
                position: offsetTween.animate(curved),
                child: child,
              ),
            );
          },
        );

  final Widget page;
}
