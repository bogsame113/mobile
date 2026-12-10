import 'dart:io';
import 'package:veryfyd/core/constants/app_button_styles.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:veryfyd/core/constants/colors.dart';
import 'package:veryfyd/data/models/user_education_background.dart';
import 'package:veryfyd/data/provider/user_provider.dart';
import 'package:veryfyd/shared/image-picker/repositories/image_picker_repository.dart';
import 'package:veryfyd/shared/image-picker/services/custom_media_picker_service.dart';
import 'package:veryfyd/shared/image/repositories/image_repository.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:veryfyd/core/utils/image_cache_key.dart';

class UpdateEducationPage extends StatefulWidget {
  final UserEducationBackground? existingEducation;

  const UpdateEducationPage({super.key, this.existingEducation});

  @override
  State<UpdateEducationPage> createState() => _UpdateEducationPageState();
}

class _UpdateEducationPageState extends State<UpdateEducationPage> {
  final _formKey = GlobalKey<FormState>();
  final TextEditingController _degreeController = TextEditingController();
  final TextEditingController _schoolController = TextEditingController();
  final TextEditingController _locationController = TextEditingController();
  final TextEditingController _descriptionController = TextEditingController();

  bool _graduated = false;
  DateTime? _startDate;
  DateTime? _endDate;
  File? _logoImage;
  String? _existingLogoUrl;

  @override
  void initState() {
    super.initState();
    final edu = widget.existingEducation;
    if (edu != null) {
      _degreeController.text = edu.degree;
      _schoolController.text = edu.schoolName;
      _locationController.text = edu.location ?? '';
      _descriptionController.text = edu.description ?? '';
      _graduated = edu.isGraduated;
      _startDate = DateTime.tryParse(edu.timeFrom);
      _endDate = DateTime.tryParse(edu.timeTo);

      if (edu.schoolLogo != null && edu.schoolLogo!.isNotEmpty) {
        ImageRepository()
            .getImageFileUrl(
              'user',
              edu.schoolLogo!,
              width: ImageRepository.thumbnailImageWidth,
            )
            .then((imageModel) {
              setState(() {
                _existingLogoUrl = imageModel.imageUrl;
              });
            })
            .catchError((_) {});
      }
    }
  }

  @override
  void dispose() {
    _degreeController.dispose();
    _schoolController.dispose();
    _locationController.dispose();
    _descriptionController.dispose();
    super.dispose();
  }

  Future<void> _pickDate(BuildContext context, bool isStartDate) async {
    final picked = await showDatePicker(
      context: context,
      initialDate: DateTime.now(),
      firstDate: DateTime(1950),
      lastDate: DateTime.now().add(const Duration(days: 365 * 10)),
    );
    if (picked != null) {
      setState(() {
        isStartDate ? _startDate = picked : _endDate = picked;
      });
    }
  }

  Future<void> _pickLogo() async {
    final pickedFile = await CustomMediaPickerService.pickSingleImage(context);
    if (pickedFile != null) {
      setState(() {
        _logoImage = pickedFile;
        _existingLogoUrl = null; // Clear the previous URL if user selects new
      });
    }
  }

  String _formatDate(DateTime? date) =>
      date != null ? DateFormat('MM/dd/yyyy').format(date) : '';

  void _saveEducation() async {
    final userProvider = Provider.of<UserProvider>(context, listen: false);

    try {
      String? schoolLogo = widget.existingEducation?.schoolLogo;
      if (_logoImage != null) {
        schoolLogo = await ImagePickerRepository().uploadImage(
          'user',
          _logoImage!,
        );
      }

      final education = UserEducationBackground(
        id: widget.existingEducation?.id,
        degree: _degreeController.text,
        schoolName: _schoolController.text,
        schoolLogo: schoolLogo,
        location: _locationController.text,
        description: _descriptionController.text,
        timeFrom: _startDate?.toIso8601String() ?? '',
        timeTo: _endDate?.toIso8601String() ?? '',
        isGraduated: _graduated,
      );

      await userProvider.updateEducation(education);

      if (!mounted) return;

      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Education updated successfully!',
            style: TextStyle(color: AppColors.snackBarTextOnYellow),
          ),
          backgroundColor: AppColors.primary,
        ),
      );
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Failed to save education: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.existingEducation != null
              ? 'Edit Educational Background'
              : 'Add Educational Background',
          // style removed - let theme handle it
        ),
        centerTitle: true,
        // backgroundColor removed - let theme handle it automatically
        leading: IconButton(
          icon: const Icon(Icons.close), // color removed - let theme handle it
          onPressed: () => Navigator.pop(context),
        ),
      ),
      backgroundColor: AppColors.getSurface(context),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Form(
          key: _formKey,
          child: ListView(
            children: [
              const Text(
                'Educational Background',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 5),
              Text(
                'Provide your educational background to complete your profile',
                style: TextStyle(color: AppColors.getTextSecondary(context)),
              ),
              const SizedBox(height: 20),
              _buildTextField(
                'Degree',
                "Ex. Bachelor's Degree in BSIT",
                controller: _degreeController,
                isRequired: true,
              ),
              _buildTextField(
                'School',
                'Ex. Ateneo De Manila University',
                controller: _schoolController,
                isRequired: true,
              ),
              _buildLogoUploader(),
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
                title: const Text('Graduated'),
                value: _graduated,
                activeColor: AppColors.getPrimary(context),
                onChanged:
                    (value) => setState(() => _graduated = value ?? false),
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
                () {
                  if (_formKey.currentState!.validate()) {
                    if (_startDate == null || _endDate == null) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('Start and End dates are required'),
                        ),
                      );
                      return;
                    }
                    _saveEducation();
                  }
                },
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

  Widget _buildButton(
    String text,
    Color bgColor,
    Color textColor,
    VoidCallback onPressed,
  ) {
    return SizedBox(
      width: double.infinity,
      height: 48,
      child: ElevatedButton(
        onPressed: onPressed,
        style: (bgColor == AppColors.getPrimary(context)
                ? AppButtonStyles.primary(context)
                : const ButtonStyle())
            .merge(
              ElevatedButton.styleFrom(
                backgroundColor: bgColor,
                foregroundColor: textColor,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
        child: Text(text, style: const TextStyle(fontSize: 16)),
      ),
    );
  }

  Widget _buildLogoUploader() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Upload Logo (optional)',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 4),
        GestureDetector(
          onTap: _pickLogo,
          child: Container(
            padding: const EdgeInsets.all(12),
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
                    _logoImage?.path.split('/').last ?? 'Upload Logo',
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
        const SizedBox(height: 8),
        if (_logoImage != null)
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Image.file(
              _logoImage!,
              width: 120,
              height: 120,
              fit: BoxFit.cover,
            ),
          )
        else if (_existingLogoUrl != null)
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: CachedNetworkImage(
              imageUrl: _existingLogoUrl!,
              cacheKey: stableImageCacheKey(_existingLogoUrl!),
              width: 120,
              height: 120,
              fit: BoxFit.cover,
              errorWidget: (_, __, ___) => const SizedBox(width: 120, height: 120),
            ),
          ),
        const SizedBox(height: 16),
      ],
    );
  }
}
