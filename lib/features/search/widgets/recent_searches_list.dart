import 'package:flutter/material.dart';

import 'package:veryfyd/core/constants/colors.dart';

class RecentSearchesList extends StatelessWidget {
  final List<String> searches;
  final ValueChanged<String> onSearchSelected;
  final ValueChanged<String> onSearchRemoved;
  final VoidCallback onClearAll;

  const RecentSearchesList({
    super.key,
    required this.searches,
    required this.onSearchSelected,
    required this.onSearchRemoved,
    required this.onClearAll,
  });

  @override
  Widget build(BuildContext context) {
    if (searches.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Text(
            'No recent searches',
            style: TextStyle(color: AppColors.getTextHint(context), fontSize: 15),
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Recent searches',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: AppColors.getTextPrimary(context),
                ),
              ),
              GestureDetector(
                onTap: onClearAll,
                child: Text(
                  'Clear all',
                  style: TextStyle(fontSize: 14, color: AppColors.getPrimary(context)),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView.builder(
            itemCount: searches.length,
            itemBuilder: (context, index) {
              final term = searches[index];
              return ListTile(
                leading: Icon(Icons.history, color: AppColors.getTextHint(context), size: 20),
                title: Text(
                  term,
                  style: TextStyle(color: AppColors.getTextPrimary(context), fontSize: 15),
                ),
                trailing: GestureDetector(
                  onTap: () => onSearchRemoved(term),
                  child: Icon(Icons.close, color: AppColors.getTextHint(context), size: 18),
                ),
                onTap: () => onSearchSelected(term),
              );
            },
          ),
        ),
      ],
    );
  }
}
