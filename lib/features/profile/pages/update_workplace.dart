// imports
import 'dart:io';
import 'package:veryfyd/core/constants/app_button_styles.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:veryfyd/core/constants/colors.dart';
import 'package:veryfyd/data/models/user_workplace.dart';
import 'package:path/path.dart' as path;
import 'package:veryfyd/data/provider/user_provider.dart';
import 'package:veryfyd/shared/image-picker/repositories/image_picker_repository.dart';
import 'package:veryfyd/shared/image-picker/services/custom_media_picker_service.dart';
import 'package:veryfyd/shared/image/repositories/image_repository.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:veryfyd/core/utils/image_cache_key.dart';

class UpdateWorkplacePage extends StatefulWidget {
  final UserWorkplace? workplace;

  const UpdateWorkplacePage({super.key, this.workplace});

  @override
  State<UpdateWorkplacePage> createState() => _UpdateWorkplacePageState();
}

class _UpdateWorkplacePageState extends State<UpdateWorkplacePage> {
  final _formKey = GlobalKey<FormState>();
  final _positionController = TextEditingController();
  final _companyController = TextEditingController();
  final _locationController = TextEditingController();
  final _descriptionController = TextEditingController();

  bool _ended = false;
  DateTime? _startDate;
  DateTime? _endDate;

  File? _selectedLogoFile;
  String? _existingLogoUrl;
  bool _isLoading = false;

  @override
  void initState() {
    super.initState();
    final w = widget.workplace;

    if (w != null) {
      _positionController.text = w.position ?? '';
      _companyController.text = w.companyName ?? '';
      _locationController.text = w.location ?? '';
      _descriptionController.text = w.description ?? '';
      _ended = w.isEnded ?? false;
      _existingLogoUrl = w.companyLogo;

      if (w.timeFrom != null) {
        _startDate = DateTime.tryParse(w.timeFrom!);
      }
      if (w.timeTo != null) {
        _endDate = DateTime.tryParse(w.timeTo!);
      }
    }
  }

  Future<void> _pickDate(BuildContext context, bool isStartDate) async {
    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: DateTime.now(),
      firstDate: DateTime(1950),
      lastDate: DateTime.now().add(const Duration(days: 365 * 10)),
    );
    if (picked != null) {
      setState(() {
        if (isStartDate) {
          _startDate = picked;
        } else {
          _endDate = picked;
        }
      });
    }
  }

  String _formatDate(DateTime? date) {
    return date != null ? DateFormat('MM/dd/yyyy').format(date) : '';
  }

  Future<void> _pickLogoImage() async {
    final pickedFile = await CustomMediaPickerService.pickSingleImage(context);
    if (pickedFile != null) {
      setState(() {
        _selectedLogoFile = pickedFile;
        _existingLogoUrl = null;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.getSurface(context),
      appBar: AppBar(
        title: Text(
          widget.workplace != null ? 'Edit Workplace' : 'Add Workplace',
          // style removed - let theme handle it
        ),
        centerTitle: true,
        // backgroundColor removed - let theme handle it automatically
        leading: IconButton(
          icon: const Icon(Icons.close), // color removed - let theme handle it
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Form(
          key: _formKey,
          child: ListView(
            children: [
              const Text(
                'Workplace',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 5),
              Text(
                'Provide your workplace to complete your profile',
                style: TextStyle(color: AppColors.getTextSecondary(context)),
              ),
              const SizedBox(height: 20),

              _buildTextField(
                'Position',
                'Ex. Retail Sales Manager',
                controller: _positionController,
                isRequired: true,
              ),
              _buildTextField(
                'Company',
                'Ex. Google',
                controller: _companyController,
                isRequired: true,
              ),
              _buildUploadLogoField(),
              _buildTextField(
                'Location (optional)',
                'Ex. Quezon City',
                controller: _locationController,
                isRequired: false,
              ),
              _buildTextField(
                'Description (optional)',
                'Write something ...',
                controller: _descriptionController,
                maxLines: 3,
                isRequired: false,
              ),

              const Text(
                'Time Period (From-To)',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              Row(
                children: [
                  Expanded(
                    child: _buildDateField(
                      'mm / dd / yyyy',
                      _formatDate(_startDate),
                      () => _pickDate(context, true),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _buildDateField(
                      'mm / dd / yyyy',
                      _formatDate(_endDate),
                      () => _pickDate(context, false),
                    ),
                  ),
                ],
              ),

              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Ended'),
                value: _ended,
                activeColor: AppColors.getPrimary(context),
                onChanged: (value) => setState(() => _ended = value ?? false),
              ),
              const SizedBox(height: 20),
              _buildButton(
                'Cancel',
                AppColors.getBackground(context),
                AppColors.getTextPrimary(context),
                () => Navigator.pop(context),
              ),
              const SizedBox(height: 10),
              _buildButton(
                'Save',
                AppColors.getPrimary(context),
                AppButtonStyles.foreground,
                _isLoading ? () {} : _handleSave,
                isLoading: _isLoading,
              ),
              const SizedBox(height: 50),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTextField(
    String label,
    String hint, {
    int maxLines = 1,
    bool readOnly = false,
    String? suffixText,
    bool isRequired = true,
    TextEditingController? controller,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(fontWeight: FontWeight.bold)),
        const SizedBox(height: 4),
        TextFormField(
          controller: controller,
          readOnly: readOnly,
          maxLines: maxLines,
          validator:
              isRequired
                  ? (value) {
                    if (value == null || value.trim().isEmpty) {
                      return '$label is required';
                    }
                    return null;
                  }
                  : null,
          decoration: InputDecoration(
            hintText: hint,
            hintStyle: TextStyle(color: AppColors.getTextHint(context)),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 12,
              vertical: 12,
            ),
          ),
        ),
        if (suffixText != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              suffixText,
              style: TextStyle(
                fontSize: 12,
                color: AppColors.getTextSecondary(context),
              ),
            ),
          ),
        const SizedBox(height: 16),
      ],
    );
  }

  Widget _buildDateField(String label, String value, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: AbsorbPointer(
        child: TextFormField(
          controller: TextEditingController(text: value),
          decoration: InputDecoration(
            hintText: label,
            hintStyle: TextStyle(color: AppColors.getTextHint(context)),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 12,
              vertical: 12,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildUploadLogoField() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Upload Logo (optional)',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 4),
        GestureDetector(
          onTap: _pickLogoImage,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
            decoration: BoxDecoration(
              border: Border.all(color: AppColors.getDivider(context)),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              children: [
                Icon(Icons.upload, color: AppColors.getTextHint(context)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _selectedLogoFile != null
                        ? path.basename(_selectedLogoFile!.path)
                        : 'Upload Logo',
                    style: TextStyle(
                      color: AppColors.getTextSecondary(context),
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          'Upload a logo (max. 1MB recommended).',
          style: TextStyle(
            fontSize: 12,
            color: AppColors.getTextSecondary(context),
          ),
        ),
        const SizedBox(height: 12),

        // Logo Preview — only if there's a file or existing logo URL
        if (_selectedLogoFile != null)
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Image.file(
              _selectedLogoFile!,
              width: 120,
              height: 120,
              fit: BoxFit.cover,
            ),
          )
        else if (_existingLogoUrl != null && _existingLogoUrl!.isNotEmpty)
          FutureBuilder(
            future: ImageRepository().getImageFileUrl(
              'user',
              _existingLogoUrl!,
              width: ImageRepository.thumbnailImageWidth,
            ),
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const SizedBox(
                  width: 40,
                  height: 40,
                  child: CircularProgressIndicator(),
                );
              }

              final imageUrl = snapshot.data?.imageUrl;
              if (imageUrl == null || snapshot.hasError) {
                return Image.asset(
                  'assets/images/no-work-logo.png',
                  width: 120,
                  height: 120,
                  fit: BoxFit.cover,
                );
              }

              return ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: CachedNetworkImage(
                  imageUrl: imageUrl,
                  cacheKey: stableImageCacheKey(imageUrl),
                  width: 120,
                  height: 120,
                  fit: BoxFit.cover,
                  errorWidget: (_, __, ___) => const SizedBox(width: 120, height: 120),
                ),
              );
            },
          )
        else
          const SizedBox.shrink(),

        const SizedBox(height: 16),
      ],
    );
  }

  Widget _buildButton(
    String text,
    Color bgColor,
    Color textColor,
    VoidCallback onPressed, {
    bool isLoading = false,
  }) {
    return SizedBox(
      width: double.infinity,
      height: 48,
      child: ElevatedButton(
        onPressed: isLoading ? null : onPressed,
        style: (bgColor == AppColors.getPrimary(context)
                ? AppButtonStyles.primary(context)
                : const ButtonStyle())
            .merge(
              ElevatedButton.styleFrom(
                backgroundColor:
                    isLoading ? AppColors.getTextHint(context) : bgColor,
                foregroundColor: textColor,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
        child:
            isLoading
                ? const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    valueColor: AlwaysStoppedAnimation<Color>(
                      AppButtonStyles.disabledForeground,
                    ),
                  ),
                )
                : Text(text, style: const TextStyle(fontSize: 16)),
      ),
    );
  }

  void _handleSave() async {
    if (!_formKey.currentState!.validate()) {
      return;
    }

    if (_startDate == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Please select a start date',
            style: TextStyle(color: AppColors.snackBarTextOnYellow),
          ),
          backgroundColor: AppColors.primary,
        ),
      );
      return;
    }

    setState(() {
      _isLoading = true;
    });

    final userProvider = Provider.of<UserProvider>(context, listen: false);

    try {
      String? companyLogo = widget.workplace?.companyLogo;

      if (_selectedLogoFile != null) {
        companyLogo = await ImagePickerRepository().uploadImage(
          'user',
          _selectedLogoFile!,
        );
      }

      final workplace = UserWorkplace(
        id: widget.workplace?.id,
        position: _positionController.text.trim(),
        companyName: _companyController.text.trim(),
        companyLogo: companyLogo,
        location:
            _locationController.text.trim().isEmpty
                ? null
                : _locationController.text.trim(),
        description:
            _descriptionController.text.trim().isEmpty
                ? null
                : _descriptionController.text.trim(),
        timeFrom: _startDate?.toIso8601String(),
        timeTo: _ended && _endDate != null ? _endDate?.toIso8601String() : null,
        isEnded: _ended,
      );

      await userProvider.updateWorkplace(workplace);

      if (mounted) {
        Navigator.pop(context, true);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Failed to save workplace: $e')));
      }
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }
}
