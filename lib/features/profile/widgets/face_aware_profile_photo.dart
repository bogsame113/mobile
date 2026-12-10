import 'package:flutter/material.dart';
import 'package:veryfyd/features/profile/utils/profile_photo_focus.dart';
import 'package:veryfyd/shared/image/repositories/image_repository.dart';
import 'package:veryfyd/shared/image/widgets/app_image.dart';

/// The profile photo, cropped to fill its box with the author's face kept in
/// view. Used for the profile header only.
class FaceAwareProfilePhoto extends StatefulWidget {
  const FaceAwareProfilePhoto({
    super.key,
    required this.fileId,
    this.noImageUrl,
    this.containerName = 'user',
    this.focusService,
    this.imageRepository,
  });

  final String fileId;
  final String? noImageUrl;
  final String containerName;
  final ProfilePhotoFocusService? focusService;
  final ImageRepository? imageRepository;

  @override
  State<FaceAwareProfilePhoto> createState() => _FaceAwareProfilePhotoState();
}

class _FaceAwareProfilePhotoState extends State<FaceAwareProfilePhoto> {
  PhotoFocus? _focus;

  ProfilePhotoFocusService get _service =>
      widget.focusService ?? ProfilePhotoFocusService.instance;

  @override
  void initState() {
    super.initState();
    _findFace();
  }

  @override
  void didUpdateWidget(FaceAwareProfilePhoto oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.fileId != widget.fileId) {
      _focus = null;
      _findFace();
    }
  }

  Future<void> _findFace() async {
    final fileId = widget.fileId;
    if (fileId.trim().isEmpty) return;

    if (_service.isKnown(fileId)) {
      _focus = _service.knownFocus(fileId);
      return;
    }

    try {
      // Same width as the photo below asks for, so this is the cached URL.
      final model = await (widget.imageRepository ?? ImageRepository())
          .getImageFileUrl(
            widget.containerName,
            fileId,
            width: ImageRepository.variantWidths.last,
          );
      final focus = await _service.focusFor(
        fileId: fileId,
        imageUrl: model.imageUrl,
      );
      if (!mounted || widget.fileId != fileId) return;
      setState(() => _focus = focus);
    } catch (_) {
      // The photo is still shown, cropped towards the top.
    }
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final box = constraints.biggest;
        final target =
            _focus?.alignmentFor(box) ??
            ProfilePhotoFocusService.fallbackAlignment;
        return TweenAnimationBuilder<Alignment>(
          tween: Tween<Alignment>(end: target),
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
          builder:
              (context, alignment, _) => AppImage(
                containerName: widget.containerName,
                fileId: widget.fileId,
                width: double.infinity,
                height: double.infinity,
                fit: BoxFit.cover,
                alignment: alignment,
                noImageUrl: widget.noImageUrl,
              ),
        );
      },
    );
  }
}
