import 'package:flutter_test/flutter_test.dart';
import 'package:veryfyd/core/services/deep_link_service.dart';

void main() {
  group('DeepLinkService.parseInviteToken', () {
    test('valid invite link returns the token', () {
      expect(
        DeepLinkService.parseInviteToken(
          Uri.parse('https://veryfyd.com/invite/abc123'),
        ),
        'abc123',
      );
    });

    test('valid invite link with query string returns the token', () {
      expect(
        DeepLinkService.parseInviteToken(
          Uri.parse('https://veryfyd.com/invite/abc123?src=qr'),
        ),
        'abc123',
      );
    });

    test('trailing slash still returns the token', () {
      expect(
        DeepLinkService.parseInviteToken(
          Uri.parse('https://veryfyd.com/invite/abc123/'),
        ),
        'abc123',
      );
    });

    test('wrong scheme (http) returns null', () {
      expect(
        DeepLinkService.parseInviteToken(
          Uri.parse('http://veryfyd.com/invite/abc'),
        ),
        isNull,
      );
    });

    test('invite app scheme returns the token', () {
      expect(
        DeepLinkService.parseInviteToken(Uri.parse('veryfyd://invite/abc')),
        'abc',
      );
    });

    test('unrecognized custom scheme returns null', () {
      expect(
        DeepLinkService.parseInviteToken(Uri.parse('other://invite/abc')),
        isNull,
      );
    });

    test('wrong host returns null', () {
      expect(
        DeepLinkService.parseInviteToken(
          Uri.parse('https://evil.com/invite/abc'),
        ),
        isNull,
      );
    });

    test('missing token with trailing slash returns null', () {
      expect(
        DeepLinkService.parseInviteToken(
          Uri.parse('https://veryfyd.com/invite/'),
        ),
        isNull,
      );
    });

    test('missing token, no trailing slash returns null', () {
      expect(
        DeepLinkService.parseInviteToken(
          Uri.parse('https://veryfyd.com/invite'),
        ),
        isNull,
      );
    });

    test('extra path segment beyond token returns null', () {
      expect(
        DeepLinkService.parseInviteToken(
          Uri.parse('https://veryfyd.com/invite/abc/extra'),
        ),
        isNull,
      );
    });

    test('host match is case-insensitive', () {
      expect(
        DeepLinkService.parseInviteToken(
          Uri.parse('https://VERYFYD.COM/invite/abc123'),
        ),
        'abc123',
      );
    });
  });

  group('DeepLinkService.buildInviteUrl', () {
    test('builds the canonical invite URL', () {
      expect(
        DeepLinkService.buildInviteUrl('abc123'),
        'https://veryfyd.com/invite/abc123',
      );
    });

    test('round-trips a simple token through parseInviteToken', () {
      const token = 'tok_abc123';
      final url = DeepLinkService.buildInviteUrl(token);
      expect(DeepLinkService.parseInviteToken(Uri.parse(url)), token);
    });

    test('round-trips a token needing URL-encoding', () {
      const token = 'tok with spaces/slash';
      final url = DeepLinkService.buildInviteUrl(token);
      expect(DeepLinkService.parseInviteToken(Uri.parse(url)), token);
    });
  });

  group('DeepLinkService.buildInviteAppUrl', () {
    test('round-trips the QR app URI through parseInviteToken', () {
      const token = 'tok with spaces/slash';
      final url = DeepLinkService.buildInviteAppUrl(token);

      expect(url, 'veryfyd://invite/tok%20with%20spaces%2Fslash');
      expect(DeepLinkService.parseInviteToken(Uri.parse(url)), token);
    });
  });

  group('DeepLinkService.parseSignupInviteCode', () {
    String? parse(String url) =>
        DeepLinkService.parseSignupInviteCode(Uri.parse(url));

    test('signup link returns the invite code', () {
      expect(
        parse('https://veryfyd.com/signup?invite=RwGDC8c3BhVi'),
        'RwGDC8c3BhVi',
      );
    });

    test('trailing slash still returns the code', () {
      expect(parse('https://veryfyd.com/signup/?invite=ABC'), 'ABC');
    });

    test('host match is case-insensitive', () {
      expect(parse('https://VeryFyd.COM/signup?invite=ABC'), 'ABC');
    });

    test('surrounding whitespace in the code is trimmed', () {
      expect(parse('https://veryfyd.com/signup?invite=%20ABC%20'), 'ABC');
    });

    test('other query params are ignored', () {
      expect(parse('https://veryfyd.com/signup?src=qr&invite=ABC'), 'ABC');
    });

    test('missing invite param returns null', () {
      expect(parse('https://veryfyd.com/signup'), isNull);
    });

    test('empty invite param returns null', () {
      expect(parse('https://veryfyd.com/signup?invite='), isNull);
      expect(parse('https://veryfyd.com/signup?invite=%20'), isNull);
    });

    test('wrong scheme returns null', () {
      expect(parse('http://veryfyd.com/signup?invite=ABC'), isNull);
    });

    test('wrong host returns null', () {
      expect(parse('https://dev.veryfyd.com/signup?invite=ABC'), isNull);
    });

    test('malformed percent-encoding returns null instead of throwing', () {
      expect(parse('https://veryfyd.com/signup?invite=%FF'), isNull);
      expect(parse('https://veryfyd.com/%FF?invite=ABC'), isNull);
    });

    test('other paths return null', () {
      expect(parse('https://veryfyd.com/signupx?invite=ABC'), isNull);
      expect(parse('https://veryfyd.com/signup/extra?invite=ABC'), isNull);
      expect(parse('https://veryfyd.com/invite/ABC?invite=ABC'), isNull);
    });
  });

  group('DeepLinkService.parseProfileUserId', () {
    String? parse(String link) =>
        DeepLinkService.parseProfileUserId(Uri.parse(link));
    const id = '28db8e2b-11fe-4a82-aa41-d1b2293e710f';

    test('profile link returns the user id', () {
      expect(parse('veryfyd://profile/$id'), id);
    });

    test('trailing slash and query still return the user id', () {
      expect(parse('veryfyd://profile/$id/'), id);
      expect(parse('veryfyd://profile/$id?src=vchat'), id);
    });

    test('uppercase user id is accepted and lowercased', () {
      expect(parse('veryfyd://profile/${id.toUpperCase()}'), id);
    });

    test('missing or empty user id returns null', () {
      expect(parse('veryfyd://profile'), isNull);
      expect(parse('veryfyd://profile/'), isNull);
    });

    test('non-UUID user id returns null', () {
      expect(parse('veryfyd://profile/abc'), isNull);
      expect(parse('veryfyd://profile/..%2Fsettings'), isNull);
      expect(parse('veryfyd://profile/$id-extra'), isNull);
    });

    test('malformed percent-encoding returns null instead of throwing', () {
      expect(parse('veryfyd://profile/%C0'), isNull);
    });

    test('extra path segments return null', () {
      expect(parse('veryfyd://profile/$id/edit'), isNull);
    });

    test('other schemes and hosts return null', () {
      expect(parse('https://veryfyd.com/profile/$id'), isNull);
      expect(parse('veryfyd://invite/$id'), isNull);
      expect(parse('veryfyd-messenger://profile/$id'), isNull);
    });

    test('profile links are not mistaken for invite links', () {
      expect(
        DeepLinkService.parseInviteToken(Uri.parse('veryfyd://profile/$id')),
        isNull,
      );
    });
  });
}
