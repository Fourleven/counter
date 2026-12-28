import 'dart:async';

import 'package:hermes_android/core/design/hicons.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../l10n/app_localizations.dart';
import '../counter/counter_brand.dart';
import '../theme/app_theme.dart';
import 'onboarding/onboarding_motion.dart' show ConsoleMark;
import '../design/hermes_design.dart';
import '../whats_new/whats_new_sheet.dart';
import '../widgets/install_source_section.dart';
import '../widgets/hermes_row_switch.dart';
import '../services/app_update_check.dart';
import 'privacy_screen.dart';

/// Acerca de: identidad de la app, estado del proyecto, atribuciones y
/// acceso a las licencias open source. Las licencias viven aquí a propósito
/// — no son una pantalla protagonista.
class AboutScreen extends StatefulWidget {
  const AboutScreen({super.key});

  @override
  State<AboutScreen> createState() => _AboutScreenState();
}

class _AboutScreenState extends State<AboutScreen> {
  static bool _appLicensesRegistered = false;

  static const _upstreamMitNotice = '''
hermes-android
https://github.com/rusty4444/hermes-android

The upstream project declares the MIT license in its README.

MIT License

Copyright (c) rusty4444 and hermes-android contributors

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
''';

  String _version = '…';
  bool _checkingUpdate = false;
  String? _updateStatus;
  bool _autoCheckUpdates = true;

  @override
  void initState() {
    super.initState();
    if (!_appLicensesRegistered) {
      LicenseRegistry.addLicense(() async* {
        final projectLicense = await rootBundle.loadString('LICENSE');
        yield LicenseEntryWithLineBreaks(const [
          CounterBrand.appName,
        ], projectLicense);
        yield const LicenseEntryWithLineBreaks([
          'hermes-android (upstream)',
        ], _upstreamMitNotice);
        final fontLicense = await rootBundle.loadString('assets/fonts/OFL.txt');
        yield LicenseEntryWithLineBreaks(const [
          'Inter',
          'Nunito',
          'Montserrat',
          'JetBrains Mono',
        ], fontLicense);
        final iconLicense = await rootBundle.loadString(
          'assets/fonts/MaterialSymbols-LICENSE.txt',
        );
        yield LicenseEntryWithLineBreaks(const [
          'Material Symbols',
        ], iconLicense);
        yield LicenseEntryWithLineBreaks(const [
          'Mermaid',
        ], await rootBundle.loadString('assets/viewers/mermaid-LICENSE.txt'));
        yield LicenseEntryWithLineBreaks(
          const ['model-viewer'],
          await rootBundle.loadString(
            'assets/viewers/model-viewer-LICENSE.txt',
          ),
        );
        yield LicenseEntryWithLineBreaks(const [
          'Draco',
        ], await rootBundle.loadString('assets/viewers/draco-LICENSE.txt'));
        yield LicenseEntryWithLineBreaks(
          const ['Basis Universal'],
          await rootBundle.loadString(
            'assets/viewers/basis-universal-LICENSE.txt',
          ),
        );
      });
      _appLicensesRegistered = true;
    }
    _loadVersion();
    _loadAutoCheck();
  }

  Future<void> _loadAutoCheck() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!mounted) return;
      setState(() => _autoCheckUpdates = prefs.getBool(kAppUpdateAutoCheckPref) ?? true);
    } catch (_) {}
  }

  Future<void> _setAutoCheckUpdates(bool value) async {
    setState(() => _autoCheckUpdates = value);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(kAppUpdateAutoCheckPref, value);
    } catch (_) {}
  }

  Future<void> _loadVersion() async {
    try {
      final info = await PackageInfo.fromPlatform();
      if (!mounted) return;
      setState(() => _version = '${info.version}+${info.buildNumber}');
    } catch (e) {
      debugPrint(
        '[about] excepción silenciada (se avisa al usuario y se sigue): $e',
      );
      if (mounted) setState(() => _version = '—');
    }
  }

  Future<void> _openExternal(String url) async {
    try {
      final ok = await launchUrl(
        Uri.parse(url),
        mode: LaunchMode.externalApplication,
      );
      if (!ok && mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(content: Text(Strings.of(context).aboutLinkError)),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(content: Text(Strings.of(context).aboutLinkError)),
        );
      }
    }
  }

  Future<void> _checkForAppUpdate() async {
    if (_checkingUpdate) return;
    final s = Strings.of(context);
    setState(() {
      _checkingUpdate = true;
      _updateStatus = null;
    });
    final result = await checkLatestAppRelease(currentVersion: _version);
    if (!mounted) return;
    final status = result == null
        ? s.aboutCheckFailed
        : result.newer
        ? s.aboutCheckNewVersion(result.tag)
        : s.setStatusUpToDate;
    setState(() {
      _checkingUpdate = false;
      _updateStatus = status;
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).hermes;
    final s = Strings.of(context);
    return HermesPage(
      title: s.aboutScreenTitle,
      children: [
        // Identidad
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
          child: Row(
            children: [
              ConsoleMark(
                key: const Key('about-console-icon'),
                size: 56,
                color: colors.textPrimary,
              ),
              const SizedBox(width: HermesSpace.x4),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      CounterBrand.appName,
                      style: HermesType.display.copyWith(
                        color: colors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    HermesStatusText(
                      label: 'v$_version',
                      meta: s.aboutReleaseStatus,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 14, 4, 0),
          child: Text(
            s.aboutTagline,
            style: HermesType.text.copyWith(color: colors.textSecondary),
          ),
        ),
        // La misma ventana que sale una vez tras actualizar; reabrirla no
        // cuenta como esa vez (no guarda marca).
        const SizedBox(height: HermesSpace.x4),
        HermesListGroup(
          children: [
            HermesListRow(
              key: const ValueKey('about-whats-new'),
              icon: HIcons.auto_awesome,
              title: s.whatsNewTitle,
              onTap: () => showWhatsNew(context),
            ),
          ],
        ),
        HermesSectionHeader(s.aboutSectionLegal),
        HermesListGroup(
          children: [
            HermesListRow(
              icon: HIcons.description_outlined,
              title: s.aboutLicensesTitle,
              subtitle: s.aboutThirdParty,
              onTap: () => showLicensePage(
                context: context,
                applicationName: CounterBrand.appName,
                applicationVersion: 'v$_version',
              ),
            ),
            HermesListRow(
              icon: HIcons.fork_right_outlined,
              title: s.aboutBaseProject,
              subtitle: s.aboutAttributions,
              subtitleMaxLines: 3,
            ),
            HermesListRow(
              key: const ValueKey('about-privacy'),
              icon: HIcons.visibility_off_outlined,
              iconColor: colors.success,
              title: s.aboutPrivacyTitle,
              subtitle: s.aboutPrivacyBody,
              subtitleMaxLines: 6,
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => const PrivacyScreen()),
              ),
            ),
          ],
        ),
        HermesSectionHeader(s.aboutSectionLinks),
        HermesListGroup(
          children: [
            HermesListRow(
              key: const ValueKey('about-website'),
              icon: HIcons.public,
              title: s.aboutWebsiteTitle,
              subtitle: s.aboutWebsiteSub,
              onTap: () => _openExternal(CounterBrand.websiteUrl),
            ),
            HermesListRow(
              key: const ValueKey('about-privacy-policy'),
              icon: HIcons.policy_outlined,
              title: s.aboutPrivacyPolicyTitle,
              subtitle: s.aboutPrivacyPolicySub,
              onTap: () => _openExternal(CounterBrand.privacyPolicyUrl),
            ),
          ],
        ),
        const SizedBox(height: HermesSpace.x4),
        const InstallSourceSection(),
        HermesListGroup(
          children: [
            HermesListRow(
              key: const ValueKey('about-check-updates'),
              icon: HIcons.system_update_alt_rounded,
              title: s.aboutCheckForUpdates,
              value: _checkingUpdate ? s.setCheckingUpdate : _updateStatus,
              showChevron: false,
              onTap: _checkForAppUpdate,
            ),
            HermesListRow(
              key: const ValueKey('about-auto-check-updates'),
              icon: HIcons.refresh_rounded,
              title: s.aboutAutoCheckUpdates,
              subtitle: s.aboutAutoCheckUpdatesSub,
              trailing: HermesRowSwitch(
                switchKey: const ValueKey('about-auto-check-switch'),
                label: s.aboutAutoCheckUpdates,
                value: _autoCheckUpdates,
                enabled: true,
                onChanged: (v) => unawaited(_setAutoCheckUpdates(v)),
              ),
            ),
          ],
        ),
        // Nota de compatibilidad
        Padding(
          padding: const EdgeInsets.fromLTRB(6, 16, 6, 0),
          child: Text(
            s.aboutUnofficial,
            style: HermesType.support.copyWith(color: colors.textTertiary),
          ),
        ),
      ],
    );
  }
}

