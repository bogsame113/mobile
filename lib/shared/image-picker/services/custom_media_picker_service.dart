import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:veryfyd/core/constants/app_button_styles.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:wechat_assets_picker/wechat_assets_picker.dart';

import '../../../core/constants/colors.dart';
import '../../media/asset_file_size.dart';
import '../../media/video_upload_limits.dart';
import 'upload_image_resizer.dart';

enum MediaPickerSelectionType { images, video }

class MediaPickerSelection {
  const MediaPickerSelection({required this.type, required this.files});

  final MediaPickerSelectionType type;
  final List<File> files;

  bool get hasFiles => files.isNotEmpty;
  File? get firstFile => files.isEmpty ? null : files.first;
}

class CustomMediaPickerService {
  const CustomMediaPickerService._();

  static bool _hasMediaLibraryAccess(PermissionState permission) {
    return permission == PermissionState.authorized ||
        permission == PermissionState.limited;
  }

  static Future<List<File>> pickImages(
    BuildContext context, {
    required int maxAssets,
  }) async {
    final assets = await _pickAssets(
      context,
      requestType: RequestType.image,
      maxAssets: maxAssets,
    );

    if (assets == null || assets.isEmpty) {
      return const [];
    }

    return _assetsToFiles(assets);
  }

  static Future<File?> pickSingleImage(BuildContext context) async {
    final assets = await _pickAssets(
      context,
      requestType: RequestType.image,
      maxAssets: 1,
    );

    if (assets == null || assets.isEmpty) {
      return null;
    }

    return UploadImageResizer.fileFor(assets.first);
  }

  static Future<File?> pickSingleVideo(BuildContext context) async {
    final assets = await _pickAssets(
      context,
      requestType: RequestType.video,
      maxAssets: 1,
    );

    if (assets == null || assets.isEmpty) {
      return null;
    }

    return UploadImageResizer.fileFor(assets.first);
  }

  static Future<MediaPickerSelection?> pickMediaWithTabs(
    BuildContext context, {
    required bool canPickImages,
    required bool canPickVideo,
    required int maxImages,
  }) async {
    if (!canPickImages && !canPickVideo) {
      return null;
    }

    final safeMaxImages = maxImages < 1 ? 1 : maxImages;
    final pickerTheme = _pickerTheme(context);
    final pickerLocale = Localizations.maybeLocaleOf(context);

    try {
      final permission = await AssetPicker.permissionCheck(
        requestOption: const PermissionRequestOption(
          androidPermission: AndroidPermission(
            type: RequestType.common,
            mediaLocation: false,
          ),
        ),
      );

      // Handle permission denied case to prevent black screen
      if (!_hasMediaLibraryAccess(permission)) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: const Text(
                'Photo library permission is required to select media',
              ),
              backgroundColor: AppColors.errorColor(context),
            ),
          );
        }
        return null;
      }

      if (!context.mounted) {
        return null;
      }

      final imagesProvider = DefaultAssetPickerProvider(
        requestType: RequestType.image,
        maxAssets: safeMaxImages,
      );
      final videosProvider = DefaultAssetPickerProvider(
        requestType: RequestType.video,
        maxAssets: 1,
      );

      final delegate = _TabbedMediaPickerBuilder(
        provider: imagesProvider,
        videosProvider: videosProvider,
        initialPermission: permission,
        pickerTheme: pickerTheme,
        textDelegate: const EnglishAssetPickerTextDelegate(),
        locale: pickerLocale,
        canPickImages: canPickImages,
        canPickVideo: canPickVideo,
      );

      final assets = await AssetPicker.pickAssetsWithDelegate<
        AssetEntity,
        AssetPathEntity,
        DefaultAssetPickerProvider,
        _TabbedMediaPickerBuilder
      >(context, delegate: delegate);

      if (assets == null || assets.isEmpty) {
        return null;
      }

      final files = await _assetsToFiles(assets);
      if (files.isEmpty) {
        return null;
      }

      final hasVideo = assets.any((asset) => asset.type == AssetType.video);

      return MediaPickerSelection(
        type:
            hasVideo
                ? MediaPickerSelectionType.video
                : MediaPickerSelectionType.images,
        files: files,
      );
    } catch (error) {
      // Show error message instead of silent failure
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text('Failed to open media picker'),
            backgroundColor: AppColors.errorColor(context),
          ),
        );
      }
      return null;
    }
  }

  static ThemeData _pickerTheme(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final base = AssetPicker.themeData(
      AppColors.getPrimary(context),
      light: !isDark,
    );
    // The picker and its preview use bodyLarge for yellow Confirm buttons and
    // selected-count badges. Keep ordinary gallery text on its original theme.
    return base.copyWith(
      textTheme: base.textTheme.copyWith(
        bodyLarge: base.textTheme.bodyLarge?.copyWith(
          color: AppButtonStyles.foreground,
        ),
      ),
      buttonTheme: base.buttonTheme.copyWith(
        focusColor: AppButtonStyles.overlay.resolve({WidgetState.focused}),
        hoverColor: AppButtonStyles.overlay.resolve({WidgetState.hovered}),
        highlightColor: AppButtonStyles.overlay.resolve({WidgetState.pressed}),
      ),
    );
  }

  static Future<List<File>> _assetsToFiles(List<AssetEntity> assets) async {
    final files = <File>[];
    for (final asset in assets) {
      // Defensive: the picker already refuses a video of 1 GB or more.
      if (asset.type == AssetType.video) {
        final bytes = await AssetFileSize.of(asset);
        if (bytes != null && VideoUploadLimits.isTooLarge(bytes)) continue;
      }
      final file = await UploadImageResizer.fileFor(asset);
      if (file != null) {
        files.add(file);
      }
    }
    return files;
  }

  static Future<List<AssetEntity>?> _pickAssets(
    BuildContext context, {
    required RequestType requestType,
    required int maxAssets,
  }) async {
    try {
      // Check permission first
      final permission = await AssetPicker.permissionCheck(
        requestOption: PermissionRequestOption(
          androidPermission: AndroidPermission(
            type: requestType,
            mediaLocation: false,
          ),
        ),
      );

      // Handle permission denied case
      if (!_hasMediaLibraryAccess(permission)) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: const Text(
                'Photo library permission is required to select media',
              ),
              backgroundColor: AppColors.errorColor(context),
            ),
          );
        }
        return null;
      }

      if (!context.mounted) {
        return null;
      }

      final delegate = _SingleMediaPickerBuilder(
        provider: DefaultAssetPickerProvider(
          requestType: requestType,
          maxAssets: maxAssets,
        ),
        initialPermission: permission,
        pickerTheme: _pickerTheme(context),
        textDelegate: const EnglishAssetPickerTextDelegate(),
        locale: Localizations.maybeLocaleOf(context),
      );

      return await AssetPicker.pickAssetsWithDelegate<
        AssetEntity,
        AssetPathEntity,
        DefaultAssetPickerProvider,
        _SingleMediaPickerBuilder
      >(context, delegate: delegate);
    } catch (error) {
      // Show error message to prevent silent failures
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text('Failed to open media picker'),
            backgroundColor: AppColors.errorColor(context),
          ),
        );
      }
      return null;
    }
  }
}

abstract class _ProfileGalleryPickerDelegate
    extends DefaultAssetPickerBuilderDelegate<DefaultAssetPickerProvider> {
  _ProfileGalleryPickerDelegate({
    required super.provider,
    required super.initialPermission,
    super.pickerTheme,
    super.textDelegate,
    super.locale,
  }) : super(
         shouldRevertGrid: false,
         gridCount: 3,
         selectPredicate: _refuseOversizedVideo,
       );

  static const double _tileRadius = 22;

  @override
  Widget permissionOverlay(BuildContext context) =>
      ButtonTheme.fromButtonThemeData(
        data: AppButtonStyles.yellowMaterialTheme(theme),
        child: super.permissionOverlay(context),
      );

  /// A video of 1 GB or more cannot be picked. The tile is already shown as
  /// disabled; this stops any other way of selecting it (preview, tap). An
  /// unknown size never blocks.
  static Future<bool> _refuseOversizedVideo(
    BuildContext context,
    AssetEntity asset,
    bool isSelected,
  ) async {
    if (isSelected || asset.type != AssetType.video) return true;
    final bytes = await AssetFileSize.of(asset);
    if (bytes == null || !VideoUploadLimits.isTooLarge(bytes)) return true;
    if (context.mounted) {
      ScaffoldMessenger.maybeOf(context)
        ?..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(content: Text(VideoUploadLimits.tooLargeMessage)),
        );
    }
    return false;
  }

  @override
  double get itemSpacing => 10;

  String _monthKey(DateTime date) {
    return '${date.year}-${date.month.toString().padLeft(2, '0')}';
  }

  String _monthLabel(DateTime date) {
    return DateFormat('MMMM yyyy').format(date);
  }

  List<_MonthAssetSection> _groupAssetIndicesByMonth(List<AssetEntity> assets) {
    final sections = <_MonthAssetSection>[];
    _MonthAssetSection? current;

    for (var i = 0; i < assets.length; i++) {
      final asset = assets[i];
      final key = _monthKey(asset.createDateTime);
      if (current == null || current.key != key) {
        current = _MonthAssetSection(
          key: key,
          label: _monthLabel(asset.createDateTime),
          indices: <int>[],
        );
        sections.add(current);
      }
      current.indices.add(i);
    }

    return sections;
  }

  void _maybeLoadMoreAssets(
    DefaultAssetPickerProvider provider,
    int index,
    int totalLength,
  ) {
    if (!provider.hasMoreToLoad) return;
    if ((provider.pageSize <= gridCount * 3 && index == totalLength - 1) ||
        index == totalLength - gridCount * 3) {
      provider.loadMoreAssets();
    }
  }

  Widget _buildAssetTile(
    BuildContext context, {
    required List<AssetEntity> assets,
    required int globalIndex,
    required BorderRadius borderRadius,
  }) {
    final provider = context.read<DefaultAssetPickerProvider>();
    _maybeLoadMoreAssets(provider, globalIndex, assets.length);

    final asset = assets[globalIndex];
    final content = Stack(
      key: ValueKey<String>(asset.id),
      fit: StackFit.expand,
      children: [
        imageAndVideoItemBuilder(context, globalIndex, asset),
        selectedBackdrop(context, globalIndex, asset),
        if (!isWeChatMoment || asset.type != AssetType.video)
          selectIndicator(context, globalIndex, asset),
        itemBannedIndicator(context, asset),
      ],
    );

    return ClipRRect(
      borderRadius: borderRadius,
      child: MergeSemantics(child: content),
    );
  }

  Widget _buildMosaicChunk(
    BuildContext context, {
    required List<AssetEntity> assets,
    required List<int> chunkIndices,
  }) {
    const columns = 3;
    const gap = 10.0;
    final rowCount = (chunkIndices.length / columns).ceil();

    return LayoutBuilder(
      builder: (context, constraints) {
        final tileSize =
            (constraints.maxWidth - ((columns - 1) * gap)) / columns;
        final height = (rowCount * tileSize) + ((rowCount - 1) * gap);

        return SizedBox(
          height: height,
          child: GridView.builder(
            physics: const NeverScrollableScrollPhysics(),
            padding: EdgeInsets.zero,
            itemCount: chunkIndices.length,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: columns,
              crossAxisSpacing: gap,
              mainAxisSpacing: gap,
              childAspectRatio: 1,
            ),
            itemBuilder: (context, index) {
              return _buildAssetTile(
                context,
                assets: assets,
                globalIndex: chunkIndices[index],
                borderRadius: BorderRadius.circular(_tileRadius),
              );
            },
          ),
        );
      },
    );
  }

  /// Lazily built rows of tiles for one month. Only the chunks near the
  /// viewport are built, so a large library no longer builds (and asks the
  /// platform for a thumbnail of) every photo at once; the next page of assets
  /// is requested as the user scrolls near the end.
  Widget _buildMosaicSliver(
    BuildContext context, {
    required List<AssetEntity> assets,
    required List<int> monthAssetIndices,
  }) {
    final chunks = mosaicChunks(monthAssetIndices);

    return SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      sliver: SliverList(
        delegate: SliverChildBuilderDelegate(
          (context, chunkIndex) {
            final isLast = chunkIndex == chunks.length - 1;
            return Padding(
              padding: EdgeInsets.only(bottom: isLast ? 0 : 12),
              child: _buildMosaicChunk(
                context,
                assets: assets,
                chunkIndices: chunks[chunkIndex],
              ),
            );
          },
          childCount: chunks.length,
          addAutomaticKeepAlives: false,
        ),
      ),
    );
  }

  String _formatDuration(Duration duration) {
    final totalSeconds = duration.inSeconds;
    final hours = totalSeconds ~/ 3600;
    final minutes = (totalSeconds % 3600) ~/ 60;
    final seconds = totalSeconds % 60;

    if (hours > 0) {
      return '${hours.toString().padLeft(2, '0')}:'
          '${minutes.toString().padLeft(2, '0')}:'
          '${seconds.toString().padLeft(2, '0')}';
    }
    return '${minutes.toString().padLeft(2, '0')}:'
        '${seconds.toString().padLeft(2, '0')}';
  }

  @override
  Widget imageAndVideoItemBuilder(
    BuildContext context,
    int index,
    AssetEntity asset,
  ) {
    final imageProvider = AssetEntityImageProvider(
      asset,
      isOriginal: false,
      thumbnailSize: gridThumbnailSize,
    );

    return ClipRRect(
      borderRadius: BorderRadius.circular(_tileRadius),
      child: Stack(
        fit: StackFit.expand,
        children: [
          RepaintBoundary(
            child: AssetEntityGridItemBuilder(
              image: imageProvider,
              failedItemBuilder: failedItemBuilder,
            ),
          ),
          if (asset.type == AssetType.video)
            IgnorePointer(
              child: ColoredBox(color: Colors.black.withValues(alpha: 0.18)),
            ),
          if (asset.type == AssetType.video)
            const IgnorePointer(
              child: Center(
                child: SizedBox(
                  width: 42,
                  height: 42,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: Color.fromRGBO(255, 255, 255, 0.88),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.play_arrow_rounded,
                      color: Colors.black87,
                      size: 28,
                    ),
                  ),
                ),
              ),
            ),
          if (asset.type == AssetType.video)
            PositionedDirectional(
              start: 8,
              bottom: 8,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.58),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  child: Text(
                    _formatDuration(asset.videoDuration),
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ),
          FutureBuilder(
            future: imageProvider.imageFileType,
            builder: (context, snapshot) {
              if (snapshot.data case final type?
                  when type == ImageFileType.gif) {
                return PositionedDirectional(
                  start: 8,
                  bottom: 8,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.58),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: const Text(
                      'GIF',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                );
              }
              return const SizedBox.shrink();
            },
          ),
        ],
      ),
    );
  }

  @override
  Widget assetsGridBuilder(BuildContext context) {
    appBarPreferredSize ??= appBar(context).preferredSize;
    final topInset =
        isAppleOS(context)
            ? MediaQuery.paddingOf(context).top + appBarPreferredSize!.height
            : 0.0;

    return ColoredBox(
      color: theme.canvasColor,
      child: Selector<DefaultAssetPickerProvider, List<AssetEntity>>(
        selector: (_, p) => p.currentAssets,
        builder: (context, assets, __) {
          if (assets.isEmpty) {
            return loadingIndicator(context);
          }

          final sections = _groupAssetIndicesByMonth(assets);

          return CustomScrollView(
            controller: gridScrollController,
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              if (topInset > 0)
                SliverToBoxAdapter(child: SizedBox(height: topInset + 6)),
              for (final section in sections) ...[
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
                    child: Text(
                      section.label,
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                        color: theme.textTheme.titleMedium?.color,
                      ),
                    ),
                  ),
                ),
                _buildMosaicSliver(
                  context,
                  assets: assets,
                  monthAssetIndices: section.indices,
                ),
                const SliverToBoxAdapter(child: SizedBox(height: 22)),
              ],
              SliverToBoxAdapter(
                child: SizedBox(
                  height: MediaQuery.paddingOf(context).bottom + 8,
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  @override
  Widget selectIndicator(BuildContext context, int index, AssetEntity asset) {
    final animationDuration = switchingPathDuration * 0.75;
    return Selector<DefaultAssetPickerProvider, List<AssetEntity>>(
      selector: (_, p) => p.selectedAssets,
      builder: (context, selectedAssets, __) {
        final selectedIndex = selectedAssets.indexOf(asset);
        final selected = selectedIndex != -1;

        return PositionedDirectional(
          top: 8,
          end: 8,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => selectAsset(context, asset, index, selected),
            child: AnimatedContainer(
              duration: animationDuration,
              width: 28,
              height: 28,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color:
                    selected
                        ? themeColor
                        : Colors.black.withValues(alpha: 0.34),
                border: Border.all(color: Colors.white, width: 1.4),
              ),
              child:
                  selected
                      ? Text(
                        isSingleAssetMode ? '✓' : '${selectedIndex + 1}',
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                          fontSize: 11,
                        ),
                      )
                      : const SizedBox.shrink(),
            ),
          ),
        );
      },
    );
  }

  @override
  Widget selectedBackdrop(BuildContext context, int index, AssetEntity asset) {
    return Positioned.fill(
      child: GestureDetector(
        onTap: isPreviewEnabled ? () => viewAsset(context, index, asset) : null,
        child: Selector<DefaultAssetPickerProvider, List<AssetEntity>>(
          selector: (_, p) => p.selectedAssets,
          builder: (context, selectedAssets, __) {
            final selected = selectedAssets.contains(asset);
            return AnimatedContainer(
              duration: switchingPathDuration,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(_tileRadius),
                color:
                    selected
                        ? theme.colorScheme.primary.withValues(alpha: 0.24)
                        : Colors.black.withValues(alpha: 0.06),
              ),
            );
          },
        ),
      ),
    );
  }

  @override
  Widget itemBannedIndicator(BuildContext context, AssetEntity asset) {
    final indicator = super.itemBannedIndicator(context, asset);
    return ClipRRect(
      borderRadius: BorderRadius.circular(_tileRadius),
      child: Stack(
        fit: StackFit.expand,
        children: [
          indicator,
          if (asset.type == AssetType.video)
            _OversizedVideoOverlay(
              asset: asset,
              color: theme.colorScheme.surface,
            ),
        ],
      ),
    );
  }
}

/// Greys out a video tile whose file is 1 GB or more and says why. It absorbs
/// taps, so the tile cannot be selected or opened.
class _OversizedVideoOverlay extends StatelessWidget {
  const _OversizedVideoOverlay({required this.asset, required this.color});

  final AssetEntity asset;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<int?>(
      future: AssetFileSize.of(asset),
      builder: (context, snapshot) {
        final bytes = snapshot.data;
        if (bytes == null || !VideoUploadLimits.isTooLarge(bytes)) {
          return const SizedBox.shrink();
        }
        return ColoredBox(
          color: color.withValues(alpha: 0.82),
          child: const Center(
            child: Padding(
              padding: EdgeInsets.all(6),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.block, size: 22, color: Colors.black54),
                  SizedBox(height: 4),
                  Text(
                    VideoUploadLimits.pickerBadge,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: Colors.black54,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Splits a month's asset indices into the chunks of [chunkSize] tiles (two
/// rows of three) that the picker lays out and builds one at a time.
@visibleForTesting
List<List<int>> mosaicChunks(List<int> indices, {int chunkSize = 6}) {
  assert(chunkSize > 0);
  return [
    for (var start = 0; start < indices.length; start += chunkSize)
      indices.sublist(
        start,
        start + chunkSize < indices.length ? start + chunkSize : indices.length,
      ),
  ];
}

final class _MonthAssetSection {
  _MonthAssetSection({
    required this.key,
    required this.label,
    required this.indices,
  });

  final String key;
  final String label;
  final List<int> indices;
}

final class _TabbedMediaPickerBuilder extends _ProfileGalleryPickerDelegate {
  _TabbedMediaPickerBuilder({
    required super.provider,
    required this.videosProvider,
    required this.canPickImages,
    required this.canPickVideo,
    required super.initialPermission,
    super.pickerTheme,
    super.textDelegate,
    super.locale,
  });

  final DefaultAssetPickerProvider videosProvider;
  final bool canPickImages;
  final bool canPickVideo;

  late final TabController _tabController;

  int get _defaultTabIndex => canPickImages ? 0 : 1;

  DefaultAssetPickerProvider _providerForTab(int index) {
    return index == 1 ? videosProvider : provider;
  }

  bool _isTabAllowed(int index) {
    return index == 0 ? canPickImages : canPickVideo;
  }

  @override
  void initState(
    AssetPickerState<AssetEntity, AssetPathEntity, _TabbedMediaPickerBuilder>
    state,
  ) {
    super.initState(state);
    _tabController = TabController(
      length: 2,
      vsync: state,
      initialIndex: _defaultTabIndex,
    );
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget pathEntitySelector(BuildContext context) {
    Widget selector(BuildContext context) {
      return UnconstrainedBox(
        child: GestureDetector(
          onTap: () {
            Feedback.forTap(context);
            isSwitchingPath.value = !isSwitchingPath.value;
          },
          child: Container(
            height: appBarItemHeight,
            constraints: BoxConstraints(
              maxWidth: MediaQuery.sizeOf(context).width * 0.5,
            ),
            padding: const EdgeInsetsDirectional.only(start: 12, end: 6),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(999),
              color: theme.dividerColor,
            ),
            child: Selector<
              DefaultAssetPickerProvider,
              PathWrapper<AssetPathEntity>?
            >(
              selector: (_, p) => p.currentPath,
              builder: (_, pathWrapper, arrow) {
                return Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (pathWrapper != null)
                      Flexible(
                        child: Text(
                          isPermissionLimited && pathWrapper.path.isAll
                              ? textDelegate.accessiblePathName
                              : pathWrapper.path.name,
                          style: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.normal,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    arrow!,
                  ],
                );
              },
              child: Padding(
                padding: const EdgeInsetsDirectional.only(start: 5),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: (theme.iconTheme.color ?? Colors.black).withValues(
                      alpha: 0.5,
                    ),
                  ),
                  child: ValueListenableBuilder<bool>(
                    valueListenable: isSwitchingPath,
                    builder: (_, isSwitchingPath, child) {
                      return Transform.rotate(
                        angle: isSwitchingPath ? math.pi : 0,
                        child: child,
                      );
                    },
                    child: Icon(
                      Icons.keyboard_arrow_down,
                      size: 20,
                      color: theme.colorScheme.primary,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return ChangeNotifierProvider<TabController>.value(
      value: _tabController,
      builder: (_, __) {
        return Selector<TabController, int>(
          selector: (_, c) => c.index,
          builder: (_, index, __) {
            return ChangeNotifierProvider<DefaultAssetPickerProvider>.value(
              value: _providerForTab(index),
              builder: (context, _) => selector(context),
            );
          },
        );
      },
    );
  }

  @override
  Widget confirmButton(BuildContext context) {
    final button = Consumer<DefaultAssetPickerProvider>(
      builder: (_, currentProvider, __) {
        final allowed = _isTabAllowed(_tabController.index);
        final canConfirm = allowed && currentProvider.isSelectedNotEmpty;
        final disabledFill = AppButtonStyles.disabledBackground(
          theme.colorScheme.secondary,
        );

        return MaterialButton(
          minWidth: currentProvider.isSelectedNotEmpty ? 48 : 20,
          height: appBarItemHeight,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          disabledColor: disabledFill,
          color: canConfirm ? themeColor : disabledFill,
          focusColor: AppButtonStyles.overlay.resolve({WidgetState.focused}),
          hoverColor: AppButtonStyles.overlay.resolve({WidgetState.hovered}),
          highlightColor: AppButtonStyles.overlay.resolve({
            WidgetState.pressed,
          }),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(3)),
          onPressed:
              canConfirm
                  ? () => Navigator.maybeOf(
                    context,
                  )?.maybePop(currentProvider.selectedAssets)
                  : null,
          materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
          child: Text(
            currentProvider.isSelectedNotEmpty && !isSingleAssetMode
                ? '${textDelegate.confirm} '
                    '(${currentProvider.selectedAssets.length}/${currentProvider.maxAssets})'
                : textDelegate.confirm,
            style: TextStyle(
              color:
                  canConfirm
                      ? AppButtonStyles.foreground
                      : AppButtonStyles.disabledForeground,
              fontSize: 16,
            ),
          ),
        );
      },
    );

    return ChangeNotifierProvider<TabController>.value(
      value: _tabController,
      builder: (_, __) {
        return Selector<TabController, int>(
          selector: (_, c) => c.index,
          builder: (_, index, __) {
            return ChangeNotifierProvider<DefaultAssetPickerProvider>.value(
              value: _providerForTab(index),
              builder: (_, __) => button,
            );
          },
        );
      },
    );
  }

  @override
  AssetPickerAppBar appBar(BuildContext context) {
    final appBarSurfaceColor = theme.canvasColor;

    final appBar = AssetPickerAppBar(
      backgroundColor: appBarSurfaceColor,
      centerTitle: true,
      title: Semantics(
        onTapHint: textDelegate.sActionSwitchPathLabel,
        child: pathEntitySelector(context),
      ),
      leading: backButton(context),
      blurRadius: isAppleOS(context) ? appleOSBlurRadius : 0,
      bottom: PreferredSize(
        preferredSize: const Size.fromHeight(44),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
          child: Center(
            child: FractionallySizedBox(
              widthFactor: 0.8,
              child: Container(
                height: 36.8,
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: appBarSurfaceColor.withValues(alpha: 0.94),
                  borderRadius: BorderRadius.circular(18.4),
                  border: Border.all(
                    color: theme.dividerColor.withValues(alpha: 0.52),
                  ),
                ),
                child: TabBar(
                  controller: _tabController,
                  dividerColor: Colors.transparent,
                  labelPadding: EdgeInsets.zero,
                  indicatorSize: TabBarIndicatorSize.tab,
                  indicator: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  labelColor: Colors.black,
                  unselectedLabelColor: Colors.white,
                  labelStyle: const TextStyle(
                    fontSize: 13.6,
                    fontWeight: FontWeight.w700,
                  ),
                  unselectedLabelStyle: const TextStyle(
                    fontSize: 13.6,
                    fontWeight: FontWeight.w700,
                  ),
                  tabs: [
                    Tab(
                      child: Opacity(
                        opacity: canPickImages ? 1 : 0.45,
                        child: const Text('Image'),
                      ),
                    ),
                    Tab(
                      child: Opacity(
                        opacity: canPickVideo ? 1 : 0.45,
                        child: const Text('Video'),
                      ),
                    ),
                  ],
                  onTap: (index) {
                    if (_isTabAllowed(index)) {
                      return;
                    }
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (_tabController.index != _defaultTabIndex) {
                        _tabController.animateTo(_defaultTabIndex);
                      }
                    });
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );

    appBarPreferredSize ??= appBar.preferredSize;
    return appBar;
  }

  @override
  Widget appleOSLayout(BuildContext context) {
    Widget layout(BuildContext context) {
      return Stack(
        children: [
          TabBarView(
            controller: _tabController,
            children: [
              _buildTab(
                context,
                currentProvider: provider,
                enabled: canPickImages,
                disabledMessage: 'Images are not available in this post.',
              ),
              _buildTab(
                context,
                currentProvider: videosProvider,
                enabled: canPickVideo,
                disabledMessage: 'Video is not available in this post.',
              ),
            ],
          ),
          appBar(context),
        ],
      );
    }

    return ValueListenableBuilder<bool>(
      valueListenable: permissionOverlayDisplay,
      builder: (_, value, child) {
        if (value) {
          return ExcludeSemantics(child: child);
        }
        return child!;
      },
      child: layout(context),
    );
  }

  @override
  Widget androidLayout(BuildContext context) {
    return AssetPickerAppBarWrapper(
      appBar: appBar(context),
      body: TabBarView(
        controller: _tabController,
        children: [
          _buildTab(
            context,
            currentProvider: provider,
            enabled: canPickImages,
            disabledMessage: 'Images are not available in this post.',
          ),
          _buildTab(
            context,
            currentProvider: videosProvider,
            enabled: canPickVideo,
            disabledMessage: 'Video is not available in this post.',
          ),
        ],
      ),
    );
  }

  Widget _buildTab(
    BuildContext context, {
    required DefaultAssetPickerProvider currentProvider,
    required bool enabled,
    required String disabledMessage,
  }) {
    return ChangeNotifierProvider<DefaultAssetPickerProvider>.value(
      value: currentProvider,
      builder: (context, _) {
        final grid = _buildGrid(context);
        if (enabled) {
          return grid;
        }

        return Stack(
          children: [
            IgnorePointer(ignoring: true, child: grid),
            Positioned.fill(
              child: ColoredBox(
                color: theme.canvasColor.withValues(alpha: 0.45),
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: Text(
                      disabledMessage,
                      style: TextStyle(
                        fontSize: 15,
                        color: theme.textTheme.bodyMedium?.color,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildGrid(BuildContext context) {
    return Consumer<DefaultAssetPickerProvider>(
      builder: (context, p, __) {
        final hasAssetsToDisplay = p.hasAssetsToDisplay;
        final shouldBuildSpecialItems =
            assetsGridSpecialItemsFinalized(
              context: context,
              path: p.currentPath?.path,
            ).isNotEmpty;
        final shouldDisplayAssets =
            hasAssetsToDisplay || shouldBuildSpecialItems;

        return AnimatedSwitcher(
          duration: const Duration(milliseconds: 300),
          child:
              shouldDisplayAssets
                  ? Stack(
                    children: [
                      RepaintBoundary(
                        child: Column(
                          children: [
                            Expanded(child: assetsGridBuilder(context)),
                            bottomActionBar(context),
                          ],
                        ),
                      ),
                      pathEntityListBackdrop(context),
                      pathEntityListWidget(context),
                    ],
                  )
                  : loadingIndicator(context),
        );
      },
    );
  }
}

final class _SingleMediaPickerBuilder extends _ProfileGalleryPickerDelegate {
  _SingleMediaPickerBuilder({
    required super.provider,
    required super.initialPermission,
    super.pickerTheme,
    super.textDelegate,
    super.locale,
  });
}
