import 'package:flutter_test/flutter_test.dart';
import 'package:veryfyd/data/models/user_full_profile.dart';
import 'package:veryfyd/features/profile/repositories/profile_repository.dart';
import 'package:veryfyd/features/profile/utils/profile_link_resolver.dart';

void main() {
  const me = '11111111-1111-4111-8111-111111111111';
  const other = '28db8e2b-11fe-4a82-aa41-d1b2293e710f';

  late int loadCalls;
  late int accessCalls;
  late UserFullProfile? currentUser;
  late Object? loadError;
  late ProfileAccess access;
  late Object? accessError;
  late List<bool> signedInAnswers;
  late bool canViewOwn;
  late bool canViewOthers;
  late List<String> order;

  UserFullProfile user({String? id = me, bool verified = true}) =>
      UserFullProfile(
        id: id,
        workplaces: const [],
        educationalBackgrounds: const [],
        contactInformations: const [],
        isVerified: verified,
      );

  setUp(() {
    loadCalls = 0;
    accessCalls = 0;
    currentUser = user();
    loadError = null;
    access = ProfileAccess.available;
    accessError = null;
    signedInAnswers = [];
    canViewOwn = true;
    canViewOthers = true;
    order = [];
  });

  ProfileLinkResolver resolver() => ProfileLinkResolver(
    loadCurrentUser: () async {
      loadCalls++;
      if (loadError != null) throw loadError!;
      return currentUser;
    },
    checkAccess: (userId) async {
      accessCalls++;
      expect(userId, other);
      if (accessError != null) throw accessError!;
      return access;
    },
    isSignedIn:
        () async => signedInAnswers.isEmpty ? true : signedInAnswers.removeAt(0),
    onCurrentUser: (_) => order.add('onCurrentUser'),
    canView: ({required bool isOwn}) {
      order.add('canView');
      return isOwn ? canViewOwn : canViewOthers;
    },
  );

  group('request budget', () {
    test('another user costs one profile load and one access check', () async {
      expect(await resolver().resolve(other), ProfileLinkOutcome.open);
      expect(loadCalls, 1);
      expect(accessCalls, 1);
    });

    test('your own profile costs one profile load and no access check',
        () async {
      expect(await resolver().resolve(me), ProfileLinkOutcome.open);
      expect(loadCalls, 1);
      expect(accessCalls, 0);
    });

    test('a refused link never reaches the access check', () async {
      canViewOthers = false;
      await resolver().resolve(other);
      currentUser = user(verified: false);
      canViewOthers = true;
      await resolver().resolve(other);
      loadError = Exception('offline');
      await resolver().resolve(other);
      expect(loadCalls, 3);
      expect(accessCalls, 0);
    });
  });

  test('blocked or missing users are unavailable', () async {
    access = ProfileAccess.unavailable;
    expect(await resolver().resolve(other), ProfileLinkOutcome.unavailable);
  });

  test('403 from the access check is notAllowed', () async {
    access = ProfileAccess.notAllowed;
    expect(await resolver().resolve(other), ProfileLinkOutcome.notAllowed);
  });

  test('capability gates pick the own or other message', () async {
    canViewOthers = false;
    expect(await resolver().resolve(other), ProfileLinkOutcome.notAllowed);
    canViewOwn = false;
    expect(await resolver().resolve(me), ProfileLinkOutcome.ownNotAllowed);
  });

  test('unverified viewers are asked to verify', () async {
    currentUser = user(verified: false);
    expect(
      await resolver().resolve(other),
      ProfileLinkOutcome.needsVerification,
    );
  });

  test('the signed-in user is handed over before the gates run', () async {
    await resolver().resolve(other);
    expect(order, ['onCurrentUser', 'canView']);
  });

  test('a failed profile load asks to retry', () async {
    loadError = Exception('offline');
    expect(await resolver().resolve(other), ProfileLinkOutcome.failed);
    currentUser = null;
    loadError = null;
    expect(await resolver().resolve(other), ProfileLinkOutcome.failed);
  });

  test('signing out during the profile load drops the link', () async {
    signedInAnswers = [false];
    expect(await resolver().resolve(other), ProfileLinkOutcome.signedOut);
    expect(accessCalls, 0);
  });

  test('a failed access check asks to retry while signed in', () async {
    accessError = Exception('500');
    expect(await resolver().resolve(other), ProfileLinkOutcome.failed);
  });

  test('signing out during the access check drops the link', () async {
    access = ProfileAccess.unavailable;
    signedInAnswers = [true, false];
    expect(await resolver().resolve(other), ProfileLinkOutcome.signedOut);
    accessError = Exception('401');
    signedInAnswers = [true, false];
    expect(await resolver().resolve(other), ProfileLinkOutcome.signedOut);
  });

  group('ProfileLinkTracker', () {
    test('a repeat of the link being checked is ignored', () {
      final tracker = ProfileLinkTracker();
      final first = tracker.begin(other, 0);
      expect(first, isNotNull);
      expect(tracker.begin(other, 0), isNull);
      tracker.end(first!);
      expect(tracker.begin(other, 0), isNotNull);
    });

    test('a newer link makes the older one stale', () {
      final tracker = ProfileLinkTracker();
      final a = tracker.begin(other, 0)!;
      final b = tracker.begin(me, 0)!;
      expect(tracker.isLatest(a), isFalse);
      expect(tracker.isLatest(b), isTrue);
      tracker.end(a); // the stale check finishing does not free the newer one
      expect(tracker.begin(me, 0), isNull);
    });
  
    test('the same link after a sign-out is not held back by the old check',
        () {
      final tracker = ProfileLinkTracker();
      final old = tracker.begin(other, 0)!;
      final resumed = tracker.begin(other, 2); // signed out, stored, resumed
      expect(resumed, isNotNull);
      expect(tracker.isLatest(old), isFalse);
    });
  });
}
