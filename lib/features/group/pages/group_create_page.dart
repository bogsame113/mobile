import 'dart:io';
import 'package:veryfyd/core/constants/app_button_styles.dart';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:get_it/get_it.dart';
import 'package:veryfyd/core/api/api_client.dart';
import 'package:veryfyd/core/constants/colors.dart';
import 'package:veryfyd/features/auth/utils/auth_capability_helper.dart';
import 'package:veryfyd/features/connection/models/connection_list_model.dart';
import 'package:veryfyd/features/connection/services/connections_cache.dart';
import 'package:veryfyd/features/group/models/group_model.dart';
import 'package:veryfyd/features/group/repositories/group_repository.dart';
import 'package:veryfyd/shared/image-picker/repositories/image_picker_repository.dart';
import 'package:veryfyd/shared/image-picker/services/custom_media_picker_service.dart';
import 'package:veryfyd/shared/controllers/profanity_highlight_controller.dart';
import 'package:veryfyd/shared/widgets/circular_profile_picture.dart';

/// Returns a validation message when a community field contains profanity.
String? communityProfanityError(String text, String fieldName) {
  if (text.trim().isEmpty) return null;
  if (!ProfanityHighlightController.containsProfanity(text)) return null;
  return '$fieldName contains inappropriate words';
}

class GroupCreatePage extends StatefulWidget {
  const GroupCreatePage({super.key});

  @override
  State<GroupCreatePage> createState() => _GroupCreatePageState();
}

class _GroupCreatePageState extends State<GroupCreatePage> {
  final _formKey = GlobalKey<FormState>();
  final _nameFieldKey = GlobalKey<FormFieldState<String>>();
  final _descriptionFieldKey = GlobalKey<FormFieldState<String>>();
  final _nameController = ProfanityHighlightController();
  final _descriptionController = ProfanityHighlightController();
  final _tagController = ProfanityHighlightController();
  final GroupRepository _groupRepository = GroupRepository();
  final ApiClient _apiClient = GetIt.instance<ApiClient>();
  final TextEditingController _inviteSearchController = TextEditingController();
  final Set<String> _selectedInviteeUserIds = <String>{};
  File? _selectedCoverPhoto;
  double? _coverUploadProgress;
  final List<String> _tags = [];

  CommunityAccessType _accessType = CommunityAccessType.public;
  bool _isSubmitting = false;
  String? _tagError;
  bool _isLoadingConnections = false;
  bool _isPickingCoverPhoto = false;
  String? _connectionsErrorMessage;
  List<Connection> _connections = const <Connection>[];

  bool get _canCreateGroups => AuthCapabilityHelper.hasAccess(
    context,
    (capabilities) => capabilities.canCreateGroups,
  );

  bool get _canInviteUsers => AuthCapabilityHelper.hasAccess(
    context,
    (capabilities) => capabilities.canInviteOtherUsers,
  );

  @override
  void initState() {
    super.initState();
    if (_canInviteUsers) {
      _loadConnections();
    }
    _inviteSearchController.addListener(_handleInviteSearchChanged);
  }

  @override
  void dispose() {
    _nameController.dispose();
    _descriptionController.dispose();
    _tagController.dispose();
    _inviteSearchController
      ..removeListener(_handleInviteSearchChanged)
      ..dispose();
    super.dispose();
  }

  Future<void> _loadConnections() async {
    if (!_canInviteUsers) {
      return;
    }

    if (_isLoadingConnections) {
      return;
    }

    setState(() {
      _isLoadingConnections = true;
      _connectionsErrorMessage = null;
    });

    try {
      // The same first 100 as before, from the shared list.
      final all = await ConnectionsCache.instance.ensureLoaded();
      final seenUserIds = <String>{};
      final visibleConnections =
          all.take(100).where((connection) {
              final userId = connection.userId.trim();
              if (userId.isEmpty || connection.shouldBeHidden) {
                return false;
              }

              return seenUserIds.add(userId);
            }).toList()
            ..sort(
              (left, right) => left.fullName.trim().toLowerCase().compareTo(
                right.fullName.trim().toLowerCase(),
              ),
            );

      if (!mounted) {
        return;
      }

      setState(() {
        _connections = visibleConnections;
        _isLoadingConnections = false;
      });
    } catch (error) {
      if (!mounted) {
        return;
      }

      setState(() {
        _connectionsErrorMessage = 'Unable to load your connections right now.';
        _isLoadingConnections = false;
      });
    }
  }

  void _handleInviteSearchChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  List<Connection> get _filteredConnections {
    final query = _inviteSearchController.text.trim().toLowerCase();
    if (query.isEmpty) {
      return _connections;
    }

    return _connections.where((connection) {
      final fullName = connection.fullName.trim().toLowerCase();
      final userName = connection.userName.trim().toLowerCase();
      final email = connection.email.trim().toLowerCase();

      return fullName.contains(query) ||
          userName.contains(query) ||
          email.contains(query);
    }).toList();
  }

  List<Connection> get _selectedConnections {
    if (_selectedInviteeUserIds.isEmpty) {
      return const <Connection>[];
    }

    return _connections
        .where(
          (connection) => _selectedInviteeUserIds.contains(connection.userId),
        )
        .toList();
  }

  void _toggleInviteSelection(String userId) {
    if (!_canInviteUsers) {
      return;
    }

    setState(() {
      if (!_selectedInviteeUserIds.add(userId)) {
        _selectedInviteeUserIds.remove(userId);
      }
    });
  }

  Future<void> _pickCoverPhoto() async {
    if (_isSubmitting || _isPickingCoverPhoto) {
      return;
    }

    setState(() {
      _isPickingCoverPhoto = true;
    });

    try {
      final image = await CustomMediaPickerService.pickSingleImage(context);
      if (!mounted || image == null) {
        return;
      }

      setState(() {
        _selectedCoverPhoto = image;
        _coverUploadProgress = null;
      });
    } finally {
      if (mounted) {
        setState(() {
          _isPickingCoverPhoto = false;
        });
      }
    }
  }

  void _removeCoverPhoto() {
    if (_isSubmitting) {
      return;
    }

    setState(() {
      _selectedCoverPhoto = null;
      _coverUploadProgress = null;
    });
  }

  String _formatCreateCommunityError(Object error) {
    if (error is DioException) {
      final responseData = error.response?.data;
      final statusCode = error.response?.statusCode;
      String? message;

      if (responseData is Map<String, dynamic>) {
        message =
            responseData['message']?.toString() ??
            responseData['detail']?.toString() ??
            responseData['error']?.toString();
      } else if (responseData is String && responseData.trim().isNotEmpty) {
        message = responseData.trim();
      }

      final prefix =
          statusCode == null
              ? 'Unable to upload the community cover photo.'
              : 'Unable to upload the community cover photo. Status: $statusCode.';

      return message == null || message.trim().isEmpty
          ? prefix
          : '$prefix $message';
    }

    if (error is GroupRepositoryException) {
      return error.message;
    }

    return error.toString();
  }

  Future<void> _submit() async {
    if (_isSubmitting) {
      return;
    }

    if (!_canCreateGroups) {
      AuthCapabilityHelper.showLevelRestrictionDialog(
        context,
        message: 'Your account does not currently allow creating communities.',
      );
      return;
    }

    if (!_formKey.currentState!.validate()) {
      // Scroll to first invalid field
      WidgetsBinding.instance.addPostFrameCallback((_) {
        GlobalKey<FormFieldState<String>>? target;
        if (_nameFieldKey.currentState?.hasError == true) {
          target = _nameFieldKey;
        } else if (_descriptionFieldKey.currentState?.hasError == true) {
          target = _descriptionFieldKey;
        }
        final ctx = target?.currentContext;
        if (ctx != null) {
          Scrollable.ensureVisible(
            ctx,
            duration: const Duration(milliseconds: 300),
            curve: Curves.easeInOut,
          );
        }
      });
      return;
    }

    setState(() {
      _isSubmitting = true;
    });

    try {
      String? coverPhotoUrl;
      final selectedCoverPhoto = _selectedCoverPhoto;
      if (selectedCoverPhoto != null) {
        coverPhotoUrl = await ImagePickerRepository().uploadImage(
          'user',
          selectedCoverPhoto,
          onProgress: (progress) {
            if (mounted) {
              setState(() {
                _coverUploadProgress = progress;
              });
            }
          },
        );
      }

      final group = await createCommunityWithBestEffortConversation(
        createCommunity:
            () => _groupRepository.createGroup(
              name: _nameController.text,
              description: _descriptionController.text,
              coverPhotoUrl: coverPhotoUrl,
              accessType: _accessType,
              tags: List.unmodifiable(_tags),
              inviteeUserIds: _selectedInviteeUserIds.toList(growable: false),
            ),
        provisionConversation: (createdGroup) async {
          await _groupRepository.createGroupConversation(
            participants: [],
            type: 'group',
            title: _nameController.text,
            groupId: createdGroup.id,
          );
        },
      );

      if (!mounted) {
        return;
      }

      Navigator.of(context).pop<Group>(group);
    } catch (error) {
      if (!mounted) {
        return;
      }

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(_formatCreateCommunityError(error)),
          backgroundColor: AppColors.errorColor(context),
        ),
      );
    } finally {
      if (mounted) {
        setState(() {
          _isSubmitting = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.getBackground(context),
      appBar: AppBar(centerTitle: true, title: const Text('Create Community')),
      body: SafeArea(
        child: Form(
          key: _formKey,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 18, 16, 24),
            children: [
              Text(
                'Build a space for your community, team, or shared interest.',
                style: TextStyle(
                  fontSize: 15,
                  height: 1.45,
                  color: AppColors.getTextSecondary(context),
                ),
              ),
              const SizedBox(height: 20),
              _buildInputLabel(context, 'Community name'),
              const SizedBox(height: 8),
              TextFormField(
                key: _nameFieldKey,
                controller: _nameController,
                textInputAction: TextInputAction.next,
                maxLength: 200,
                decoration: _inputDecoration(
                  context,
                  'Enter a clear community name',
                ),
                validator: (value) {
                  if (value == null || value.trim().isEmpty) {
                    return 'Community name is required.';
                  }
                  final trimmed = value.trim();
                  if (trimmed.length < 3) {
                    return 'Community name must be at least 3 characters.';
                  }
                  final profanityError = communityProfanityError(trimmed, 'Community name');
                  if (profanityError != null) return profanityError;
                  return null;
                },
              ),
              const SizedBox(height: 12),
              _buildInputLabel(context, 'Description'),
              const SizedBox(height: 8),
              TextFormField(
                key: _descriptionFieldKey,
                controller: _descriptionController,
                minLines: 4,
                maxLines: 6,
                maxLength: 1000,
                decoration: _inputDecoration(
                  context,
                  'Tell people what this community is for and what they can share here.',
                ),
                validator: (value) {
                  if (value == null || value.trim().isEmpty) return null;
                  return communityProfanityError(value.trim(), 'Description');
                },
              ),
              const SizedBox(height: 12),
              _buildTagsSection(context),
              const SizedBox(height: 12),
              _buildCoverPhotoSection(context),
              const SizedBox(height: 12),
              if (_canInviteUsers) ...[
                _buildInviteSection(context),
                const SizedBox(height: 12),
              ],
              _buildAccessTypeSelector(context),
              const SizedBox(height: 28),
              FilledButton(
                onPressed: _isSubmitting ? null : _submit,
                style: AppButtonStyles.primary(context).merge(
                  FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                ),
                child: Text(
                  _isSubmitting ? 'Creating...' : 'Create Community',
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildInputLabel(BuildContext context, String label) {
    return Text(
      label,
      style: TextStyle(
        fontSize: 14,
        fontWeight: FontWeight.w700,
        color: AppColors.getTextPrimary(context),
      ),
    );
  }

  Widget _buildAccessTypeSelector(BuildContext context) {
    const options = [
      (
        type: CommunityAccessType.public,
        icon: Icons.public,
        label: 'Public',
        description: 'Anyone on Veryfyd can discover and join.',
      ),
      (
        type: CommunityAccessType.private,
        icon: Icons.lock_outline,
        label: 'Private',
        description: 'Visible in search but requires approval.',
      ),
      (
        type: CommunityAccessType.inviteOnly,
        icon: Icons.visibility_off_outlined,
        label: 'Invite-Only',
        description: 'Hidden from search. Join via invitation only.',
      ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildInputLabel(context, 'Visibility'),
        const SizedBox(height: 8),
        ...options.map((opt) {
          final isSelected = _accessType == opt.type;
          return GestureDetector(
            onTap: _isSubmitting
                ? null
                : () => setState(() => _accessType = opt.type),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: isSelected
                    ? AppColors.getPrimary(context).withValues(alpha: 0.08)
                    : AppColors.getCardSurface(context),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: isSelected
                      ? AppColors.getPrimary(context)
                      : AppColors.getDivider(context).withValues(alpha: 0.85),
                  width: isSelected ? 1.5 : 1,
                ),
              ),
              child: Row(
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: isSelected
                          ? AppColors.getPrimary(context).withValues(alpha: 0.15)
                          : AppColors.getSurface(context),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(
                      opt.icon,
                      size: 20,
                      color: isSelected
                          ? AppColors.getPrimary(context)
                          : AppColors.getTextSecondary(context),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          opt.label,
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: isSelected
                                ? AppColors.getPrimary(context)
                                : AppColors.getTextPrimary(context),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          opt.description,
                          style: TextStyle(
                            fontSize: 12,
                            height: 1.3,
                            color: AppColors.getTextSecondary(context),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (isSelected)
                    Icon(
                      Icons.check_circle_rounded,
                      color: AppColors.getPrimary(context),
                      size: 20,
                    ),
                ],
              ),
            ),
          );
        }),
      ],
    );
  }

  void _addTag(String raw) {
    final tag = raw.trim().replaceAll(RegExp(r'\s+'), '').toLowerCase().replaceAll(RegExp(r'^#+'), '');
    if (tag.isEmpty || _tags.contains(tag) || _tags.length >= 10) return;
    final profanityError = communityProfanityError(tag, 'Tag');
    if (profanityError != null) {
      setState(() => _tagError = profanityError);
      return;
    }
    setState(() => _tagError = null);
    setState(() => _tags.add(tag));
    _tagController.clear();
  }

  Widget _buildTagsSection(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildInputLabel(context, 'Tags'),
        const SizedBox(height: 4),
        Text(
          'Add tags to help people discover your community (up to 10).',
          style: TextStyle(fontSize: 12, color: AppColors.getTextSecondary(context)),
        ),
        const SizedBox(height: 8),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: TextField(
                controller: _tagController,
                onSubmitted: _addTag,
                onChanged: (_) {
                  if (_tagError != null) setState(() => _tagError = null);
                },
                textInputAction: TextInputAction.done,
                decoration: _inputDecoration(context, '#tagname').copyWith(
                  prefixText: '# ',
                  prefixStyle: TextStyle(
                    color: AppColors.getPrimary(context),
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            FilledButton(
              onPressed: () => _addTag(_tagController.text),
              style: AppButtonStyles.primary(context).merge(
                FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 14,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
              child: const Text('Add'),
            ),
          ],
        ),
        if (_tagError != null)
          Padding(
            padding: const EdgeInsets.only(top: 6, left: 12),
            child: Text(
              _tagError!,
              style: TextStyle(
                fontSize: 12,
                color: AppColors.errorColor(context),
              ),
            ),
          ),
        if (_tags.isNotEmpty) ...[
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: _tags.map((tag) => InputChip(
              label: Text('#$tag'),
              labelStyle: TextStyle(
                fontSize: 13,
                color: AppColors.getPrimary(context),
                fontWeight: FontWeight.w600,
              ),
              backgroundColor: AppColors.getPrimary(context).withValues(alpha: 0.1),
              side: BorderSide(color: AppColors.getPrimary(context).withValues(alpha: 0.3)),
              deleteIconColor: AppColors.getPrimary(context),
              onDeleted: () => setState(() => _tags.remove(tag)),
            )).toList(),
          ),
        ],
      ],
    );
  }

  Widget _buildCoverPhotoSection(BuildContext context) {
    final selectedCoverPhoto = _selectedCoverPhoto;
    final hasCoverPhoto = selectedCoverPhoto != null;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.getCardSurface(context),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: AppColors.getDivider(context).withValues(alpha: 0.85),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: AppColors.getPrimary(context).withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(
                  Icons.image_outlined,
                  color: AppColors.getPrimary(context),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Cover photo',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: AppColors.getTextPrimary(context),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Add a banner image for the community page.',
                      style: TextStyle(
                        height: 1.35,
                        color: AppColors.getTextSecondary(context),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: AspectRatio(
              aspectRatio: 16 / 9,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (hasCoverPhoto)
                    Image.file(selectedCoverPhoto, fit: BoxFit.cover)
                  else
                    Container(
                      color: AppColors.getSurface(context),
                      child: Center(
                        child: Icon(
                          Icons.add_photo_alternate_outlined,
                          size: 40,
                          color: AppColors.getTextHint(context),
                        ),
                      ),
                    ),
                  if (_coverUploadProgress != null &&
                      _coverUploadProgress! > 0 &&
                      _coverUploadProgress! < 1)
                    Align(
                      alignment: Alignment.bottomCenter,
                      child: LinearProgressIndicator(
                        value: _coverUploadProgress,
                        color: AppColors.getPrimary(context),
                        backgroundColor: Colors.black.withValues(alpha: 0.2),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed:
                      _isSubmitting || _isPickingCoverPhoto
                          ? null
                          : _pickCoverPhoto,
                  icon:
                      _isPickingCoverPhoto
                          ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                          : Icon(
                            hasCoverPhoto
                                ? Icons.swap_horiz_rounded
                                : Icons.upload_rounded,
                          ),
                  label: Text(hasCoverPhoto ? 'Change cover' : 'Add cover'),
                ),
              ),
              if (hasCoverPhoto) ...[
                const SizedBox(width: 10),
                IconButton.filledTonal(
                  onPressed: _isSubmitting ? null : _removeCoverPhoto,
                  icon: const Icon(Icons.delete_outline_rounded),
                  tooltip: 'Remove cover',
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildInviteSection(BuildContext context) {
    final filteredConnections = _filteredConnections;
    final selectedConnections = _selectedConnections;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.getCardSurface(context),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: AppColors.getDivider(context).withValues(alpha: 0.85),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: AppColors.getPrimary(context).withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(
                  Icons.person_add_alt_1_outlined,
                  color: AppColors.getPrimary(context),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Invite connected users',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: AppColors.getTextPrimary(context),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      _accessType == CommunityAccessType.public
                          ? 'Optionally invite people from your network to join right away.'
                          : 'Choose people from your network who should be invited into this community.',
                      style: TextStyle(
                        height: 1.35,
                        color: AppColors.getTextSecondary(context),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _inviteSearchController,
            enabled: !_isLoadingConnections && _connectionsErrorMessage == null,
            textInputAction: TextInputAction.search,
            decoration: _inputDecoration(
              context,
              'Search your connections',
            ).copyWith(prefixIcon: const Icon(Icons.search_rounded)),
          ),
          if (selectedConnections.isNotEmpty) ...[
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final connection in selectedConnections)
                  InputChip(
                    label: Text(
                      connection.fullName.trim().isEmpty
                          ? connection.email
                          : connection.fullName.trim(),
                    ),
                    onDeleted:
                        _isSubmitting
                            ? null
                            : () => _toggleInviteSelection(connection.userId),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 14),
          if (_isLoadingConnections)
            Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: CircularProgressIndicator(
                  color: AppColors.getPrimary(context),
                ),
              ),
            )
          else if (_connectionsErrorMessage != null)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppColors.errorColor(context).withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _connectionsErrorMessage!,
                    style: TextStyle(
                      color: AppColors.getTextPrimary(context),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: OutlinedButton.icon(
                      onPressed: _loadConnections,
                      icon: const Icon(Icons.refresh_rounded),
                      label: const Text('Retry'),
                    ),
                  ),
                ],
              ),
            )
          else if (_connections.isEmpty)
            Text(
              'You do not have any available connections to invite yet.',
              style: TextStyle(color: AppColors.getTextSecondary(context)),
            )
          else if (filteredConnections.isEmpty)
            Text(
              'No connections matched your search.',
              style: TextStyle(color: AppColors.getTextSecondary(context)),
            )
          else
            Container(
              constraints: const BoxConstraints(maxHeight: 280),
              decoration: BoxDecoration(
                color: AppColors.getSurface(context),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppColors.getDivider(context)),
              ),
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: filteredConnections.length,
                separatorBuilder:
                    (_, __) => Divider(
                      height: 1,
                      color: AppColors.getDivider(context),
                    ),
                itemBuilder: (context, index) {
                  final connection = filteredConnections[index];
                  final isSelected = _selectedInviteeUserIds.contains(
                    connection.userId,
                  );
                  final title =
                      connection.fullName.trim().isEmpty
                          ? connection.email
                          : connection.fullName.trim();
                  final userName = connection.userName.trim();
                  final subtitle =
                      userName.isNotEmpty
                          ? userName.startsWith('@')
                              ? userName
                              : '@$userName'
                          : connection.email;

                  return ListTile(
                    enabled: !_isSubmitting,
                    onTap:
                        _isSubmitting
                            ? null
                            : () => _toggleInviteSelection(connection.userId),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 4,
                    ),
                    leading: CircularProfilePicture(
                      imageUrl: connection.profilePic,
                      radius: 20,
                      backgroundColor: AppColors.getCardSurface(context),
                      iconColor: AppColors.getTextSecondary(context),
                      useAppImage: true,
                      containerName: 'user',
                    ),
                    title: Text(
                      title,
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        color: AppColors.getTextPrimary(context),
                      ),
                    ),
                    subtitle: Text(
                      subtitle,
                      style: TextStyle(
                        color: AppColors.getTextSecondary(context),
                      ),
                    ),
                    trailing: Checkbox(
                      value: isSelected,
                      activeColor: AppColors.getPrimary(context),
                      onChanged:
                          _isSubmitting
                              ? null
                              : (_) =>
                                  _toggleInviteSelection(connection.userId),
                    ),
                  );
                },
              ),
            ),
          if (_selectedInviteeUserIds.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              '${_selectedInviteeUserIds.length} ${_selectedInviteeUserIds.length == 1 ? 'person' : 'people'} selected',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: AppColors.getPrimary(context),
              ),
            ),
          ],
        ],
      ),
    );
  }

  InputDecoration _inputDecoration(BuildContext context, String hintText) {
    return InputDecoration(
      hintText: hintText,
      filled: true,
      fillColor: AppColors.getCardSurface(context),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: AppColors.getDivider(context)),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: AppColors.getDivider(context)),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(
          color: AppColors.getPrimary(context),
          width: 1.4,
        ),
      ),
    );
  }
}

@visibleForTesting
Future<T> createCommunityWithBestEffortConversation<T>({
  required Future<T> Function() createCommunity,
  required Future<void> Function(T community) provisionConversation,
}) async {
  final community = await createCommunity();
  try {
    await provisionConversation(community);
  } on GroupRepositoryException {
    // The community already exists. Conversation provisioning is secondary and
    // must not turn a successful community creation into a visible error.
  }
  return community;
}
