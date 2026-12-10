import 'package:veryfyd/core/constants/app_button_styles.dart';
import 'package:country_picker/country_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:veryfyd/core/constants/colors.dart';
import 'package:veryfyd/data/models/user_contact_information.dart';
import 'package:veryfyd/data/models/user_profile.dart';
import 'package:veryfyd/data/provider/user_provider.dart';

class UpdateContactInfoPage extends StatefulWidget {
  const UpdateContactInfoPage({super.key});

  @override
  State<UpdateContactInfoPage> createState() => _UpdateContactInfoPageState();
}

class _UpdateContactInfoPageState extends State<UpdateContactInfoPage> {
  final _formKey = GlobalKey<FormState>();

  final TextEditingController locationController = TextEditingController();
  final TextEditingController cityStateController = TextEditingController();
  final TextEditingController countryController = TextEditingController();
  final TextEditingController contactNumberController = TextEditingController();
  final TextEditingController emailController = TextEditingController();
  final TextEditingController websiteController = TextEditingController();
  Country? _selectedCountry;
  bool _isVerified = false;

  @override
  void initState() {
    super.initState();
    final profile = Provider.of<UserProvider>(context, listen: false).user;

    if (profile.contactInformations.isNotEmpty) {
      final info = profile.contactInformations.first;
      // Try parsing by ISO code first
      _selectedCountry = Country.tryParse(info.country);

      // Fallback: match by name if needed
      if (_selectedCountry == null && info.country.isNotEmpty) {
        _selectedCountry = CountryService().findByName(info.country);
      }

      locationController.text = info.location;
      cityStateController.text = info.cityState;
      countryController.text = info.country;
      websiteController.text = info.website;
      contactNumberController.text = info.contactNumber.replaceFirst(RegExp(r'^\+\d+-'), '');
    }

    emailController.text = profile.email ?? '';
    _isVerified = profile.isVerified;
  }

  Future<void> _onPressed() async {
    if (!_formKey.currentState!.validate()) return;

    final profile = Provider.of<UserProvider>(context, listen: false).user;
    final UserProfile updatedUserProfile = profile.profile ?? UserProfile();
    final List<UserContactInformation> updatedContactInfo = profile.contactInformations;

    profile.email = emailController.text;
    if (updatedContactInfo.isNotEmpty) {
      updatedContactInfo[0].location = locationController.text;
      updatedContactInfo[0].cityState = cityStateController.text;
      updatedContactInfo[0].country = _selectedCountry!.name;
      updatedContactInfo[0].contactNumber =
          '+${_selectedCountry!.phoneCode}-${contactNumberController.text}';
      updatedContactInfo[0].website = websiteController.text;
    } else {
      updatedContactInfo.add(
        UserContactInformation(
          location: locationController.text,
          cityState: cityStateController.text,
          country: _selectedCountry!.name,
          contactNumber: '+${_selectedCountry!.phoneCode}-${contactNumberController.text}',
          website: websiteController.text,
          isDeleted: false,
        ),
      );
    }

    try {
      final userProvider = Provider.of<UserProvider>(context, listen: false);
      await userProvider.updateUserProfile(updatedUserProfile);
      await userProvider.updateContactInformation(updatedContactInfo[0]);

      if (!mounted) return;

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

      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Failed to update profile: $e')));
    }
  }

  void _showCountryPicker() {
    showCountryPicker(
      context: context,
      showPhoneCode: false,
      onSelect: (Country country) {
        setState(() {
          _selectedCountry = country;
        });
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.getBackground(context),
      appBar: AppBar(
        // backgroundColor removed - let theme handle it automatically
        leading: IconButton(
          icon: const Icon(Icons.close), // color removed - let theme handle it
          onPressed: () => Navigator.pop(context),
        ),
        title: const Text(
          'Update Contact Info',
          // style removed - let theme handle it
        ),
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
                'Contact Info',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 5),
              Text(
                'Enter your contact information to keep your profile up-to-date.',
                style: TextStyle(color: AppColors.getTextSecondary(context)),
              ),
              const SizedBox(height: 20),

              buildTextField('Location (optional)', locationController),
              const SizedBox(height: 15),

              buildValidatedTextField(
                label: 'City / State',
                controller: cityStateController,
                validator:
                    (value) => value == null || value.isEmpty ? 'City / State is required' : null,
                enabled: !_isVerified,
              ),
              const SizedBox(height: 15),

              GestureDetector(
                onTap: _isVerified ? null : _showCountryPicker,
                child: AbsorbPointer(
                  child: TextFormField(
                    readOnly: true,
                    controller: TextEditingController(text: _selectedCountry?.name ?? ''),
                    validator: (_) => _selectedCountry == null ? 'Please select a country' : null,
                    decoration: InputDecoration(
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                      labelText: 'Country',
                      hintText: 'Select your country',
                      suffixIcon: const Icon(Icons.arrow_drop_down),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 15),

              TextFormField(
                controller: contactNumberController,
                enabled: !_isVerified,
                validator: (value) {
                  if (value == null || value.trim().isEmpty) {
                    return 'Contact number is required';
                  }
                  if (!RegExp(r'^[0-9]+$').hasMatch(value.trim())) {
                    return 'Contact number must be numeric';
                  }
                  return null;
                },
                decoration: InputDecoration(
                  labelText: 'Contact Number',
                  prefixText:
                      _selectedCountry != null
                          ? '${_selectedCountry!.flagEmoji} +${_selectedCountry!.phoneCode} - '
                          : null,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(8.0)),
                ),
              ),

              const SizedBox(height: 15),

              buildValidatedTextField(
                label: 'Email Address',
                controller: emailController,
                validator: (value) {
                  if (value == null || value.isEmpty) {
                    return 'Email is required';
                  }
                  final emailRegex = RegExp(r'^[^@]+@[^@]+\.[^@]+');
                  return emailRegex.hasMatch(value) ? null : 'Enter a valid email';
                },
                enabled: !_isVerified,
              ),
              const SizedBox(height: 15),

              buildTextField('Website (optional)', websiteController),
              const SizedBox(height: 30),

              buildButton(
                context,
                'Cancel',
                AppColors.getBackground(context),
                AppColors.getTextPrimary(context),
                () {
                  Navigator.pop(context);
                },
              ),
              const SizedBox(height: 10),
              buildButton(
                context,
                'Save',
                AppColors.getPrimary(context),
                AppButtonStyles.foreground,
                _onPressed,
              ),
              const SizedBox(height: 50),
            ],
          ),
        ),
      ),
    );
  }

  Widget buildTextField(String label, TextEditingController controller) {
    return TextFormField(
      controller: controller,
      decoration: InputDecoration(
        labelText: label,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(8.0)),
      ),
    );
  }

  Widget buildValidatedTextField({
    required String label,
    required TextEditingController controller,
    required String? Function(String?) validator,
    bool enabled = true,
  }) {
    return TextFormField(
      controller: controller,
      validator: validator,
      enabled: enabled,
      decoration: InputDecoration(
        labelText: label,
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
