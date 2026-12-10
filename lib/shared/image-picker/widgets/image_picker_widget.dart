import 'dart:io';
import 'package:flutter/material.dart';
import '../services/custom_media_picker_service.dart';

class ImagePickerWidget extends StatefulWidget {
  final Function(List<File>) onImagesSelected;
  final int maxImages;
  final double? maxHeight;

  const ImagePickerWidget({
    super.key,
    required this.onImagesSelected,
    this.maxImages = 5,
    this.maxHeight = 150.0,
  });

  @override
  State<ImagePickerWidget> createState() => ImagePickerWidgetState();
}

class ImagePickerWidgetState extends State<ImagePickerWidget> {
  final List<File> _selectedImages = [];

  Future<void> pickImages() async {
    final availableSlots = widget.maxImages - _selectedImages.length;
    if (availableSlots <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'You can select up to ${widget.maxImages} images only.',
          ),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    final images = await CustomMediaPickerService.pickImages(
      context,
      maxAssets: availableSlots,
    );
    if (images.isNotEmpty) {
      setState(() {
        _selectedImages.addAll(images);
        widget.onImagesSelected(_selectedImages);
      });
    }
  }

  void clearSelectedImages() {
    setState(() {
      _selectedImages.clear();
      widget.onImagesSelected(_selectedImages);
    });
  }

  void _removeImage(File image) {
    setState(() {
      _selectedImages.remove(image);
      widget.onImagesSelected(_selectedImages);
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_selectedImages.isEmpty) {
      return const SizedBox.shrink();
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            ..._selectedImages.map((image) {
              return Padding(
                padding: const EdgeInsets.only(right: 8.0),
                child: Stack(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: Image.file(
                        image,
                        height: widget.maxHeight ?? 150.0,
                        width: (widget.maxHeight ?? 150.0) * 1.2,
                        fit: BoxFit.cover,
                      ),
                    ),
                    Positioned(
                      top: 6,
                      right: 6,
                      child: GestureDetector(
                        onTap: () => _removeImage(image),
                        child: Container(
                          width: 24,
                          height: 24,
                          decoration: const BoxDecoration(
                            color: Colors.black54,
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            Icons.close,
                            color: Colors.white,
                            size: 16,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              );
            }),
            if (_selectedImages.length < widget.maxImages)
              GestureDetector(
                onTap: pickImages,
                child: Container(
                  height: widget.maxHeight ?? 150.0,
                  width: (widget.maxHeight ?? 150.0) * 1.2,
                  decoration: BoxDecoration(
                    color: Colors.grey[200],
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Colors.grey.shade400),
                  ),
                  child: const Center(
                    child: Icon(Icons.add, size: 40, color: Colors.grey),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
