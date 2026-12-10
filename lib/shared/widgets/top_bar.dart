import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/constants/colors.dart';
import '../../core/services/theme_service.dart';

class TopBar extends StatelessWidget {
  final String title;
  final bool showBackButton;
  final bool showMenuIcon;
  final VoidCallback? onSearchPressed;
  final Widget? trailingAction;

  const TopBar({
    super.key,
    required this.title,
    required this.showBackButton,
    required this.showMenuIcon,
    this.onSearchPressed,
    this.trailingAction,
  });

  @override
  Widget build(BuildContext context) {
    // Wrap with Consumer to rebuild when theme changes
    return Consumer<ThemeService>(
      builder: (context, themeService, child) {
        // Add SafeArea to handle iOS notch and status bar
        return SafeArea(
          child: Container(
            padding: const EdgeInsets.symmetric(
              horizontal: 16.0,
              vertical: 10.0,
            ), // Reduced vertical padding
            decoration: BoxDecoration(
              color: AppColors.getSurface(context),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.05),
                  blurRadius: 2,
                  offset: const Offset(0, 1),
                ),
              ],
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Row(
                    children: [
                      if (showBackButton)
                        IconButton(
                          icon: Icon(
                            Icons.arrow_back,
                            color: AppColors.getTextPrimary(context),
                          ),
                          onPressed: () {
                            Navigator.pop(context);
                          },
                        ),
                      Image.asset(AppColors.logoPath, width: 32, height: 32),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: AppColors.getTextPrimary(context),
                            fontWeight: FontWeight.bold,
                            fontSize: 18,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (onSearchPressed != null)
                      IconButton(
                        icon: Icon(
                          Icons.search,
                          color: AppColors.getTextPrimary(context),
                        ),
                        padding: const EdgeInsets.all(8.0),
                        tooltip: 'Search',
                        onPressed: onSearchPressed,
                      ),
                    if (trailingAction != null) trailingAction!,
                    if (showMenuIcon)
                      Builder(
                        builder: (BuildContext context) {
                          return IconButton(
                            icon: Icon(
                              Icons.menu,
                              color: AppColors.getTextPrimary(context),
                            ),
                            padding: const EdgeInsets.all(
                              8.0,
                            ), // Add padding to make the touch target larger
                            onPressed: () {
                              Scaffold.of(context).openEndDrawer();
                            },
                          );
                        },
                      ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
