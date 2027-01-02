import 'package:material_ui/material_ui.dart';
import 'package:flutter_svg/flutter_svg.dart';

class DrawToolButton extends StatelessWidget {
  final IconData? icon;
  final String? iconAsset;
  final String label;
  final Color tint;
  final double iconSize;
  final double fontSize;
  final VoidCallback? onPressed;

  const DrawToolButton({
    super.key,
    this.icon,
    this.iconAsset,
    required this.label,
    required this.tint,
    required this.iconSize,
    required this.fontSize,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return TextButton(
      onPressed: onPressed,
      style: TextButton.styleFrom(
        padding: const EdgeInsets.symmetric(vertical: 2, horizontal: 4),
        minimumSize: const Size(48, 48),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          iconAsset != null
              ? SvgPicture.asset(
                  iconAsset!,
                  width: iconSize,
                  height: iconSize,
                  colorFilter: ColorFilter.mode(tint, BlendMode.srcIn),
                )
              : Icon(icon, color: tint, size: iconSize),
          const SizedBox(height: 2),
          Text(label,
              style: TextStyle(color: tint, fontSize: fontSize),
              maxLines: 1,
              overflow: TextOverflow.ellipsis),
        ],
      ),
    );
  }
}
