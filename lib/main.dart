import 'dart:async';
import 'dart:io';

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:get_it/get_it.dart';
import 'package:image_picker_android/image_picker_android.dart';
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';
import 'package:provider/provider.dart';
import 'package:safe_text/safe_text.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:veryfyd/data/provider/user_provider.dart';
import 'package:veryfyd/features/profile/pages/user_profile_view.dart';
import 'core/api/api_client.dart';
import 'core/config/environment.dart';
import 'core/config/runtime_flags.dart';
import 'core/services/theme_service.dart';
import 'core/services/deep_link_service.dart';
import 'core/services/deferred_session_work.dart';
import 'core/services/connection_request_stream_service.dart';
import 'core/services/app_route_tracker.dart';
import 'core/services/session_activity_service.dart';
import 'core/widgets/activity_detector.dart';
import 'core/services/global_route_observer.dart';
import 'core/services/crash_reporter.dart';
import 'core/services/frame_jank_reporter.dart';
import 'core/services/screen_frame_tag.dart';
import 'core/constants/colors.dart';
import 'core/constants/app_theme.dart';
import 'core/utils/system_ui_utils.dart';
import 'data/repositories/auth_repository.dart';
import 'data/repositories/email_verification_repository.dart';
import 'data/repositories/registration_repository.dart';
import 'features/auth/bloc/auth_bloc.dart';
import 'features/announcement/widgets/announcement_host.dart';
import 'features/auth/bloc/auth_event.dart';
import 'features/auth/bloc/auth_state.dart';
import 'features/auth/bloc/email_verification_bloc.dart';
import 'features/auth/bloc/registration_bloc.dart';
import 'features/auth/pages/login_page.dart';
import 'features/auth/pages/register_page.dart';
import 'features/auth/pages/reset_password_page.dart';
import 'features/auth/widgets/session_expired_dialog.dart';
import 'features/home/pages/home_page.dart';
import 'features/post/repositories/post_repository.dart';
import 'features/post/bloc/post_bloc.dart';
import 'features/post/bloc/post_creation_bloc.dart';
import 'features/post/pages/create_post_page.dart';
import 'features/post/pages/edit_post_page.dart';
import 'features/post/models/post_model.dart';
import 'features/comment/repositories/comment_repository.dart';
import 'features/comment/bloc/comment_bloc.dart';
import 'features/comment/widgets/comments_widget.dart';
import 'features/reaction/repositories/reaction_repository.dart';
import 'features/reaction/bloc/reaction_bloc.dart';
import 'features/connection/blocs/connections_bloc.dart';
import 'features/connection/repositories/invite_link_repository.dart';
import 'features/connection/services/pending_invite_service.dart';
import 'features/connection/services/invite_link_coordinator.dart';
import 'features/auth/services/signup_invite_coordinator.dart';
import 'features/connection/pages/invite_preview_page.dart';
import 'features/group/pages/groups_page.dart';
import 'features/group/repositories/group_repository.dart';
import 'features/profile/repositories/profile_repository.dart';
import 'features/profile/utils/pending_profile_link.dart';
import 'features/profile/utils/profile_link_resolver.dart';
import 'core/api/session_cleanup.dart';
import 'features/profile/repositories/prefetched_profile_repository.dart';
import 'data/models/user_full_profile.dart';
import 'features/auth/utils/auth_capability_helper.dart';
import 'features/notification/repositories/notification_repository.dart';
import 'features/notification/bloc/notification_bloc.dart';
import 'features/notification/pages/notifications_page.dart';
import 'core/services/notification_stream_service.dart';
import 'core/services/device_push_service.dart';
import 'features/search/repositories/search_repository.dart';
import 'features/search/services/recent_searches_service.dart';
import 'features/search/pages/search_page.dart';
import 'features/legal/pages/privacy_policy_page.dart';
import 'features/legal/pages/terms_and_conditions_page.dart';
import 'features/legal/pages/eula_page.dart';
import 'features/minor_accounts/pages/manage_children_page.dart';
import 'features/minor_accounts/repositories/minor_accounts_repository.dart';
import 'shared/image/repositories/image_repository.dart';
import 'shared/widgets/global_in_app_notification_overlay.dart';

final getIt = GetIt.instance;
final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();
final AppRouteTracker appRouteTracker = AppRouteTracker();

/// Warm up shaders to eliminate first-frame jank
Future<void> _warmUpShaders() async {
  // Avoid blocking app startup in release/profile builds on real devices.
  if (kReleaseMode || kProfileMode) {
    return;
  }

  // Keep warm-up lightweight in debug only.
  if (SchedulerBinding.instance.schedulerPhase != SchedulerPhase.idle) {
    await SchedulerBinding.instance.endOfFrame;
  }
}

/// Firebase from the committed native config (google-services.json /
/// GoogleService-Info.plist). A build without them only loses Firebase
/// features; startup continues. Crash reporting starts here so startup
/// errors are caught too (a debug build switches it off instead).
Future<void> _initFirebase() async {
  try {
    await Firebase.initializeApp();
    await CrashReporter.install();
  } catch (error) {
    debugPrint('Firebase not initialised: $error');
  }
}

/// Starts the per-screen frame reporter once the saved switches are known. The
/// first screen can mount before that, so the reporter starts with the screen
/// that already owns the tag.
void _startFrameReporter() {
  if (kDebugMode || Firebase.apps.isEmpty) return;
  if (!RuntimeFlags.isEnabled(RuntimeFlags.frameTelemetry)) return;
  FrameJankReporter.instance ??=
      FrameJankReporter(sink: firebasePerformanceSink)
        ..screen = ScreenFrameTag.current
        ..start();
}

class MissingEnvironmentApp extends StatelessWidget {
  const MissingEnvironmentApp({super.key, required this.missingKeys});

  final List<String> missingKeys;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Veryfyd',
      home: Scaffold(
        backgroundColor: Colors.white,
        body: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24.0),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                const Icon(
                  Icons.warning_amber_rounded,
                  size: 64,
                  color: Colors.orange,
                ),
                const SizedBox(height: 16),
                const Text(
                  'Configuration Required',
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 12),
                Text(
                  'Please provide the following environment variables in your .env file:',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.grey[700], fontSize: 16),
                ),
                const SizedBox(height: 12),
                ...missingKeys.map(
                  (key) => Text(
                    'â€¢ $key',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                const SizedBox(height: 24),
                const Text(
                  'Update the .env file using .env.example as a guide, then restart the app.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.grey),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

void setupDependencies() {
  // Register services
  getIt.registerLazySingleton<ApiClient>(
    () => ApiClient(
      onLogoutMessage: (errorType, errorMessage) {
        final context = navigatorKey.currentContext;
        if (context == null) return;
        // Close any active text input connection before the auth state
        // change swaps the widget tree, otherwise the outgoing screen's
        // field and this dialog can race to show the keyboard and trip
        // TextInput's "Attempted to show while another instance was still
        // visible" assertion.
        FocusManager.instance.primaryFocus?.unfocus();
        final isIdle = errorType == RefreshErrorType.idleTimeout;
        showDialog(
          context: context,
          builder:
              (_) => SessionExpiredDialog(
                title: isIdle ? 'Signed out' : 'Session Expired',
                message:
                    isIdle
                        ? 'You were signed out due to inactivity. Please sign in again.'
                        : 'Your session has expired. Please log in again.',
              ),
        );
      },
    ),
  );
  getIt.registerLazySingleton<ConnectionRequestStreamService>(
    () => ConnectionRequestStreamService(apiClient: getIt<ApiClient>()),
  );

  // Session activity reporter (idle-logout): pings /auth/activity on genuine interaction
  getIt.registerLazySingleton<SessionActivityService>(
    () => SessionActivityService(
      apiClient: getIt<ApiClient>(),
      isAuthRoute: () {
        final route = appRouteTracker.currentRouteName.value;
        return route == '/login' ||
            route == '/register' ||
            route == '/reset-password';
      },
    ),
  );

  // Register repositories
  getIt.registerLazySingleton<AuthRepository>(
    () => AuthRepository(apiClient: getIt<ApiClient>()),
  );

  // Register registration repository
  getIt.registerLazySingleton<RegistrationRepository>(
    () => RegistrationRepository(apiClient: getIt<ApiClient>()),
  );

  // Register email verification repository
  getIt.registerLazySingleton<EmailVerificationRepository>(
    () => EmailVerificationRepository(apiClient: getIt<ApiClient>()),
  );

  // Register Minor Accounts repository
  getIt.registerLazySingleton<MinorAccountsRepository>(
    () => MinorAccountsRepository(apiClient: getIt<ApiClient>()),
  );

  // Register Post repository
  getIt.registerLazySingleton<PostRepository>(
    () => PostRepository(apiClient: getIt<ApiClient>()),
  );

  // Register Image repository
  getIt.registerLazySingleton<ImageRepository>(
    () => ImageRepository(apiClient: getIt<ApiClient>()),
  );

  // Register Comment repository
  getIt.registerLazySingleton<CommentRepository>(
    () => CommentRepository(apiClient: getIt<ApiClient>()),
  );

  // Register Reaction repository
  getIt.registerLazySingleton<ReactionRepository>(
    () => ReactionRepository(apiClient: getIt<ApiClient>()),
  );

  // Register Profile repository
  getIt.registerLazySingleton<ProfileRepository>(
    () => ProfileRepository(apiClient: getIt<ApiClient>()),
  );

  // Register Invite Link repository
  getIt.registerLazySingleton<InviteLinkRepository>(
    () => InviteLinkRepository(apiClient: getIt<ApiClient>()),
  );

  // Register inbound invite deep-link plumbing
  getIt.registerLazySingleton<DeepLinkService>(() => DeepLinkService());
  getIt.registerLazySingleton<PendingInviteService>(
    () => PendingInviteService(),
  );

  // Register Notification repository and stream service
  getIt.registerLazySingleton<NotificationRepository>(
    () => NotificationRepository(apiClient: getIt<ApiClient>()),
  );
  getIt.registerLazySingleton<NotificationStreamService>(
    () => NotificationStreamService(apiClient: getIt<ApiClient>()),
  );
  getIt.registerLazySingleton<DevicePushService>(
    () => DevicePushService(
      apiClient: getIt<ApiClient>(),
      navigatorKey: navigatorKey,
    ),
  );

  // Register BLoCs
  getIt.registerFactory<AuthBloc>(
    () => AuthBloc(
      authRepository: getIt<AuthRepository>(),
      beforeLogout: getIt<DevicePushService>().unregisterBeforeLogout,
    ),
  );

  // Register Registration BLoC
  getIt.registerFactory<RegistrationBloc>(
    () => RegistrationBloc(
      registrationRepository: getIt<RegistrationRepository>(),
    ),
  );

  // Register email verification BLoC
  getIt.registerFactory<EmailVerificationBloc>(
    () =>
        EmailVerificationBloc(repository: getIt<EmailVerificationRepository>()),
  );

  // Register Connections BLoC
  getIt.registerFactory<ConnectionsBloc>(() => ConnectionsBloc());

  // Register Post BLoC
  getIt.registerFactory<PostBloc>(
    () => PostBloc(
      postRepository: getIt<PostRepository>(),
      groupRepository: GroupRepository(apiClient: getIt<ApiClient>()),
    ),
  );

  // Register Post creation BLoC (upload + create flow)
  getIt.registerFactory<PostCreationBloc>(
    () => PostCreationBloc(postRepository: getIt<PostRepository>()),
  );

  // Register Comment BLoC
  getIt.registerFactory<CommentBloc>(
    () => CommentBloc(commentRepository: getIt<CommentRepository>()),
  );

  // Register Reaction BLoC
  getIt.registerFactory<ReactionBloc>(
    () => ReactionBloc(reactionRepository: getIt<ReactionRepository>()),
  );

  // Register Notification BLoC
  getIt.registerFactory<NotificationBloc>(
    () => NotificationBloc(
      notificationRepository: getIt<NotificationRepository>(),
      notificationStreamService: getIt<NotificationStreamService>(),
    ),
  );

  // Register Search service and repository
  getIt.registerLazySingleton<RecentSearchesService>(
    () => RecentSearchesService(),
  );
  getIt.registerLazySingleton<SearchRepository>(
    () => SearchRepository(apiClient: getIt<ApiClient>()),
  );
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // The word lists and the saved theme are read while Firebase starts and the
  // environment file is loaded, not after them. Both are still awaited before
  // the first frame, so nothing is checked or drawn before it is ready. They
  // touch neither Firebase nor the crash reporter. `ignore()` only stops an
  // early failure from being reported as unhandled before it is awaited below;
  // the await still throws it, as before.
  final textFilterReady = SafeTextFilter.init(
    languages: [Language.english, Language.filipino],
  )..ignore();
  final themeReady = ThemeService.instance.initialize()..ignore();
  await _initFirebase();
  // Saved switches for background features; the defaults apply until read.
  // The frame reporter needs Firebase, so it starts once that is up and the
  // flags are read.
  unawaited(RuntimeFlags.load().then((_) => _startFrameReporter()));

  // Set up global error handler to suppress known GIF cache errors
  FlutterError.onError = (FlutterErrorDetails details) {
    // Filter out the known "Bad state: Future already completed" error from GIF loading
    if (details.exception is StateError &&
        details.exception.toString().contains('Future already completed')) {
      // Silently ignore - this is a known issue with animated GIFs in flutter_cache_manager
      return;
    }
    // For all other errors, use default error handler
    // (CrashReporter presents the error itself, then reports it)
    CrashReporter.recordFlutterError(details);
  };

  // Load environment variables from .env file
  // This must complete before initializing dependencies that use environment configuration
  try {
    await dotenv.load();
  } catch (e) {
    try {
      await Future.wait([textFilterReady, themeReady]);
    } catch (_) {
      // The screen that says what is missing is shown either way.
    }
    runApp(
      const MissingEnvironmentApp(missingKeys: ['API_BASE_URL or API_URL']),
    );
    return;
  }

  var apiBaseUrl =
      dotenv.env['API_BASE_URL']?.trim() ?? dotenv.env['API_URL']?.trim() ?? '';
  final notificationServiceUrl =
      dotenv.env['NOTIFICATION_SERVICE_URL']?.trim() ?? '';

  // Fallback for local development: auto-detect the right localhost URL
  if (apiBaseUrl.isEmpty) {
    apiBaseUrl =
        Platform.isAndroid
            ? 'http://10.0.2.2:18080/v1'
            : 'http://localhost:18080/v1';
  }

  Environment.initialize(
    apiBaseUrl: apiBaseUrl,
    notificationServiceUrl: notificationServiceUrl,
  );

  // Setup dependency injection
  setupDependencies();

  // Theme service and text filter were started at the top of main().
  await Future.wait([textFilterReady, themeReady]);

  // Configure system UI (status bar, navigation bar)
  SystemUIUtils.configureSystemUI();

  // Configure Android Photo Picker for better limit enforcement
  final ImagePickerPlatform imagePickerImplementation =
      ImagePickerPlatform.instance;
  if (imagePickerImplementation is ImagePickerAndroid) {
    imagePickerImplementation.useAndroidPhotoPicker = true;
  }

  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => UserProvider()),
        ChangeNotifierProvider.value(value: ThemeService.instance),
      ],
      child: const VeryfydApp(),
    ),
  );

  // Never block first frame with warm-up work.
  _warmUpShaders();
}

class VeryfydApp extends StatefulWidget {
  const VeryfydApp({super.key});

  @override
  State<VeryfydApp> createState() => _VeryfydAppState();
}

class _VeryfydAppState extends State<VeryfydApp> {
  late final InviteLinkCoordinator _inviteCoordinator;
  bool _inviteResumeScheduled = false;
  StreamSubscription<String>? _inviteTokenSubscription;
  late final SignupInviteCoordinator _signupInviteCoordinator;
  StreamSubscription<String>? _signupInviteSubscription;
  late final InviteLinkCoordinator _profileLinkCoordinator;
  final PendingProfileLink _pendingProfileLink = PendingProfileLink();
  final ProfileLinkTracker _profileLinkTracker = ProfileLinkTracker();
  bool _wasAuthenticated = false;
  StreamSubscription<String>? _profileLinkSubscription;

  /// What does not decide what the first feed screen shows, started once after
  /// sign-in: the presence beat, the notification stream (whose connect also
  /// reads the unread count) and the push permission/token. Each has its own
  /// switch or guard (RuntimeFlags.notificationStream, DevicePushService) and
  /// stops at sign-out as before. Expected calls per sign-in: one presence
  /// POST, one stream GET and one unread-count GET, all after the delay.
  late final DeferredSessionWork _afterSignIn = DeferredSessionWork(
    tasks: [
      () => getIt<NotificationStreamService>().startStream(),
      () => getIt<DevicePushService>().onAuthenticated(),
    ],
  );

  @override
  void initState() {
    super.initState();
    // FCM is optional; initialize after the navigator is attached so cold-start
    // notification taps can safely be deferred until auth is ready.
    // Not in the first frames: the splash and login screens are still being
    // drawn then. A launching notification is kept by FCM until read.
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await Future<void>.delayed(const Duration(seconds: 1));
      if (mounted) unawaited(getIt<DevicePushService>().initialize());
    });
    // Listen to theme changes and update system UI
    ThemeService.instance.addListener(_onThemeChanged);
    // Treat navigation as user activity for idle-logout tracking.
    appRouteTracker.currentRouteName.addListener(_onRouteChanged);

    // Inbound invite deep links: the coordinator decides whether to open the
    // Preview now or defer the token through auth. Its resumeAfterAuth() is
    // driven from the root-level AuthBloc listener in build() so it survives
    // the login-page re-mount (see root-router re-mount gotcha).
    _inviteCoordinator = InviteLinkCoordinator(
      pending: getIt<PendingInviteService>(),
      openPreview: _openInvitePreview,
    );
    // Cold start: resolve the launching link after the first frame so the
    // navigator (navigatorKey) is attached before we try to route.
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _handleInitialInviteLink(),
    );
    // Warm resume: links received while the app is already running.
    _inviteTokenSubscription = getIt<DeepLinkService>()
        .inviteTokenStream()
        .listen(_handleInviteToken);

    // Signup links (registration invitation QR): open Register with the code
    // prefilled when logged out. The stream also carries the cold-start link.
    _signupInviteCoordinator = SignupInviteCoordinator(
      openRegister: _openRegisterWithInvite,
    );
    _signupInviteSubscription = getIt<DeepLinkService>()
        .signupInviteCodeStream()
        .listen(_handleSignupInviteCode);

    // Profile links from VChat (sender name/picture tap). Same open-now or
    // defer-through-auth decision as invites, with its own pending slot so a
    // deferred profile and a deferred invite never overwrite each other. The
    // stream also carries the cold-start link.
    // Runs on logout and on an expired session alike; the latter never
    // reaches the AuthBloc listener below.
    SessionCleanup.register(_pendingProfileLink.endSession);
    _profileLinkCoordinator = InviteLinkCoordinator(
      pending: _pendingProfileLink,
      openPreview: (userId) => unawaited(_openProfileFromLink(userId)),
    );
    _profileLinkSubscription = getIt<DeepLinkService>()
        .profileUserIdStream()
        .listen(_handleProfileLink);
  }

  Future<void> _handleProfileLink(String userId) async {
    final signedIn = await _isSignedIn();
    if (!mounted) return;
    _profileLinkCoordinator.handleIncomingToken(
      userId,
      isAuthenticated: signedIn,
    );
    // Sign-in may have finished (and resumed) while the session was read:
    // don't leave the link waiting for the next one.
    if (!signedIn) await _resumeIfSignedIn();
  }

  /// Opens a link left pending although the user is signed in by now.
  Future<void> _resumeIfSignedIn() async {
    if (!mounted || !await _isSignedIn()) return;
    final userId = _pendingProfileLink.hasPending
        ? _pendingProfileLink.consume()
        : null;
    if (userId != null) unawaited(_openProfileFromLink(userId));
  }

  /// AuthBloc alone can still say authenticated after a session expiry (see
  /// [_hasStoredSession]), so the stored tokens must agree too.
  Future<bool> _isSignedIn() async =>
      _isAuthenticated() && await _hasStoredSession();

  Future<void> _handleSignupInviteCode(String code) async {
    final hasStoredSession = await _hasStoredSession();
    if (!mounted) return;
    _signupInviteCoordinator.handleIncomingCode(
      code,
      _currentAuthState(),
      hasStoredSession: hasStoredSession,
    );
  }

  /// Session expiry clears the stored tokens and routes to /login without
  /// updating AuthBloc, so the tokens (not the bloc state) say whether the
  /// user is really still signed in. Same keys and check as ApiClient.
  Future<bool> _hasStoredSession() async {
    final prefs = await SharedPreferences.getInstance();
    final hasAccessToken = prefs.getString('access_token')?.trim().isNotEmpty ?? false;
    final hasRefreshToken = prefs.getString('refresh_token')?.trim().isNotEmpty ?? false;
    return hasAccessToken || hasRefreshToken;
  }

  @override
  void dispose() {
    _afterSignIn.cancel();
    ThemeService.instance.removeListener(_onThemeChanged);
    appRouteTracker.currentRouteName.removeListener(_onRouteChanged);
    _inviteTokenSubscription?.cancel();
    _signupInviteSubscription?.cancel();
    _profileLinkSubscription?.cancel();
    super.dispose();
  }

  Future<void> _handleInitialInviteLink() async {
    final token = await getIt<DeepLinkService>().getInitialInviteToken();
    if (!mounted || token == null) return;
    await _handleInviteToken(token);
  }

  Future<void> _handleInviteToken(String token) async {
    // Session expiry clears the tokens and shows /login without changing
    // AuthBloc, so the tokens decide too: a link arriving on that login page
    // waits for the next sign-in like any other. So does one arriving while a
    // resume is scheduled, which then opens the newest link only.
    final hasStoredSession = await _hasStoredSession();
    if (!mounted) return;
    _inviteCoordinator.handleIncomingToken(
      token,
      isAuthenticated:
          hasStoredSession && _isAuthenticated() && !_inviteResumeScheduled,
    );
  }

  /// Reads the live AuthBloc state through the navigator's context, which sits
  /// below the AuthBloc provider. Treats a not-yet-attached navigator or a
  /// not-yet-resolved auth state as unauthenticated, so the token defers and
  /// the root-level listener resumes it once AuthAuthenticatedState arrives.
  bool _isAuthenticated() {
    final context = navigatorKey.currentContext;
    if (context == null) return false;
    return context.read<AuthBloc>().state is AuthAuthenticatedState;
  }

  void _openInvitePreview(String token) {
    navigatorKey.currentState?.pushNamed('/invite-preview', arguments: token);
  }

  /// Same navigator-context read as [_isAuthenticated]; a not-yet-attached
  /// navigator counts as still resolving, so the code defers.
  AuthState _currentAuthState() {
    final context = navigatorKey.currentContext;
    if (context == null) return AuthInitialState();
    return context.read<AuthBloc>().state;
  }

  /// Clears whatever is stacked above the logged-out login screen (including
  /// an already-open Register) so exactly one Register, carrying [code], is
  /// shown. Stops at a pushed '/login' too: after logout/deactivate that route
  /// can sit above a stale plain HomePage, which back must not reveal.
  void _openRegisterWithInvite(String code) {
    navigatorKey.currentState?.pushNamedAndRemoveUntil(
      '/register',
      (route) => route.isFirst || route.settings.name == '/login',
      arguments: code,
    );
  }

  /// Opens the existing profile page for [userId] with the same providers and
  /// the same capability/verification gate the in-app profile entry points
  /// (post author, comment author) apply. Private/minor profiles still resolve
  /// to the locked card: the backend's answer to the access check (reused by
  /// the page) carries the private flag, as the page's own fetch would.
  ///
  /// The signed-in profile is fetched fresh (and written back to
  /// [UserProvider]) rather than read from
  /// [UserProvider]: on a cold start the link resumes before HomePage has
  /// loaded it, and after an account switch it can still hold the previous
  /// user.
  Future<void> _openProfileFromLink(String userId) async {
    // A sign-out, or a newer link stored, during the checks below changes
    // the generation: the result then belongs to a session that is over.
    final generation = _pendingProfileLink.generation;
    final ticket = _profileLinkTracker.begin(userId, generation);
    if (ticket == null) return;
    try {
      await _resolveAndOpenProfile(userId, ticket, generation);
    } finally {
      _profileLinkTracker.end(ticket);
    }
  }

  Future<void> _resolveAndOpenProfile(
    String userId,
    int ticket,
    int generation,
  ) async {
    final profileRepository = getIt<ProfileRepository>();
    // Stale once a newer link began or the session changed.
    bool isCurrent() =>
        _profileLinkTracker.isLatest(ticket) &&
        generation == _pendingProfileLink.generation;
    UserFullProfile? viewedProfile;
    final outcome = await ProfileLinkResolver(
      loadCurrentUser: profileRepository.getFullProfile,
      checkAccess: (userId) async {
        final result = await profileRepository.checkProfileAccess(userId);
        viewedProfile = result.profile;
        return result.access;
      },
      isSignedIn: _isSignedIn,
      // The profile page reads the signed-in user from UserProvider, which may
      // not be loaded yet (cold start) or may still hold a previous account.
      onCurrentUser: (currentUser) {
        // Never write a previous account's profile after a switch.
        if (!isCurrent()) return;
        final context = navigatorKey.currentContext;
        if (context == null || !context.mounted) return;
        try {
          context.read<UserProvider>().setUser(currentUser);
        } on ProviderNotFoundException {
          // No UserProvider in scope; the page falls back to its own fetch.
        }
      },
      canView: ({required bool isOwn}) {
        final context = navigatorKey.currentContext;
        if (context == null || !context.mounted) return false;
        return AuthCapabilityHelper.hasAccess(
          context,
          (capabilities) =>
              isOwn
                  ? capabilities.canViewOwnProfile
                  : capabilities.canViewOtherProfiles,
        );
      },
    ).resolve(userId);

    // A newer link wins; a link from a session that ended is dropped.
    if (!isCurrent()) return;
    // The session ended mid-check: the login screen is showing, and the next
    // sign-in may be another account, so the link is dropped.
    if (outcome == ProfileLinkOutcome.signedOut) return;
    final context = navigatorKey.currentContext;
    if (!mounted || context == null || !context.mounted) return;
    final message = switch (outcome) {
      ProfileLinkOutcome.open || ProfileLinkOutcome.signedOut => null,
      ProfileLinkOutcome.failed =>
        "Couldn't open this profile. Please try again.",
      ProfileLinkOutcome.ownNotAllowed =>
        'Your account does not currently allow viewing your own profile.',
      ProfileLinkOutcome.notAllowed =>
        'Your account does not currently allow viewing other profiles.',
      ProfileLinkOutcome.needsVerification =>
        'Please verify your account to view other profiles.',
      ProfileLinkOutcome.unavailable => "This profile isn't available.",
    };
    if (message != null) {
      ScaffoldMessenger.maybeOf(
        context,
      )?.showSnackBar(SnackBar(content: Text(message)));
      return;
    }

    navigatorKey.currentState?.push(
      MaterialPageRoute(
        builder:
            (_) => MultiRepositoryProvider(
              providers: [
                RepositoryProvider<PostRepository>(
                  create: (_) => getIt<PostRepository>(),
                ),
                BlocProvider<ConnectionsBloc>(
                  create: (_) => getIt<ConnectionsBloc>(),
                ),
              ],
              child: UserProfileViewPage(
                userId: userId,
                // Reuse the profile read by the access check instead of
                // fetching it again.
                profileRepository:
                    viewedProfile == null
                        ? null
                        : PrefetchedProfileRepository(
                          userId: userId,
                          profile: viewedProfile!,
                        ),
              ),
            ),
      ),
    );
  }

  void _onThemeChanged() {
    // Update system UI when theme changes
    SystemUIUtils.configureSystemUI();
  }

  void _onRouteChanged() {
    getIt<SessionActivityService>().recordInteraction();
  }

  @override
  Widget build(BuildContext context) {
    // Get theme service from provider
    final themeService = Provider.of<ThemeService>(context);

    return MultiBlocProvider(
      providers: [
        BlocProvider<AuthBloc>(
          create: (_) => getIt<AuthBloc>()..add(AuthCheckStatusEvent()),
        ),
        BlocProvider<RegistrationBloc>(
          create: (_) => getIt<RegistrationBloc>(),
        ),
        BlocProvider<EmailVerificationBloc>(
          create: (_) => getIt<EmailVerificationBloc>(),
        ),
        BlocProvider<PostBloc>(create: (_) => getIt<PostBloc>()),
        BlocProvider<PostCreationBloc>(
          create: (_) => getIt<PostCreationBloc>(),
        ),
        BlocProvider<CommentBloc>(create: (_) => getIt<CommentBloc>()),
        BlocProvider<ReactionBloc>(create: (_) => getIt<ReactionBloc>()),
        BlocProvider<ConnectionsBloc>(create: (_) => getIt<ConnectionsBloc>()),
        BlocProvider<NotificationBloc>(
          create: (_) => getIt<NotificationBloc>(),
        ),
      ],
      child: BlocListener<AuthBloc, AuthState>(
        listener: (context, state) {
          // Resumes or drops a signup-link code deferred during cold start.
          _signupInviteCoordinator.onAuthStateChanged(state);
          final notificationStreamService = getIt<NotificationStreamService>();
          if (state is AuthAuthenticatedState) {
            _afterSignIn.schedule();
            // Re-mount-safe resume point for a deferred invite token. This
            // listener stays mounted above `home:` across the login re-mount,
            // so it fires for the authenticated transition a child listener
            // inside LoginPage would miss. consume() clears the token, so a
            // later re-authentication cannot re-open the Preview. After the
            // frame: a pushed LoginPage (after session expiry) answers this
            // same state with pushReplacement(HomePage), which would replace
            // a Preview pushed now instead of the login page.
            if (!_inviteResumeScheduled) {
              _inviteResumeScheduled = true;
              WidgetsBinding.instance.addPostFrameCallback((_) {
                _inviteResumeScheduled = false;
                _inviteCoordinator.resumeAfterAuth();
              });
            }
            // The profile opens only after its profile loads, so well after
            // LoginPage's pushReplacement.
            _profileLinkCoordinator.resumeAfterAuth();
            _wasAuthenticated = true;
          } else if (state is AuthUnauthenticatedState) {
            _afterSignIn.cancel();
            notificationStreamService.stopStream();
            // A profile link deferred for a previous session must not open
            // for whoever signs in next. Only a real sign-out clears it: a
            // signed-out cold start also lands here, right after the
            // launching link was deferred.
            if (_wasAuthenticated) _pendingProfileLink.clear();
            _wasAuthenticated = false;
            getIt<DevicePushService>().onUnauthenticated();
            // See onLogoutMessage above: close any active text input
            // connection before this state change swaps `home` out from
            // under whatever screen (and focused field) the user was on.
            FocusManager.instance.primaryFocus?.unfocus();
          }
        },
        child: MaterialApp(
          navigatorKey: navigatorKey,
          title: 'Veryfyd',
          // Use AppThemeData factory methods for proper theme configuration
          theme: AppThemeData.lightTheme(themeService.currentTheme),
          darkTheme: AppThemeData.darkTheme(themeService.currentTheme),
          themeMode: themeService.themeMode,
          // Enable smooth theme transitions
          themeAnimationDuration: const Duration(milliseconds: 300),
          themeAnimationCurve: Curves.easeInOut,
          builder: (context, child) {
            if (child == null) return const SizedBox.shrink();
            return ActivityDetector(
              onInteraction:
                  () => getIt<SessionActivityService>().recordInteraction(),
              child: GlobalInAppNotificationOverlay(
                navigatorKey: navigatorKey,
                routeTracker: appRouteTracker,
                child: AnnouncementHost(
                  navigatorKey: navigatorKey,
                  child: child,
                ),
              ),
            );
          },
          navigatorObservers: [appRouteTracker, globalRouteObserver],
          home: BlocBuilder<AuthBloc, AuthState>(
            builder: (context, state) {
              if (state is AuthAuthenticatedState) {
                /**
                 * Check if we can redirect the warning and block page here.
                 */
                return const HomePage();
              } else if (state is AuthUnauthenticatedState) {
                return const LoginPage();
              } else if (state is AuthErrorState ||
                  state is AuthAccountDeactivatedState ||
                  state is AuthReactivationFailedState) {
                // Keep the login screen behind these transient/prompt states —
                // the deactivated-account prompt and reactivation errors are
                // handled by LoginPage's listener. Falling through to the splash
                // screen would strand the user (e.g. a cold-start login on a
                // deactivated account).
                return const LoginPage();
              } else {
                // Loading or initial state
                return const SplashScreen();
              }
            },
          ),
          routes: {
            '/login': (context) => const LoginPage(),
            '/register': (context) {
              final args = ModalRoute.of(context)?.settings.arguments;
              return RegisterPage(
                initialInviteCode: args is String ? args : null,
              );
            },
            '/reset-password': (context) => const ResetPasswordPage(),
            '/home': (context) => const HomePage(),
            '/create-post': (context) => const CreatePostPage(),
            '/manage-children': (context) => const ManageChildrenPage(),
            '/profile': (context) => const UserProfileViewPage(),
            '/groups': (context) => const GroupsPage(),
            '/notifications': (context) => const NotificationsPage(),
            '/search': (context) => const SearchPage(),
          },
          onGenerateRoute: (settings) {
            if (settings.name == '/comments') {
              final args = settings.arguments as Map<String, dynamic>;
              return MaterialPageRoute(
                builder: (context) => CommentsWidget(postId: args['postId']),
              );
            } else if (settings.name == '/edit-post') {
              final post = settings.arguments as Post;
              return MaterialPageRoute(
                builder: (context) => EditPostPage(post: post),
              );
            } else if (settings.name == '/invite-preview') {
              final token = settings.arguments as String;
              return MaterialPageRoute(
                builder: (_) => InvitePreviewPage(token: token),
              );
            } else if (settings.name == '/terms-conditions') {
              final args = settings.arguments as Map<String, dynamic>?;
              return MaterialPageRoute(
                builder:
                    (context) =>
                        TermsAndConditionsPage(onAgree: args?['onAgree']),
              );
            } else if (settings.name == '/privacy-policy') {
              final args = settings.arguments as Map<String, dynamic>?;
              return MaterialPageRoute(
                builder:
                    (context) => PrivacyPolicyPage(onAgree: args?['onAgree']),
              );
            } else if (settings.name == '/eula') {
              final args = settings.arguments as Map<String, dynamic>?;
              return MaterialPageRoute(
                builder:
                    (context) => EulaPage(
                      onAgree: args?['onAgree'],
                      onDecline: args?['onDecline'],
                    ),
              );
            }
            return null;
          },
        ),
      ),
    );
  }
}

class SplashScreen extends StatelessWidget {
  const SplashScreen({super.key});

  @override
  Widget build(BuildContext context) {
    // Use theme-aware colors for splash screen
    final backgroundColor = AppColors.getBackground(context);
    final textColor = AppColors.getTextPrimary(context);
    final primaryColor = AppColors.getPrimary(context);

    return Scaffold(
      backgroundColor: backgroundColor,
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Image.asset(AppColors.logoPath, width: 120, height: 120),
            const SizedBox(height: 24),
            CircularProgressIndicator(color: primaryColor),
            const SizedBox(height: 24),
            Text(
              'Veryfyd',
              style: TextStyle(
                fontSize: 24,
                fontWeight: FontWeight.bold,
                color: textColor,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
