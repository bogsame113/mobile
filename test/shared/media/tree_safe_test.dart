import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:veryfyd/shared/media/tree_safe.dart';

class _Listener extends StatefulWidget {
  const _Listener({required this.notifier, required this.guarded});

  final ValueNotifier<int> notifier;
  final bool guarded;

  @override
  State<_Listener> createState() => _ListenerState();
}

class _ListenerState extends State<_Listener> {
  int seen = 0;

  @override
  void initState() {
    super.initState();
    widget.notifier.addListener(_onChanged);
  }

  void _onChanged() {
    if (widget.guarded && isWidgetTreeBusy) {
      runAfterFrame(() {
        if (mounted) _onChanged();
      });
      return;
    }
    setState(() => seen = widget.notifier.value);
  }

  @override
  void dispose() {
    widget.notifier.removeListener(_onChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Text('seen $seen');
}

/// Hands over to the notifier from its own dispose, as a feed card that
/// scrolls away hands the video focus on.
class _Leaver extends StatefulWidget {
  const _Leaver({required this.notifier});

  final ValueNotifier<int> notifier;

  @override
  State<_Leaver> createState() => _LeaverState();
}

class _LeaverState extends State<_Leaver> {
  @override
  void dispose() {
    widget.notifier.value = 7;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

void main() {
  Future<void> run(WidgetTester tester, {required bool guarded}) async {
    final notifier = ValueNotifier<int>(0);
    Widget app({required bool showLeaver}) => MaterialApp(
      home: Column(
        children: [
          _Listener(notifier: notifier, guarded: guarded),
          if (showLeaver) _Leaver(notifier: notifier),
        ],
      ),
    );

    await tester.pumpWidget(app(showLeaver: true));
    await tester.pumpWidget(app(showLeaver: false));
    await tester.pump();
  }

  testWidgets('an unguarded listener fails while the tree is locked', (
    tester,
  ) async {
    await run(tester, guarded: false);
    expect(tester.takeException(), isNotNull);
  });

  testWidgets('a guarded listener applies the change after the frame', (
    tester,
  ) async {
    await run(tester, guarded: true);
    expect(tester.takeException(), isNull);
    expect(find.text('seen 7'), findsOneWidget);
  });

  testWidgets('outside a frame the change applies at once', (tester) async {
    final notifier = ValueNotifier<int>(0);
    await tester.pumpWidget(
      MaterialApp(home: _Listener(notifier: notifier, guarded: true)),
    );
    expect(isWidgetTreeBusy, isFalse);
    notifier.value = 3;
    await tester.pump();
    expect(find.text('seen 3'), findsOneWidget);
  });
}
