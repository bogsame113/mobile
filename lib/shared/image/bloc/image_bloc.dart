import 'package:flutter_bloc/flutter_bloc.dart';
import 'image_event.dart';
import 'image_state.dart';
import '../repositories/image_repository.dart';

class ImageBloc extends Bloc<ImageEvent, ImageState> {
  final ImageRepository imageRepository;
  final Map<String, String> _imageCache = {};
  static const int _maxCacheSize = 100;

  // Static cache for sharing across instances
  static final Map<String, String> _staticImageCache = {};

  ImageBloc({required this.imageRepository}) : super(ImageInitial()) {
    on<FetchImageUrl>((event, emit) async {
      // Check cache first
      final cacheKey = '${event.containerName}:${event.fileId}';
      if (_imageCache.containsKey(cacheKey)) {
        emit(ImageLoaded(imageUrl: _imageCache[cacheKey]!));
        return;
      }

      // Check static cache
      if (_staticImageCache.containsKey(cacheKey)) {
        emit(ImageLoaded(imageUrl: _staticImageCache[cacheKey]!));
        return;
      }

      emit(ImageLoading());
      try {
        final imageModel = await imageRepository.getImageFileUrl(event.containerName, event.fileId);

        // Cache the result in both caches
        if (_imageCache.length >= _maxCacheSize) {
          _imageCache.remove(_imageCache.keys.first);
        }
        _imageCache[cacheKey] = imageModel.imageUrl;
        _staticImageCache[cacheKey] = imageModel.imageUrl;

        emit(ImageLoaded(imageUrl: imageModel.imageUrl));
      } catch (e) {
        emit(ImageError(message: e.toString()));
      }
    });
  }

  /// Clear cache for a specific cache key
  static void clearCache(String cacheKey) {
    if (_staticImageCache.containsKey(cacheKey)) {
      _staticImageCache.remove(cacheKey);
    }
  }

  /// Clear all cache
  static void clearAllCache() {
    _staticImageCache.clear();
  }
}
