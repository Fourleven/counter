import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../design/hermes_design.dart';
import '../theme/app_theme.dart';

/// 隐私说明页：只写这个 App 实际做什么，不链到外部 URL。
class PrivacyScreen extends StatelessWidget {
  const PrivacyScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    final colors = Theme.of(context).hermes;
    return HermesPage(
      title: s.aboutPrivacyTitle,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            HermesSpace.x1,
            HermesSpace.x2,
            HermesSpace.x1,
            0,
          ),
          child: Text(
            s.aboutPrivacyBody,
            style: HermesType.text.copyWith(color: colors.textSecondary),
          ),
        ),
        _block(context, s.privacyDataLocalTitle, s.privacyDataLocalBody),
        _block(context, s.privacyDataSentTitle, s.privacyDataSentBody),
      ],
    );
  }

  Widget _block(BuildContext context, String title, String body) {
    final colors = Theme.of(context).hermes;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        HermesSpace.x1,
        HermesSpace.x5,
        HermesSpace.x1,
        0,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: HermesType.title.copyWith(color: colors.textPrimary)),
          const SizedBox(height: HermesSpace.x1),
          Text(body, style: HermesType.text.copyWith(color: colors.textSecondary)),
        ],
      ),
    );
  }
}
