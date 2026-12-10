import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:veryfyd/core/api/api_client.dart';
import 'package:veryfyd/data/repositories/auth_repository.dart';
import 'package:veryfyd/features/search/services/recent_searches_service.dart';

class MockApiClient extends Mock implements ApiClient {}

/// Ticket 2636: what one account stored on the phone without a user id must
/// not be there for the next account. The key names are written out here on
/// purpose: they are what is on users' phones today.
void main() {
  test('logout removes the account\'s stored searches, pending requests and capabilities, nothing else', () async {
    SharedPreferences.setMockInitialValues({
      'recent_community_searches': '["chess club"]',
      'pending_outgoing_requests': '["user-9"]',
      'auth_capabilities': '{"canInvite":true}',
      'theme_mode': 'dark',
      'remembered_email': 'a@example.com',
    });
    // Through the real writer, so its key is the one that is cleaned.
    await RecentSearchesService().addSearch('alice');
    final apiClient = MockApiClient();
    // The local logout goes on when the server call fails.
    when(() => apiClient.post('/auth/logout')).thenThrow(Exception('offline'));

    await AuthRepository(apiClient: apiClient).logout();

    final prefs = await SharedPreferences.getInstance();
    expect(await RecentSearchesService().getRecentSearches(), isEmpty);
    expect(prefs.containsKey('recent_searches'), isFalse);
    expect(prefs.containsKey('recent_community_searches'), isFalse);
    expect(prefs.containsKey('pending_outgoing_requests'), isFalse);
    expect(prefs.containsKey('auth_capabilities'), isFalse);
    expect(prefs.getString('theme_mode'), 'dark');
    expect(prefs.getString('remembered_email'), 'a@example.com');
  });
}
