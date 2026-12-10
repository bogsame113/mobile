import 'package:equatable/equatable.dart';

abstract class ImageState extends Equatable {
  @override
  List<Object?> get props => [];
}

class ImageInitial extends ImageState {}

class ImageLoading extends ImageState {}

class ImageLoaded extends ImageState {
  final String imageUrl;

  ImageLoaded({required this.imageUrl});

  @override
  List<Object?> get props => [imageUrl];
}

class ImageError extends ImageState {
  final String message;

  ImageError({required this.message});

  @override
  List<Object?> get props => [message];
}
