import 'package:equatable/equatable.dart';
import '../../post/models/post_model.dart';

class Comment extends Equatable {
  final String id;
  final String content;
  final DateTime createdAt;
  final DateTime? updatedAt;
  final String postId;
  final String? parentCommentId;
  final Author author;
  final List<Comment> replies;
  final int replyCount;
  final Map<String, int> reactionCounts;

  /// How many reactions the comment has: the comment service sends this, and a
  /// `reactions` list, not `reactionCounts`.
  final int totalReactions;
  final String? userReactionId;
  final String? imageFileId;
  final List<MentionedUser> mentionedUsers;
  final bool isReported;

  const Comment({
    required this.id,
    required this.content,
    required this.createdAt,
    this.updatedAt,
    required this.postId,
    this.parentCommentId,
    required this.author,
    this.replies = const [],
    this.replyCount = 0,
    this.reactionCounts = const {},
    this.totalReactions = 0,
    this.userReactionId,
    this.imageFileId,
    this.mentionedUsers = const [],
    this.isReported = false,
  });

  factory Comment.fromJson(Map<String, dynamic> json) {
    return Comment(
      id: json['id'] ?? '',
      content: json['content'] ?? '',
      createdAt: DateTime.parse(json['createdAt'] ?? DateTime.now().toIso8601String()),
      updatedAt: json['updatedAt'] != null ? DateTime.parse(json['updatedAt']) : null,
      postId: json['postId'] ?? '',
      parentCommentId: json['parentCommentId'],
      author: Author.fromJson(json['author'] ?? {}),
      replies:
          (json['replies'] as List<dynamic>?)
              ?.map((reply) => Comment.fromJson(reply as Map<String, dynamic>))
              .toList() ??
          [],
      replyCount: json['replyCount'] ?? 0,
      reactionCounts: Map<String, int>.from(json['reactionCounts'] ?? {}),
      totalReactions: _readInt(json['totalReactions'] ?? json['total_reactions']),
      userReactionId: json['userReactionId'],
      imageFileId: json['imageFileId'],
      mentionedUsers:
          (json['mentionedUsers'] as List<dynamic>?)
              ?.map((user) => MentionedUser.fromJson(user as Map<String, dynamic>))
              .toList() ??
          [],
      isReported: json['reported'] ?? false,
    );
  }

  static int _readInt(dynamic value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse(value?.toString() ?? '') ?? 0;
  }

  /// True when the comment has at least one reaction.
  bool get hasReactions =>
      totalReactions > 0 || reactionCounts.values.any((count) => count > 0);

  @override
  List<Object?> get props => [
    id,
    content,
    createdAt,
    updatedAt,
    postId,
    parentCommentId,
    author,
    replies,
    replyCount,
    reactionCounts,
    totalReactions,
    userReactionId,
    imageFileId,
    mentionedUsers,
    isReported,
  ];

  Comment copyWith({
    String? id,
    String? content,
    DateTime? createdAt,
    DateTime? updatedAt,
    String? postId,
    String? parentCommentId,
    Author? author,
    List<Comment>? replies,
    int? replyCount,
    Map<String, int>? reactionCounts,
    int? totalReactions,
    String? userReactionId,
    String? imageFileId,
    List<MentionedUser>? mentionedUsers,
    bool? isReported,
  }) {
    return Comment(
      id: id ?? this.id,
      content: content ?? this.content,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      postId: postId ?? this.postId,
      parentCommentId: parentCommentId ?? this.parentCommentId,
      author: author ?? this.author,
      replies: replies ?? this.replies,
      replyCount: replyCount ?? this.replyCount,
      reactionCounts: reactionCounts ?? this.reactionCounts,
      totalReactions: totalReactions ?? this.totalReactions,
      userReactionId: userReactionId ?? this.userReactionId,
      imageFileId: imageFileId ?? this.imageFileId,
      mentionedUsers: mentionedUsers ?? this.mentionedUsers,
      isReported: isReported ?? this.isReported,
    );
  }
}

extension CommentStatus on Comment {
  /// Check if the comment is a temporary/optimistic one.
  /// Temporary comments have IDs starting with 'temp-'.
  bool get isTemporary => id.startsWith('temp-');

  // NOTE: For creating temporary comments, use TempCommentUtility.createTemporary()
  // from '../utils/temp_comment_utility.dart' to avoid code duplication.
}
