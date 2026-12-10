import 'package:veryfyd/core/constants/app_button_styles.dart';
import 'package:flutter/material.dart';
import '../../core/constants/colors.dart';

Future<String?> showReportBottomSheet(
  BuildContext context, {
  required String title,
  String? description,
  String hintText = 'Tell us what happened (optional)',
  String submitLabel = 'Send report',
}) async {
  final controller = TextEditingController();
  final reasons = const [
    'Spam',
    'Harassment',
    'Hate Speech',
    'Scam',
    'Nudity',
    'Other',
  ];
  final selectedReasons = <String>{};

  final result = await showModalBottomSheet<String?>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppColors.getBackground(context),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
    ),
    builder: (sheetContext) {
      final viewInsets = MediaQuery.of(sheetContext).viewInsets;
      return StatefulBuilder(
        builder: (context, setState) {
          final isOther = selectedReasons.contains('Other');
          final canSubmit = selectedReasons.isNotEmpty;

          return Padding(
            padding: EdgeInsets.fromLTRB(20, 20, 20, 20 + viewInsets.bottom),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    color: AppColors.getTextPrimary(sheetContext),
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (description != null && description.trim().isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    description,
                    style: TextStyle(
                      color: AppColors.getTextSecondary(sheetContext),
                      fontSize: 14,
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                Text(
                  'Select a reason',
                  style: TextStyle(
                    color: AppColors.getTextSecondary(sheetContext),
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: reasons.map((reason) {
                    final isSelected = selectedReasons.contains(reason);
                    return FilterChip(
                      label: Text(reason),
                      selected: isSelected,
                      onSelected: (selected) {
                        setState(() {
                          if (selected) {
                            selectedReasons.add(reason);
                          } else {
                            selectedReasons.remove(reason);
                          }

                          if (!selectedReasons.contains('Other')) {
                            controller.clear();
                          }
                        });
                      },
                      selectedColor:
                          AppColors.getPrimary(sheetContext).withOpacity(0.18),
                      backgroundColor: AppColors.getSurface(sheetContext),
                      labelStyle: TextStyle(
                        color: isSelected
                            ? AppColors.getPrimary(sheetContext)
                            : AppColors.getTextPrimary(sheetContext),
                        fontWeight: FontWeight.w600,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(20),
                        side: BorderSide(
                          color: isSelected
                              ? AppColors.getPrimary(sheetContext)
                              : AppColors.getDivider(sheetContext),
                        ),
                      ),
                    );
                  }).toList(),
                ),
                if (isOther) ...[
                  const SizedBox(height: 16),
                  TextField(
                    controller: controller,
                    maxLines: 3,
                    textInputAction: TextInputAction.newline,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      hintText: hintText,
                      hintStyle: TextStyle(
                        color: AppColors.getTextHint(sheetContext),
                      ),
                      filled: true,
                      fillColor: AppColors.getSurface(sheetContext),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide:
                            BorderSide(color: AppColors.getDivider(sheetContext)),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide:
                            BorderSide(color: AppColors.getDivider(sheetContext)),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide:
                            BorderSide(color: AppColors.getPrimary(sheetContext)),
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                Row(
                  children: [
                    TextButton(
                      onPressed: () => Navigator.pop(sheetContext),
                      child: Text(
                        'Cancel',
                        style: TextStyle(
                          color: AppColors.getTextSecondary(sheetContext),
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const Spacer(),
                    ElevatedButton(
                      onPressed: canSubmit
                          ? () {
                              final trimmed = controller.text.trim();
                              final reasonList = <String>[];
                              for (final reason in selectedReasons) {
                                if (reason == 'Other') {
                                  reasonList.add(
                                    trimmed.isEmpty ? 'Other' : trimmed,
                                  );
                                } else {
                                  reasonList.add(reason);
                                }
                              }
                              final reason = reasonList.join(', ');
                              Navigator.pop(sheetContext, reason);
                            }
                          : null,
                      style: AppButtonStyles.primary(sheetContext).merge(ElevatedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 18,
                          vertical: 10,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      )),
                      child: Text(submitLabel),
                    ),
                  ],
                ),
              ],
            ),
          );
        },
      );
    },
  );

  return result;
}
