import 'package:veryfyd/core/constants/app_button_styles.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:veryfyd/core/constants/colors.dart';
import 'package:veryfyd/data/models/user_profile.dart';
import 'package:veryfyd/data/provider/user_provider.dart';
import 'package:veryfyd/features/auth/bloc/auth_bloc.dart';
import 'package:veryfyd/features/auth/bloc/auth_state.dart';
import 'package:veryfyd/features/profile/models/profile_visibility.dart';
import 'package:veryfyd/features/profile/widgets/profile_visibility_selector.dart';

class UpdateProfilePage extends StatefulWidget {
  const UpdateProfilePage({super.key});

  @override
  State<UpdateProfilePage> createState() => _UpdateProfilePageState();
}

class _UpdateProfilePageState extends State<UpdateProfilePage> {
  final TextEditingController firstNameController = TextEditingController();
  final TextEditingController lastNameController = TextEditingController();
  final TextEditingController usernameController = TextEditingController();
  final TextEditingController aboutMeController = TextEditingController();
  final TextEditingController birthDateController = TextEditingController();
  final List<String> genderOptions = [
    'Please select a gender.',
    'Male',
    'Female',
    'Prefer not to say',
  ];
  final _formKey = GlobalKey<FormState>();
  bool _isVerified = false;

  DateTime? birthDate;
  String? selectedGender;
  ProfileVisibility _selectedVisibility = ProfileVisibility.public;

  Future<void> _onPressed() async {
    final userProvider = Provider.of<UserProvider>(context, listen: false);
    final currentProfile = userProvider.user.profile ?? UserProfile();
    final authState = context.read<AuthBloc>().state;
    final canEditVisibility = _canEditVisibility(authState);

    int genderNum = 0;
    if (selectedGender == 'Male') {
      genderNum = 1;
    } else if (selectedGender == 'Female') {
      genderNum = 2;
    } else if (selectedGender == 'Prefer not to say') {
      genderNum = 3;
    }

    var updatedProfile = currentProfile.copyWith(
      userName: usernameController.text,
      aboutMe: aboutMeController.text,
      birthdate: birthDate?.toIso8601String(),
      gender: genderNum,
    );
    if (canEditVisibility) {
      updatedProfile = updatedProfile.copyWith(profileVisibility: _selectedVisibility);
    } else {
      // This is a detached candidate, so omitting visibility cannot change cached state.
      updatedProfile.profileVisibility = null;
    }

    try {
      final saved = await userProvider.updateUserProfile(updatedProfile);

      if (!mounted) return;

      if (!saved) {
        _showVisibilitySaveError();
        return;
      }

      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Profile updated successfully!',
            style: TextStyle(color: AppColors.snackBarTextOnYellow),
          ),
          backgroundColor: AppColors.primary,
        ),
      );
    } catch (e) {
      if (!mounted) return;

      _showVisibilitySaveError();
    }
  }

  void _showVisibilitySaveError() {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'Unable to save profile visibility. Please try again.',
          style: TextStyle(color: AppColors.snackBarTextOnYellow),
        ),
        backgroundColor: AppColors.primary,
      ),
    );
  }

  bool _isAccountLevelManaged(AuthState authState) {
    return authState is! AuthAuthenticatedState || authState.userLevel <= 1;
  }

  bool _canEditVisibility(AuthState authState) {
    if (_isAccountLevelManaged(authState)) {
      return false;
    }
    return (authState as AuthAuthenticatedState).capabilities.canEditPublicProfile;
  }

  Future<void> pickDate(
    BuildContext context,
    TextEditingController controller,
    bool isStartDate,
  ) async {
    DateTime defaultDate;
    if (controller.text.isNotEmpty) {
      defaultDate = DateTime.tryParse(controller.text) ?? DateTime.now();
    } else {
      defaultDate = DateTime.now();
    }

    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: defaultDate,
      firstDate: DateTime(1900),
      lastDate: DateTime.now().add(const Duration(days: 365 * 10)),
    );
    if (picked != null) {
      setState(() {
        birthDate = picked;
      });
    }
  }

  String formatDate(DateTime? date) {
    return date != null ? DateFormat('MM/dd/yyyy').format(date) : '';
  }

  @override
  void initState() {
    super.initState();
    final profile = Provider.of<UserProvider>(context, listen: false).user;
    firstNameController.text = profile.firstName ?? '';
    lastNameController.text = profile.lastName ?? '';
    usernameController.text = profile.profile?.userName ?? '';
    birthDateController.text = profile.profile?.birthdate ?? '';
    aboutMeController.text = profile.profile?.aboutMe ?? '';
    birthDate =
        profile.profile?.birthdate != null
            ? DateTime.tryParse(profile.profile!.birthdate!)
            : DateTime.now();

    String gender = 'Please select a gender.';
    if (profile.profile != null && profile.profile?.gender == 1) {
      gender = 'Male';
    } else if (profile.profile != null && profile.profile?.gender == 2) {
      gender = 'Female';
    } else if (profile.profile != null && profile.profile?.gender == 3) {
      gender = 'Prefer not to say';
    }

    selectedGender = gender;
    _isVerified = profile.isVerified;
    _selectedVisibility = profile.profile?.profileVisibility ?? ProfileVisibility.public;
  }

  @override
  Widget build(BuildContext context) {
    final authState = context.watch<AuthBloc>().state;
    final profile = context.watch<UserProvider>().user;
    final isAccountLevelManaged = _isAccountLevelManaged(authState);
    final canEditVisibility = _canEditVisibility(authState);

    return Scaffold(
      backgroundColor: AppColors.getBackground(context),
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.close), // color removed - let theme handle it
          onPressed: () {
            Navigator.pop(context);
          },
        ),
        title: const Text('Update Profile'), // color removed - let theme handle it
        // backgroundColor removed - let theme handle it automatically
        centerTitle: true,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Basic Information',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 5),
              Text(
                'All fields must be completed.',
                style: TextStyle(color: AppColors.getTextSecondary(context)),
              ),
              const SizedBox(height: 20),
              buildTextField('First Name', false, firstNameController),
              const SizedBox(height: 15),
              buildTextField('Last Name', false, lastNameController),
              const SizedBox(height: 15),
              buildTextField(
                'Username',
                true,
                usernameController,
                validator: (value) {
                  if (value == null || value.trim().isEmpty) {
                    return 'Username cannot be empty';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 15),
              buildDateField(
                'Birthdate',
                !_isVerified,
                formatDate(birthDate),
                () => !_isVerified ? pickDate(context, birthDateController, true) : null,
              ),
              const SizedBox(height: 15),
              DropdownButtonFormField<String>(
                decoration: InputDecoration(
                  labelText: 'Gender',
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                ),
                initialValue: selectedGender == 'Please select a gender.' ? null : selectedGender,
                items:
                    genderOptions.map((String value) {
                      return DropdownMenuItem<String>(value: value, child: Text(value));
                    }).toList(),
                onChanged:
                    _isVerified
                        ? null // disables dropdown when verified
                        : (String? newValue) {
                          setState(() {
                            selectedGender = newValue;
                          });
                        },
                validator: (value) {
                  if (value == null || value == 'Please select a gender.') {
                    return 'Please select a valid gender';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 30),
              const Text(
                'Tell us about yourself',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 5),
              Text(
                'Provide details in the "about me" to personalize your profile.',
                style: TextStyle(color: AppColors.getTextSecondary(context)),
              ),
              const SizedBox(height: 20),
              buildTextArea('About Me', aboutMeController),
              const SizedBox(height: 30),
              ProfileVisibilitySelector(
                value:
                    isAccountLevelManaged
                        ? profile.effectiveProfileVisibility
                        : _selectedVisibility,
                enabled: canEditVisibility,
                managedByAccountLevel: isAccountLevelManaged,
                onChanged: (visibility) {
                  setState(() {
                    _selectedVisibility = visibility;
                  });
                },
              ),
              const SizedBox(height: 30),
              buildButton(
                context,
                'Cancel',
                AppColors.getBackground(context),
                AppColors.getTextPrimary(context),
                () {
                  Navigator.pop(context); // cancel action
                },
              ),
              const SizedBox(height: 10),
              buildButton(
                context,
                'Save',
                AppColors.getPrimary(context),
                AppButtonStyles.foreground,
                () {
                  if (_formKey.currentState?.validate() ?? false) {
                    _onPressed();
                  }
                },
              ),
              const SizedBox(height: 60),
            ],
          ),
        ),
      ),
    );
  }

  Widget buildTextField(
    String label,
    bool enable,
    TextEditingController controller, {
    String? Function(String?)? validator,
  }) {
    return TextFormField(
      controller: controller,
      decoration: InputDecoration(
        labelText: label,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(8.0)),
      ),
      validator: validator,
      enabled: enable,
    );
  }

  Widget buildDateField(String label, bool enable, String value, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: AbsorbPointer(
        child: TextFormField(
          decoration: InputDecoration(
            labelText: label,
            hintText: label,
            hintStyle: TextStyle(color: AppColors.getTextHint(context)),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
            contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            enabled: enable,
          ),
          controller: TextEditingController(text: value),
        ),
      ),
    );
  }

  Widget buildTextArea(String label, TextEditingController controller) {
    return TextFormField(
      controller: controller,
      maxLines: 5,
      decoration: InputDecoration(
        labelText: label,
        hintText: 'Say something ...',
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(8.0)),
      ),
    );
  }

  Widget buildButton(
    BuildContext context,
    String text,
    Color bgColor,
    Color textColor,
    VoidCallback onPressed,
  ) {
    return ElevatedButton(
      onPressed: onPressed,
      style: (bgColor == AppColors.getPrimary(context)
              ? AppButtonStyles.primary(context)
              : const ButtonStyle())
          .merge(
            ElevatedButton.styleFrom(
              backgroundColor: bgColor,
              foregroundColor: textColor,
              elevation: 0,
              minimumSize: const Size(double.infinity, 50),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side: BorderSide(color: AppColors.getDivider(context)),
              ),
            ),
          ),
      child: Text(text, style: const TextStyle(fontSize: 16)),
    );
  }
}
