import 'package:dio/dio.dart';
import 'package:get_it/get_it.dart';
import '../../../core/api/api_client.dart';
import '../models/comment_model.dart';

class CommentRepository {
  final ApiClient _apiClient;

  CommentRepository({ApiClient? apiClient}) : _apiClient = apiClient ?? GetIt.instance<ApiClient>();

  // Add a comment to a post
  Future<Comment> addComment({
    required String postId,
    required String content,
    String? parentCommentId,
    String? imageFileId,
    List<String>? mentionedUserIds,
  }) async {
    try {
      final data = <String, dynamic>{'content': content, 'postId': postId};

      // Add parentCommentId only if it's provided (for replies)
      if (parentCommentId != null && parentCommentId.isNotEmpty) {
        data['parentCommentId'] = parentCommentId;
      }
      if (imageFileId != null && imageFileId.isNotEmpty) {
        data['imageFileId'] = imageFileId;
      }
      if (mentionedUserIds != null && mentionedUserIds.isNotEmpty) {
        data['mentionedUserIds'] = mentionedUserIds;
      }

      // Make API call
      final response = await _apiClient.post('/comment/comments/create', data: data);

      if (response.statusCode == 201 || response.statusCode == 200) {
        return Comment.fromJson(response.data);
      } else {
        throw Exception('Failed to add comment: ${response.statusCode}');
      }
    } on DioException catch (e) {
      // Log more details about the error if available
      if (e.response != null) {}
      throw Exception('Network error: ${e.message}');
    } catch (e) {
      throw Exception('Error adding comment: $e');
    }
  }

  // Get comments for a post
  Future<List<Comment>> getPostComments(String postId) async {
    try {
      // Updated URL path to match the API endpoint
      final response = await _apiClient.get('/comment/comments/post/$postId');

      if (response.statusCode == 200) {
        final List<dynamic> commentsJson = response.data;
        return commentsJson.map((json) => Comment.fromJson(json)).toList();
      } else {
        throw Exception('Failed to load comments: ${response.statusCode}');
      }
    } on DioException catch (e) {
      throw Exception('Network error: ${e.message}');
    } catch (e) {
      throw Exception('Error processing comments: $e');
    }
  }

  // Get replies for a specific comment
  Future<List<Comment>> getCommentReplies(String commentId) async {
    try {
      final response = await _apiClient.get('/comment/comments/replies/$commentId');

      if (response.statusCode == 200) {
        final List<dynamic> repliesJson = response.data;
        return repliesJson.map((json) => Comment.fromJson(json)).toList();
      } else {
        throw Exception('Failed to load replies: ${response.statusCode}');
      }
    } on DioException catch (e) {
      throw Exception('Network error: ${e.message}');
    } catch (e) {
      throw Exception('Error processing replies: $e');
    }
  }

  // Get detailed comment data including replies
  Future<Comment> getCommentDetails(String commentId) async {
    try {
      final response = await _apiClient.get('/comment/comments/show/$commentId');

      if (response.statusCode == 200) {
        // Inspect the response data
        final responseData = response.data;

        // Check for replies field
        if (responseData is Map<String, dynamic> && responseData.containsKey('replies')) {
          final repliesData = responseData['replies'];
          if (repliesData is List) {
            // Log first reply if available
            if (repliesData.isNotEmpty) {}
          }
        } else {}

        // Parse the full Comment object
        final comment = Comment.fromJson(responseData);

        return comment;
      } else {
        throw Exception('Failed to load comment details: ${response.statusCode}');
      }
    } on DioException catch (e) {
      if (e.response != null) {}
      throw Exception('Network error: ${e.message}');
    } catch (e) {
      throw Exception('Error processing comment details: $e');
    }
  }

  Future<void> deleteComment(String commentId) async {
    try {
      final response = await _apiClient.delete('/comment/comments/delete/$commentId');

      if (response.statusCode == 200 || response.statusCode == 204) {
      } else {
        throw Exception('Failed to delete comment: ${response.statusCode}');
      }
    } on DioException catch (e) {
      throw Exception('Network error: ${e.message}');
    } catch (e) {
      throw Exception('Error deleting comment: $e');
    }
  }

  Future<void> reportComment(String commentId, {String? reason}) async {
    try {
      final payload = <String, dynamic>{};
      final trimmedReason = reason?.trim();
      if (trimmedReason != null && trimmedReason.isNotEmpty) {
        payload['reason'] = trimmedReason;
      }

      final response = await _apiClient.post(
        '/comment/comments/$commentId/report',
        data: payload.isEmpty ? null : payload,
      );

      if (response.statusCode != 200 && response.statusCode != 201) {
        throw Exception('Failed to report comment: ${response.statusCode}');
      }
    } on DioException catch (e) {
      throw Exception('Network error: ${e.message}');
    } catch (e) {
      throw Exception('Error reporting comment: $e');
    }
  }

  // Update an existing comment
  Future<Comment> updateComment({
    required String commentId,
    required String postId,
    String? content,
    String? parentCommentId,
    String? imageFileId,
    List<String>? mentionedUserIds,
  }) async {
    // Validate: at least one of content or imageFileId must be provided
    if ((content == null || content.isEmpty) && (imageFileId == null || imageFileId.isEmpty)) {
      throw Exception('Either content or imageFileId must be provided');
    }

    try {
      final data = <String, dynamic>{'postId': postId};

      if (content != null && content.isNotEmpty) {
        data['content'] = content;
      }
      if (parentCommentId != null && parentCommentId.isNotEmpty) {
        data['parentCommentId'] = parentCommentId;
      }
      if (imageFileId != null) {
        data['imageFileId'] = imageFileId;
      }
      if (mentionedUserIds != null) {
        data['mentionedUserIds'] = mentionedUserIds;
      }

      final response = await _apiClient.put('/comment/comments/update/$commentId', data: data);

      if (response.statusCode == 200) {
        return Comment.fromJson(response.data);
      } else {
        throw Exception('Failed to update comment: ${response.statusCode}');
      }
    } on DioException catch (e) {
      if (e.response != null) {}
      throw Exception('Network error: ${e.message}');
    } catch (e) {
      throw Exception('Error updating comment: $e');
    }
  }
}
