class ImageDimensions {
  final int width;
  final int height;
  final String aspectRatio;

  ImageDimensions({required this.width, required this.height, required this.aspectRatio});

  factory ImageDimensions.fromJson(Map<String, dynamic> json) {
    return ImageDimensions(
      width: json['width'] ?? 0,
      height: json['height'] ?? 0,
      aspectRatio: json['aspect_ratio'] ?? '1:1',
    );
  }

  double get aspectRatioAsDouble {
    try {
      final parts = aspectRatio.split(':');
      if (parts.length == 2) {
        final width = int.tryParse(parts[0]) ?? 1;
        final height = int.tryParse(parts[1]) ?? 1;
        return width / height;
      }
    } catch (e) {
      return 1.0;
    }
    return 1.0;
  }
}

class ImageMetadata {
  final String fileId;
  final String? originalFilename;
  final int fileSize;
  final String contentType;
  final String fileExtension;
  final ImageDimensions? dimensions;
  final String uploadStatus;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final String? source;

  ImageMetadata({
    required this.fileId,
    this.originalFilename,
    required this.fileSize,
    required this.contentType,
    required this.fileExtension,
    this.dimensions,
    required this.uploadStatus,
    this.createdAt,
    this.updatedAt,
    this.source,
  });

  factory ImageMetadata.fromJson(Map<String, dynamic> json) {
    return ImageMetadata(
      fileId: json['file_id'] ?? '',
      originalFilename: json['original_filename'],
      fileSize: json['file_size'] ?? 0,
      contentType: json['content_type'] ?? '',
      fileExtension: json['file_extension'] ?? '',
      dimensions: json['dimensions'] != null ? ImageDimensions.fromJson(json['dimensions']) : null,
      uploadStatus: json['upload_status'] ?? '',
      createdAt: json['created_at'] != null ? DateTime.tryParse(json['created_at']) : null,
      updatedAt: json['updated_at'] != null ? DateTime.tryParse(json['updated_at']) : null,
      source: json['source'],
    );
  }

  String get fileSizeFormatted {
    if (fileSize < 1024) {
      return '$fileSize B';
    } else if (fileSize < 1024 * 1024) {
      return '${(fileSize / 1024).toStringAsFixed(1)} KB';
    } else {
      return '${(fileSize / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
  }
}

class ImageModel {
  final String imageUrl;
  final ImageMetadata? metadata;

  ImageModel({required this.imageUrl, this.metadata});

  factory ImageModel.fromJson(Map<String, dynamic> json) {
    return ImageModel(
      imageUrl: json['image_url'] ?? '',
      metadata: json['metadata'] != null ? ImageMetadata.fromJson(json['metadata']) : null,
    );
  }
}
