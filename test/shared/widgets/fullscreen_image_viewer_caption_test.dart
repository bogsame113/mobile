import 'package:bloc_test/bloc_test.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';
import 'package:provider/provider.dart';
import 'package:veryfyd/core/api/api_client.dart';
import 'package:veryfyd/data/provider/user_provider.dart';
import 'package:veryfyd/features/notification/bloc/notification_bloc.dart';
import 'package:veryfyd/features/notification/bloc/notification_event.dart';
import 'package:veryfyd/features/notification/bloc/notification_state.dart';
import 'package:veryfyd/features/reaction/bloc/reaction_bloc.dart';
import 'package:veryfyd/features/reaction/bloc/reaction_event.dart';
import 'package:veryfyd/features/reaction/bloc/reaction_state.dart';
import 'package:veryfyd/shared/image/repositories/image_repository.dart';
import 'package:veryfyd/shared/widgets/fullscreen_image_viewer.dart';

class _MockApiClient extends Mock implements ApiClient {}

class _MockNotificationBloc
    extends MockBloc<NotificationEvent, NotificationState>
    implements NotificationBloc {}

class _MockReactionBloc extends MockBloc<ReactionEvent, ReactionState>
    implements ReactionBloc {}

Widget _host(Widget child) {
  final notificationBloc = _MockNotificationBloc();
  whenListen(
    notificationBloc,
    const Stream<NotificationState>.empty(),
    initialState: NotificationInitialState(),
  );
  final reactionBloc = _MockReactionBloc();
  whenListen(
    reactionBloc,
    const Stream<ReactionState>.empty(),
    initialState: ReactionInitialState(),
  );
  return MultiProvider(
    providers: [
      ChangeNotifierProvider<UserProvider>(create: (_) => UserProvider()),
      BlocProvider<NotificationBloc>.value(value: notificationBloc),
      BlocProvider<ReactionBloc>.value(value: reactionBloc),
    ],
    child: MaterialApp(home: child),
  );
}

void main() {
  setUp(() {
    final getIt = GetIt.instance;
    if (getIt.isRegistered<ApiClient>()) getIt.unregister<ApiClient>();
    final api = _MockApiClient();
    when(
      () => api.get(any(), queryParameters: any(named: 'queryParameters')),
    ).thenAnswer((_) => Future.error(Exception('offline')));
    getIt.registerSingleton<ApiClient>(api);
    getIt.registerSingleton<ImageRepository>(ImageRepository(apiClient: api));
  });

  tearDown(() {
    GetIt.instance.reset();
  });

  final longCaption = List.filled(40, 'veryfyd caption words').join(' ');

  Future<void> pumpViewer(WidgetTester tester, String caption) async {
    await tester.pumpWidget(
      _host(
        FullScreenImageViewer(
          profilePicFileId: 'user-1/photo.jpg',
          imageUrl: 'https://example.com/photo.jpg',
          authorId: 'author-1',
          authorName: 'Marianne Roberts',
          content: caption,
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
  }

  testWidgets('a long caption is one line with See more', (tester) async {
    await pumpViewer(tester, longCaption);

    final text = tester.widget<Text>(find.text(longCaption));
    expect(text.maxLines, 1);
    expect(find.text('See more'), findsOneWidget);
  });

  testWidgets('See more opens the full caption and See less closes it', (
    tester,
  ) async {
    // Short enough that the expanded text stays inside the caption card.
    await pumpViewer(tester, List.filled(6, 'veryfyd caption words').join(' '));

    await tester.tap(find.text('See more'));
    await tester.pump();
    expect(find.text('See more'), findsNothing);
    expect(find.textContaining('See less', findRichText: true), findsOneWidget);

    await tester.tap(find.textContaining('See less', findRichText: true));
    await tester.pump();
    expect(find.text('See more'), findsOneWidget);
  });

  testWidgets('a short caption has no See more', (tester) async {
    await pumpViewer(tester, 'Short one');

    expect(find.text('Short one'), findsOneWidget);
    expect(find.text('See more'), findsNothing);
  });
}
