import 'package:cached_network_image/cached_network_image.dart';
import 'package:lucide_icons_flutter/lucide_icons_300.dart';
import 'package:material_ui/material_ui.dart';

import '../constants/app_colors.dart';

/// Cover art with a hairline border and a tight 6px radius.
class PosterImage extends StatelessWidget {
  const PosterImage({
    super.key,
    required this.url,
    this.aspectRatio = 2 / 3,
    this.radius = AppRadii.control,
    this.border = true,
    this.fit = BoxFit.cover,
  });

  final String? url;
  final double? aspectRatio;
  final double radius;
  final bool border;
  final BoxFit fit;

  @override
  Widget build(BuildContext context) {
    final r = BorderRadius.circular(radius);
    Widget image = url == null || url!.isEmpty
        ? const _Fallback()
        : CachedNetworkImage(
            imageUrl: url!,
            fit: fit,
            fadeInDuration: const Duration(milliseconds: 140),
            fadeOutDuration: Duration.zero,
            placeholder: (context, _) => const ColoredBox(color: AppColors.surface2),
            errorWidget: (context, _, _) => const _Fallback(),
          );
    image = ClipRRect(borderRadius: r, child: image);
    if (border) {
      image = DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(borderRadius: r, border: Border.all(color: AppColors.hairline)),
        child: image,
      );
    }
    if (aspectRatio != null) image = AspectRatio(aspectRatio: aspectRatio!, child: image);
    return image;
  }
}

class _Fallback extends StatelessWidget {
  const _Fallback();

  @override
  Widget build(BuildContext context) {
    return const ColoredBox(
      color: AppColors.surface2,
      child: Center(child: Icon(LucideIcons300.film, size: 20, color: AppColors.faint)),
    );
  }
}
