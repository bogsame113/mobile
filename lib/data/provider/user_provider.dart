import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:veryfyd/data/models/user_contact_information.dart';
import 'package:veryfyd/data/models/user_education_background.dart';
import 'package:veryfyd/data/models/user_profile.dart';
import 'package:veryfyd/data/models/user_workplace.dart';
import 'package:veryfyd/features/profile/repositories/profile_repository.dart';
import 'package:veryfyd/shared/image-picker/repositories/image_picker_repository.dart';
import 'package:veryfyd/shared/image/repositories/image_repository.dart';
import 'package:veryfyd/shared/image/bloc/image_bloc.dart';
import 'package:cached_network_image/cached_network_image.dart';
import '../models/user_full_profile.dart';

class UserProvider with ChangeNotifier {
  final ProfileRepository _profileRepository;

  UserProvider({ProfileRepository? profileRepository})
    : _profileRepository = profileRepository ?? ProfileRepository();

  UserFullProfile _user = UserFullProfile(
    profile: UserProfile(),
    workplaces: [],
    educationalBackgrounds: [],
    contactInformations: [],
  );

  UserFullProfile get user => _user;

  void setUser(UserFullProfile newUser) {
    _user = newUser;
    notifyListeners();
  }

  void updateFirstName(String name) {
    _user.firstName = name;
    notifyListeners();
  }

  void updateLastName(String name) {
    _user.lastName = name;
    notifyListeners();
  }

  Future<bool> updateUserProfile(UserProfile profile) async {
    final profileSnapshot = profile.copyWith();
    final updated = await _profileRepository.updateProfile(profileSnapshot);
    if (updated) {
      _user.profile = profileSnapshot;
      notifyListeners();
    }
    return updated;
  }

  Future<bool> updateNicknamePreference(bool useNickname) async {
    final userId = _user.id;
    final saved = await _profileRepository.updateNicknamePreference(
      useNickname,
    );
    if (!saved || _user.id != userId || _user.profile == null) return false;
    _user.profile = _user.profile!.copyWith(useNickname: useNickname);
    notifyListeners();
    return true;
  }

  Future<void> updateContactInformation(UserContactInformation contact) async {
    try {
      final updated = await ProfileRepository().updateContact(contact);
      if (updated) {
        _user.contactInformations[0] = contact;
        notifyListeners();
      }
    } catch (e) {
      // Ignore errors - non-critical provider state updates
    }
  }

  Future<void> updateEducation(UserEducationBackground education) async {
    try {
      final updatedEducation = await _profileRepository.updateEducation(
        education,
      );
      if (updatedEducation != null) {
        final index = _user.educationalBackgrounds.indexWhere(
          (e) =>
              (education.id != null && e.id == education.id) ||
              (updatedEducation.id != null && e.id == updatedEducation.id),
        );

        if (index != -1) {
          // Replace existing entry with same ID
          _user.educationalBackgrounds[index] = updatedEducation;
        } else {
          // If not found, add as new
          _user.educationalBackgrounds.add(updatedEducation);
        }

        notifyListeners();
      }
    } catch (e) {
      rethrow;
    }
  }

  Future<void> updateWorkplace(UserWorkplace workplace) async {
    try {
      final updatedWorkplace = await _profileRepository.updateWorkplace(
        workplace,
      );

      if (updatedWorkplace != null) {
        final index = _user.workplaces.indexWhere(
          (w) =>
              (workplace.id != null && w.id == workplace.id) ||
              (updatedWorkplace.id != null && w.id == updatedWorkplace.id),
        );

        if (index != -1) {
          // Replace existing entry with same ID
          _user.workplaces[index] = updatedWorkplace;
        } else {
          // If not found, add as new
          _user.workplaces.add(updatedWorkplace);
        }

        notifyListeners();
      }
    } catch (e) {
      rethrow;
    }
  }

  Future<void> updateUserProfilePicture(File image) async {
    try {
      // Store old file ID for cache clearing
      final oldFileId = _user.profile?.profilePic;

      // Upload new image
      final fileId = await ImagePickerRepository().uploadImage('user', image);
      if (fileId.isNotEmpty && _user.profile != null) {
        _user.profile?.profilePic = fileId;
      } else {
        _user.profile = UserProfile(profilePic: fileId);
      }

      // Update profile on server
      final updated = await ProfileRepository().updateProfile(_user.profile!);
      if (updated) {
        // Clear caches for both old and new file IDs
        await _clearUserImageCache(_user.id ?? '', oldFileId, fileId);

        // Notify listeners to trigger UI rebuild
        notifyListeners();
      }
    } catch (e) {
      // Ignore errors - non-critical provider state updates
    }
  }

  Future<void> _clearUserImageCache(
    String userId, [
    String? oldFileId,
    String? newFileId,
  ]) async {
    try {
      // Clear cache for old file ID
      if (oldFileId != null && oldFileId.isNotEmpty) {
        ImageRepository.clearUserCache(oldFileId);
        ImageBloc.clearCache('user:$oldFileId');
      }

      // Clear cache for new file ID (to avoid stale data)
      if (newFileId != null && newFileId.isNotEmpty) {
        ImageRepository.clearUserCache(newFileId);
        ImageBloc.clearCache('user:$newFileId');
      }

      // Clear cache using user ID as fallback
      ImageRepository.clearUserCache(userId);
      ImageBloc.clearCache('user:$userId');

      // Clear CachedNetworkImage cache as well
      try {
        await CachedNetworkImage.evictFromCache('');
      } catch (e) {
        // Ignore errors during cache update
      }
    } catch (e) {
      // Ignore errors - non-critical provider state updates
    }
  }

  Future<void> uploadUserImages(File image) async {
    try {
      final fileId = await ImagePickerRepository().uploadImage('images', image);
      if (fileId.isNotEmpty && _user.profile != null) {
        _user.profile?.profilePic = fileId;
      } else {
        _user.profile = UserProfile(profilePic: fileId);
      }
      final updated = await ProfileRepository().updateProfile(_user.profile!);
      if (updated) {
        notifyListeners();
      }
    } catch (e) {
      // Ignore errors - non-critical provider state updates
    }
  }
}
