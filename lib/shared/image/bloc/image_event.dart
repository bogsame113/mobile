import 'package:equatable/equatable.dart';

abstract class ImageEvent extends Equatable {
  @override
  List<Object?> get props => [];
}

class FetchImageUrl extends ImageEvent {
  final String containerName;
  final String fileId;

  FetchImageUrl({required this.containerName, required this.fileId});

  @override
  List<Object?> get props => [containerName, fileId];
}
