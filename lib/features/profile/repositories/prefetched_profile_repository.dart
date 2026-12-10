import 'package:veryfyd/data/models/user_full_profile.dart';
import 'package:veryfyd/features/profile/repositories/profile_repository.dart';

/// A [ProfileRepository] that answers the first [getUserById] for [userId]
/// with a profile the caller has just read, so opening the page does not ask
/// `search-user-by-id` for the same user twice. Later reads (refresh) go to
/// the server as usual.
class PrefetchedProfileRepository extends ProfileRepository {
  PrefetchedProfileRepository({
    required this.userId,
    required UserFullProfile profile,
    super.apiClient,
    super.imageRepository,
  }) : _profile = profile;

  final String userId;
  UserFullProfile? _profile;

  @override
  Future<UserFullProfile?> getUserById(String userId) async {
    final profile = _profile;
    if (profile != null && userId.trim().toLowerCase() == this.userId) {
      _profile = null;
      return profile;
    }
    return super.getUserById(userId);
  }
}
