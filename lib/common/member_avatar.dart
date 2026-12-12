import 'package:flutter/material.dart';

/// Displays a circular member profile picture when [avatarUrl] is present,
/// falling back to [fallback] when missing or when loading fails.
class MemberAvatar extends StatelessWidget {
  final String? avatarUrl;
  final double size;
  final Color backgroundColor;
  final Widget fallback;

  const MemberAvatar({
    super.key,
    required this.avatarUrl,
    required this.size,
    required this.backgroundColor,
    required this.fallback,
  });

  @override
  Widget build(BuildContext context) {
    final trimmedUrl = avatarUrl?.trim();
    final hasAvatar = trimmedUrl != null && trimmedUrl.isNotEmpty;

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: backgroundColor,
        shape: BoxShape.circle,
      ),
      child: hasAvatar
          ? ClipOval(
              child: Image.network(
                trimmedUrl,
                width: size,
                height: size,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => Center(child: fallback),
              ),
            )
          : Center(child: fallback),
    );
  }
}
