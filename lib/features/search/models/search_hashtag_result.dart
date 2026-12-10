import 'package:equatable/equatable.dart';

import 'package:veryfyd/features/post/utils/hashtag_utils.dart';

class SearchHashtagResult extends Equatable {
  final String tag;
  final int postCount;

  const SearchHashtagResult({required this.tag, required this.postCount});

  String get normalizedTag => HashtagUtils.normalize(tag) ?? tag.trim();

  factory SearchHashtagResult.fromJson(Map<String, dynamic> json) {
    final rawTag = json['tag']?.toString() ?? json['name']?.toString() ?? '';
    final normalizedTag = HashtagUtils.normalize(rawTag) ?? rawTag.trim();
    final rawPostCount = json['postCount'];

    return SearchHashtagResult(
      tag: normalizedTag,
      postCount:
          rawPostCount is int
              ? rawPostCount
              : int.tryParse(rawPostCount?.toString() ?? '') ?? 0,
    );
  }

  @override
  List<Object?> get props => [tag, postCount];
}
