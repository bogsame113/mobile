/// Whether the feed header and bottom bar should be visible after a scroll
/// update that moved the list from [previousPixels] to [pixels].
bool feedHeaderVisibleAfterScroll({
  required bool isVisible,
  required double pixels,
  required double previousPixels,
  required double maxScrollExtent,
  required double viewportDimension,
}) {
  // At the top of the list, always show
  if (pixels <= 0) return true;

  // Scrolling up or down by more than 15 pixels (threshold for stability)
  if ((pixels - previousPixels).abs() <= 15) return isVisible;

  if (pixels < previousPixels) return true;

  // Hiding makes the list taller by the height of the header and bottom bar.
  // On a short feed that leaves nothing to scroll, so no scroll update could
  // ever show them again. Only hide when there is plenty left to scroll.
  final canHide = maxScrollExtent > viewportDimension;
  return canHide ? false : isVisible;
}
