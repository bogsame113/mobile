/// Versions of the bundled Terms of Service and Privacy Policy documents.
///
/// Bump the matching value whenever the content of the corresponding page
/// under `lib/features/legal/pages/` changes. These are what the client
/// attests to the backend at registration as "the versions the user saw."
class LegalVersions {
  const LegalVersions._();

  static const String termsVersion = '1.0';
  static const String privacyVersion = '1.0';
}
