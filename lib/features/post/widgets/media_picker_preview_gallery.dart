import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

enum MediaPickerPreviewType { image, video }

class MediaPickerPreviewItem {
  const MediaPickerPreviewItem({
    required this.id,
    required this.type,
    required this.media,
    this.onRemove,
    this.onTap,
    this.uploadProgress,
    this.createdAt,
    this.monthLabel,
  });

  final String id;
  final MediaPickerPreviewType type;
  final Widget media;
  final VoidCallback? onRemove;
  final VoidCallback? onTap;
  final double? uploadProgress;
  final DateTime? createdAt;
  final String? monthLabel;
}

class MediaPickerPreviewGallery extends StatelessWidget {
  const MediaPickerPreviewGallery({
    super.key,
    required this.items,
    this.chunkSize = 6,
    this.gap = 10,
    this.radius = 22,
    this.showMonthHeaders = true,
    this.topRowHeightFactor = 0.74,
    this.bottomRowHeightFactor = 0.44,
    this.minTopRowHeight = 220,
    this.maxTopRowHeight = 340,
    this.minBottomRowHeight = 92,
    this.maxBottomRowHeight = 150,
  });

  final List<MediaPickerPreviewItem> items;
  final int chunkSize;
  final double gap;
  final double radius;
  final bool showMonthHeaders;
  final double topRowHeightFactor;
  final double bottomRowHeightFactor;
  final double minTopRowHeight;
  final double maxTopRowHeight;
  final double minBottomRowHeight;
  final double maxBottomRowHeight;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) {
      return const SizedBox.shrink();
    }

    if (!showMonthHeaders) {
      return Column(children: _buildChunkSections(monthItems: items));
    }

    final groupedByMonth = _groupItemsByMonth(items);
    final monthSections = <Widget>[];

    for (final entry in groupedByMonth.entries) {
      monthSections.add(
        Padding(
          padding: const EdgeInsets.fromLTRB(2, 6, 2, 12),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Text(
              entry.key,
              style: TextStyle(
                color: Theme.of(context).textTheme.titleLarge?.color,
                fontSize: 20,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
      );

      monthSections.addAll(_buildChunkSections(monthItems: entry.value));
      monthSections.add(const SizedBox(height: 22));
    }

    return Column(children: monthSections);
  }

  DateTime _resolveItemDate(MediaPickerPreviewItem item) {
    return item.createdAt ?? DateTime.now();
  }

  Map<String, List<MediaPickerPreviewItem>> _groupItemsByMonth(
    List<MediaPickerPreviewItem> allItems,
  ) {
    final sortedItems = List<MediaPickerPreviewItem>.from(allItems)
      ..sort((a, b) {
        final byDate = _resolveItemDate(b).compareTo(_resolveItemDate(a));
        if (byDate != 0) return byDate;
        return a.id.compareTo(b.id);
      });

    final grouped = <String, List<MediaPickerPreviewItem>>{};
    for (final item in sortedItems) {
      final createdAt = _resolveItemDate(item);
      final label =
          item.monthLabel?.trim().isNotEmpty == true
              ? item.monthLabel!.trim()
              : DateFormat('MMMM yyyy').format(createdAt);
      grouped.putIfAbsent(label, () => <MediaPickerPreviewItem>[]).add(item);
    }
    return grouped;
  }

  List<Widget> _buildChunkSections({
    required List<MediaPickerPreviewItem> monthItems,
  }) {
    final sections = <Widget>[];
    for (var start = 0; start < monthItems.length; start += chunkSize) {
      final end =
          (start + chunkSize < monthItems.length)
              ? start + chunkSize
              : monthItems.length;
      final chunk = monthItems.sublist(start, end);

      sections.add(_buildChunk(chunk: chunk, chunkStartIndex: start));

      if (end < monthItems.length) {
        sections.add(SizedBox(height: gap + 2));
      }
    }
    return sections;
  }

  Widget _buildChunk({
    required List<MediaPickerPreviewItem> chunk,
    required int chunkStartIndex,
  }) {
    const columns = 3;
    final rowCount = (chunk.length / columns).ceil();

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
            itemCount: chunk.length,
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: columns,
              crossAxisSpacing: gap,
              mainAxisSpacing: gap,
              childAspectRatio: 1,
            ),
            itemBuilder: (context, index) {
              return _buildTile(
                chunk[index],
                index: chunkStartIndex + index,
                borderRadius: BorderRadius.circular(radius),
              );
            },
          ),
        );
      },
    );
  }

  Widget _buildTile(
    MediaPickerPreviewItem item, {
    required int index,
    required BorderRadius borderRadius,
  }) {
    Widget body = Stack(
      key: ValueKey<String>('media_picker_preview_${item.id}_$index'),
      fit: StackFit.expand,
      children: [
        item.media,
        if (item.type == MediaPickerPreviewType.video)
          IgnorePointer(
            child: ColoredBox(color: Colors.black.withValues(alpha: 0.14)),
          ),
        if (item.type == MediaPickerPreviewType.video)
          const Positioned(
            left: 8,
            bottom: 8,
            child: IgnorePointer(
              child: SizedBox(
                width: 34,
                height: 34,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: Color.fromRGBO(255, 255, 255, 0.48),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.play_arrow_rounded,
                    color: Colors.black87,
                    size: 18,
                  ),
                ),
              ),
            ),
          ),
        if (item.type == MediaPickerPreviewType.video)
          const IgnorePointer(
            child: Center(
              child: SizedBox(
                width: 58,
                height: 58,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: Color.fromRGBO(255, 255, 255, 0.88),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.play_arrow_rounded,
                    color: Colors.black87,
                    size: 34,
                  ),
                ),
              ),
            ),
          ),
        if (item.uploadProgress != null &&
            item.uploadProgress! > 0 &&
            item.uploadProgress! < 1)
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: LinearProgressIndicator(
              value: item.uploadProgress,
              minHeight: 3,
              backgroundColor: Colors.black.withValues(alpha: 0.25),
            ),
          ),
        if (item.onRemove != null)
          Positioned(
            top: 8,
            right: 8,
            child: Material(
              color: Colors.black54,
              shape: const CircleBorder(),
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: item.onRemove,
                child: const Padding(
                  padding: EdgeInsets.all(4),
                  child: Icon(Icons.close, color: Colors.white, size: 16),
                ),
              ),
            ),
          ),
      ],
    );

    body = ClipRRect(borderRadius: borderRadius, child: body);

    if (item.onTap != null) {
      body = GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: item.onTap,
        child: body,
      );
    }

    return body;
  }
}
