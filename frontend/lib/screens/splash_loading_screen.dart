import 'dart:async';
import 'package:material_ui/material_ui.dart';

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

class _SplashLoadingScreenState extends State<SplashLoadingScreen> {
  bool _showSplash = true;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    if (widget.splashDuration == Duration.zero) {
      _showSplash = false;
    } else {
      _timer = Timer(widget.splashDuration, () {
        if (mounted) {
          setState(() {
            _showSplash = false;
          });
        }
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 480),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      transitionBuilder: (child, animation) {
        return FadeTransition(
          opacity: animation,
          child: child,
        );
      },
      child: _showSplash
          ? Scaffold(
              key: const ValueKey('splash-screen'),
              body: Container(
                width: double.infinity,
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      Color(0xFFF0F7FF),
                      Color(0xFFE0F2FE),
                      Color(0xFFF8FAFC),
                    ],
                  ),
                ),
                child: SafeArea(
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 7,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFF0D47A1).withValues(alpha: 0.1),
                              borderRadius: BorderRadius.circular(24),
                            ),
                            child: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.directions_bus_rounded,
                                  size: 18,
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
