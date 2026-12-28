/// Identity of this build. Everything that names the product, the publisher,
/// or points at a public page lives here so a future rebrand or a move from
/// upstream links to our own does not touch the screens.
///
/// The upstream project stays credited in the license/NOTICE files. These
/// values are for the parts a person sees.
abstract final class CounterBrand {
  static const appName = 'Counter';
  static const publisher = 'Fourleven Studio';
  static const packageName = 'com.fourleven.counter';
  static const upstreamName = 'Hermes Console';

  static const repoUrl = 'https://github.com/Fourleven/counter';
  static const setupScriptUrl =
      'https://raw.githubusercontent.com/Fourleven/counter-setup/setup-v1.0.0/hermes-dashboard-setup.sh';

  /// Own public pages.
  static const String websiteUrl = repoUrl;
  static const String privacyPolicyUrl = '$repoUrl/blob/main/docs/PRIVACY.md';
  static const String releasesUrl = '$repoUrl/releases';
  static const String changelogUrl = releasesUrl;
  static const String issuesUrl = '$repoUrl/issues';
}
