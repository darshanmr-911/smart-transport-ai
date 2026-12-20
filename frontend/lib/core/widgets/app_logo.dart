import 'package:material_ui/material_ui.dart';

/// Brand logo built from the KSRTC bus photo, cropped to the bus front.
class AppLogo extends StatelessWidget {
  const AppLogo({super.key, this.size = 40, this.borderWidth = 2});

  static const String assetPath = 'assets/images/ksrtc_bus.jpg';

  final double size;
  final double borderWidth;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      padding: EdgeInsets.all(borderWidth),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: const LinearGradient(
          colors: [Color(0xFFFFD54F), Color(0xFFFFFFFF)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.18),
            blurRadius: size * 0.2,
            offset: Offset(0, size * 0.06),
          ),
        ],
      ),
      child: ClipOval(
        child: Image.asset(
          assetPath,
          fit: BoxFit.cover,
          // Focus on the bus front (left-centre of the photo).
          alignment: const Alignment(-0.45, 0.0),
          filterQuality: FilterQuality.medium,
          errorBuilder: (context, error, stack) => Container(
            color: const Color(0xFFC62828),
            child: Icon(
              Icons.directions_bus_rounded,
              color: Colors.white,
              size: size * 0.55,
            ),
          ),
        ),
      ),
    );
  }
}

/// AppBar title with logo, app name and an optional subtitle.
class BrandAppBarTitle extends StatelessWidget {
  const BrandAppBarTitle({
    super.key,
    this.title = 'Smart Transport AI',
    this.subtitle,
  });

  final String title;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        const AppLogo(size: 38),
        const SizedBox(width: 12),
        Flexible(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                title,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                  letterSpacing: 0.2,
                ),
              ),
              if (subtitle != null)
                Text(
                  subtitle!,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w500,
                    color: Colors.white.withValues(alpha: 0.85),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
