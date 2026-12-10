import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import '../image/repositories/image_repository.dart';
import 'package:veryfyd/core/utils/image_cache_key.dart';

/// A reusable circular profile picture widget that handles aspect ratio correctly
/// and prevents image stretching regardless of source image dimensions.
///
/// This widget uses CircleAvatar with CachedNetworkImageProvider approach,
/// matching the implementation from create_post_page.dart
///
/// Usage:
/// ```dart
/// CircularProfilePicture(
///   imageUrl: user.profilePic,
///   radius: 20,
/// )
/// ```
class CircularProfilePicture extends StatelessWidget {
  final ImageRepository? imageRepository;
  /// The profile picture URL or file ID
  final String? imageUrl;

  /// The radius of the circular avatar
  final double radius;

  /// Background color when no image is available
  final Color? backgroundColor;

  /// Icon color for the placeholder person icon
  final Color? iconColor;

  /// Whether to use AppImage (for Azure Blob Storage) or direct URL
  /// Set to true when imageUrl is a fileId from Azure storage
  final bool useAppImage;

  /// Container name for AppImage (used only if useAppImage is true)
  final String containerName;

  /// Border color (optional)
  final Color? borderColor;

  /// Border width (optional)
  final double borderWidth;

  /// Optional child shown when no image is available.
  final Widget? fallbackChild;

  /// User level used to select an optional decorative border asset.
  final int? userLevel;

  const CircularProfilePicture({
    super.key,
    this.imageUrl,
    this.radius = 20,
    this.backgroundColor,
    this.iconColor,
    this.useAppImage = false,
    this.containerName = 'user',
    this.borderColor,
    this.borderWidth = 0,
    this.fallbackChild,
    this.userLevel,
    this.imageRepository,
  });

  @override
  Widget build(BuildContext context) {
    final normalizedUrl = ImageRepository.sanitizeImageReference(imageUrl);
    final isDirectUrl = ImageRepository.isNetworkImageUrl(normalizedUrl);

    // If using AppImage (Azure Blob Storage with fileId), fetch URL first
    if (useAppImage && normalizedUrl.isNotEmpty && !isDirectUrl) {
      return _ResolvedProfilePicture(
        fileId: normalizedUrl,
        containerName: containerName,
        repository: imageRepository,
        builder: (context, resolvedUrl) {
          return _buildAvatarWithLevelBorder(
            context,
            _buildCircleAvatar(resolvedUrl),
          );
        },
      );
    }

    // Default: Use direct URL
    return _buildAvatarWithLevelBorder(
      context,
      _buildCircleAvatar(normalizedUrl),
    );
  }

  Widget _buildCircleAvatar(String? url) {
    final avatar = CircleAvatar(
      radius: radius,
      backgroundImage:
          url != null && url.isNotEmpty
              ? CachedNetworkImageProvider(
                url,
                cacheKey: stableImageCacheKey(url),
              )
              : null,
      backgroundColor: backgroundColor ?? Colors.grey[200],
      child:
          url == null || url.isEmpty
              ? (fallbackChild ??
                  Icon(
                    Icons.person,
                    color: iconColor ?? Colors.grey[500],
                    size: radius * 1.2,
                  ))
              : null,
    );

    // Add border if specified
    if (borderWidth > 0 && borderColor != null) {
      return Container(
        width: radius * 2 + borderWidth * 2,
        height: radius * 2 + borderWidth * 2,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: borderColor!, width: borderWidth),
        ),
        child: avatar,
      );
    }

    return avatar;
  }

  String? get _levelBorderAsset {
    final level = userLevel;
    if (level == null || level < 1) return null;
    // Anything above level 5 uses the level 6 border.
    return 'assets/images/border${level > 5 ? 6 : level}.png';
  }

  Widget _buildAvatarWithLevelBorder(BuildContext context, Widget avatar) {
    final asset = _levelBorderAsset;
    if (asset == null) return avatar;

    final avatarSize =
        radius * 2 +
        (borderWidth > 0 && borderColor != null ? borderWidth * 2 : 0);
    final borderSize = avatarSize * 1.55;
    final cacheWidth =
        (borderSize * MediaQuery.devicePixelRatioOf(context)).ceil();

    return SizedBox(
      width: avatarSize,
      height: avatarSize,
      child: Stack(
        alignment: Alignment.center,
        clipBehavior: Clip.none,
        children: [
          avatar,
          IgnorePointer(
            child: OverflowBox(
              minWidth: borderSize,
              maxWidth: borderSize,
              minHeight: borderSize,
              maxHeight: borderSize,
              child: Image.asset(
                asset,
                key: ValueKey<String>('user-level-border-$userLevel'),
                width: borderSize,
                height: borderSize,
                cacheWidth: cacheWidth,
                fit: BoxFit.contain,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Keep the URL lookup alive when scroll-driven parent rebuilds update the
/// avatar's styling. A new source gets a fresh lookup and clears stale data.
class _ResolvedProfilePicture extends StatefulWidget {
  final String fileId;
  final String containerName;
  final ImageRepository? repository;
  final Widget Function(BuildContext, String?) builder;

  const _ResolvedProfilePicture({required this.fileId, required this.containerName,
    required this.repository, required this.builder});

  @override
  State<_ResolvedProfilePicture> createState() => _ResolvedProfilePictureState();
}

class _ResolvedProfilePictureState extends State<_ResolvedProfilePicture> {
  ImageRepository? _defaultRepository;
  late Future<String> _urlFuture;

  Future<String> _resolveUrl() =>
      (widget.repository ?? (_defaultRepository ??= ImageRepository()))
          .getImageFileUrl(widget.containerName, widget.fileId,
            width: ImageRepository.thumbnailImageWidth)
          .then((image) => image.imageUrl)
          .catchError((_) => '');

  @override
  void initState() {
    super.initState();
    _urlFuture = _resolveUrl();
  }

  @override
  void didUpdateWidget(_ResolvedProfilePicture oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.fileId != widget.fileId || oldWidget.containerName != widget.containerName ||
        oldWidget.repository != widget.repository) {
      _urlFuture = _resolveUrl();
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<String>(
    key: ValueKey((widget.fileId, widget.containerName, widget.repository)),
    future: _urlFuture,
    builder: (context, snapshot) => widget.builder(context, snapshot.data),
  );
}
