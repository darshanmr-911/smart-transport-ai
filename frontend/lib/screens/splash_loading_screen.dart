import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../core/widgets/app_logo.dart';
import '../core/widgets/bus_loading_widget.dart';

/// Startup Moving Bus splash screen that smoothly fades into the Home Dashboard.
class SplashLoadingScreen extends StatefulWidget {
  const SplashLoadingScreen({
    super.key,
    required this.child,
    this.splashDuration = const Duration(milliseconds: 1850),
  });

  final Widget child;
  final Duration splashDuration;

  @override
  State<SplashLoadingScreen> createState() => _SplashLoadingScreenState();
}

class _SplashLoadingScreenState extends State<SplashLoadingScreen>
    with SingleTickerProviderStateMixin {
  bool _showSplash = true;
  Timer? _timer;
  late final AnimationController _logoMotion;

  @override
  void initState() {
    super.initState();
    _logoMotion = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    );
    if (widget.splashDuration == Duration.zero) {
      _showSplash = false;
    } else {
      _logoMotion.repeat(reverse: true);
      _timer = Timer(widget.splashDuration, () {
        if (mounted) {
          setState(() {
            _showSplash = false;
          });
          _logoMotion.stop();
        }
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _logoMotion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 480),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      transitionBuilder: (child, animation) {
        final curved = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
          reverseCurve: Curves.easeInCubic,
        );
        return FadeTransition(
          opacity: curved,
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.97, end: 1).animate(curved),
            child: SlideTransition(
              position: Tween<Offset>(
                begin: const Offset(0, 0.025),
                end: Offset.zero,
              ).animate(curved),
              child: child,
            ),
          ),
        );
      },
      child: _showSplash
          ? Scaffold(
              key: const ValueKey('splash-screen'),
              body: Container(
                width: double.infinity,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: isDark
                        ? const [
                            Color(0xFF101419),
                            Color(0xFF1A2027),
                            Color(0xFF202831),
                          ]
                        : const [
                            Color(0xFFF0F7FF),
                            Color(0xFFE0F2FE),
                            Color(0xFFF8FAFC),
                          ],
                  ),
                ),
                child: SafeArea(
                  child: Center(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          TweenAnimationBuilder<double>(
                            tween: Tween(begin: 0.78, end: 1),
                            duration: const Duration(milliseconds: 850),
                            curve: Curves.elasticOut,
                            builder: (context, scale, child) =>
                                Transform.scale(scale: scale, child: child),
                            child: AnimatedBuilder(
                              animation: _logoMotion,
                              builder: (context, child) {
                                final pulse = Curves.easeInOut.transform(
                                  _logoMotion.value,
                                );
                                return Transform.translate(
                                  offset: Offset(0, -3 * pulse),
                                  child: Container(
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(30),
                                      boxShadow: [
                                        BoxShadow(
                                          color: const Color(0xFFC62828)
                                              .withValues(
                                                alpha: 0.08 + pulse * 0.13,
                                              ),
                                          blurRadius: 16 + pulse * 14,
                                          spreadRadius: pulse * 2,
                                        ),
                                      ],
                                    ),
                                    child: child,
                                  ),
                                );
                              },
                              child: const AppLogo(size: 112, borderWidth: 3),
                            ),
                          ),
                          const SizedBox(height: 22),
                          TweenAnimationBuilder<double>(
                            tween: Tween(begin: 0, end: 1),
                            duration: const Duration(milliseconds: 600),
                            curve: Curves.easeOutCubic,
                            builder: (context, value, child) => Opacity(
                              opacity: value,
                              child: Transform.translate(
                                offset: Offset(0, 12 * (1 - value)),
                                child: child,
                              ),
                            ),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 7,
                              ),
                              decoration: BoxDecoration(
                                color: isDark
                                    ? Colors.white.withValues(alpha: 0.1)
                                    : const Color(0xFF0D47A1)
                                          .withValues(alpha: 0.1),
                                borderRadius: BorderRadius.circular(24),
                              ),
                              child: Wrap(
                                alignment: WrapAlignment.center,
                                children: [
                                  Icon(
                                    Icons.route_rounded,
                                    size: 17,
                                    color: Color(0xFF0D47A1),
                                  ),
                                  SizedBox(width: 8),
                                  Text(
                                    'KSRTC RAMANAGARA & HAROHALLI DEPOTS',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w800,
                                      color: Color(0xFF0D47A1),
                                      letterSpacing: 0.6,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: 16),
                          const Text(
                            'Smart Transport AI',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 28,
                              fontWeight: FontWeight.w900,
                              color: Color(0xFF0F172A),
                              letterSpacing: -0.3,
                            ),
                          ),
                          const SizedBox(height: 6),
                          const Text(
                            'Dynamic Demand Prediction & Route Recommendation Engine',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 13.5,
                              color: Color(0xFF475569),
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          const SizedBox(height: 12),
                          const BusLoadingWidget(
                            message: 'Loading Smart Transport AI...',
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            )
          : KeyedSubtree(
              key: const ValueKey('main-dashboard'),
              child: widget.child,
            ),
    );
  }
}
