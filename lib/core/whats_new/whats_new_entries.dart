/// Datos de «Novedades de esta versión»: un resumen por versión, por temas,
/// para leer en el móvil. No es el CHANGELOG: este enlaza al registro
/// completo ([kWhatsNewFullLogUrl]).
///
/// Los textos son claves de l10n ([WhatsNewText], resueltas en
/// `whats_new_sheet.dart`); aquí solo van datos: versión, tema de cada
/// destacado, y autor y números de cada crédito.
library;

/// Repositorio público de Counter.
const kWhatsNewRepoUrl = 'https://github.com/Fourleven/counter';

/// Repositorio upstream: solo para enlazar los PR/issue que se integraron.
const kWhatsNewUpstreamRepoUrl = 'https://github.com/Fourleven/counter';

/// Nuestro registro completo aún no es público; ocultar la acción.
const String? kWhatsNewFullLogUrl = null;

/// PR e issues de la comunidad que de verdad están en el árbol integrado.
///
/// La ÚNICA lista de lo entregado: la rellena quien integra cada PR. Un
/// crédito de [WhatsNewRelease.credits] solo se ve si su PR (o su issue, si
/// no tiene PR) está aquí; entonces todo número que nombre tiene que estar
/// también, y figurar en el CHANGELOG de su versión
/// (`test/whats_new/whats_new_entries_test.dart`).
///
/// En la rama integrada están todos: #233 y #235 ya estaban en la base 1.5.0;
/// #236 a #244 entran por los carriles de ajustes, notificaciones, chat y
/// salas, y el CHANGELOG de 1.5.0 los nombra.
const shippedPrs = <int>{};

/// Temas en los que se agrupan los destacados, en este orden.
enum WhatsNewTopic {
  chat,
  conversations,
  changes,
  threadsAgents,
  notifications,
  look,
  settings,
}

/// Cada frase de la ventana: una clave de l10n.
enum WhatsNewText {
  // 1.5.0, destacados.
  chatFolderBranch,
  chatBetweenMessages,
  conversationsUnread,
  changesLastTurn,
  threadsRooms,
  threadsAgents,
  threadsProjects,
  notificationsWholeMessage,
  lookNavigationBar,
  settingsGatewaySsh,
  // 1.5.0, el título corto de cada destacado.
  chatFolderBranchTitle,
  chatBetweenMessagesTitle,
  conversationsUnreadTitle,
  changesLastTurnTitle,
  threadsAgentsTitle,
  threadsRoomsTitle,
  threadsProjectsTitle,
  notificationsWholeMessageTitle,
  lookNavigationBarTitle,
  settingsGatewaySshTitle,
  // 1.5.0, arreglos.
  fixSignInAgain,
  fixLongCut,
  fixReadingStays,
  fixLockScreenPrivacy,
  // Créditos.
  creditLinksOutside,
  creditSwipeArchive,
  creditArchivedDraft,
  creditFalseUnconfirmed,
  creditHideStop,
  creditNotificationPreview,
  creditNavigationBar,
  creditCronRoom,
  // 1.5.0 build 14069, notas propias de Counter.
  appNetworkTitle,
  appNetwork,
  firstRunOrderTitle,
  firstRunOrder,
  readableMessagesTitle,
  readableMessages,
  fixTerminalCrash,
  fixRoutePicker,
  fixExternalLinks,
  // 1.5.0 build 14058: aviso tras quitar la tarjeta de error + limpieza de steer.
  fixNoticeAndSteer,
  // 1.5.0 build 14069: «preguntar mejor» y arreglos de esta ronda.
  quoteFollowUpTitle,
  quoteFollowUp,
  followUpChipsTitle,
  followUpChips,
  foldFadeTitle,
  foldFade,
  fixColdStart,
  fixQueueMask,
  fixQuoteCapsule,
  polishTitle,
  polish,
  fixBubblePolish,
}

/// Una novedad: título corto en negrita y, debajo, una frase que dice para
/// qué sirve.
class WhatsNewHighlight {
  const WhatsNewHighlight(
    this.topic, {
    required this.title,
    required this.text,
  });

  final WhatsNewTopic topic;
  final WhatsNewText title;
  final WhatsNewText text;
}

/// Gracias a quien abrió un PR o una issue.
class WhatsNewCredit {
  const WhatsNewCredit({
    required this.author,
    required this.text,
    this.pr,
    this.issue,
  }) : assert(pr != null || issue != null);

  /// Usuario de GitHub, tal cual.
  final String author;
  final WhatsNewText text;
  final int? pr;

  /// La issue que abrió o que cierra el PR.
  final int? issue;

  /// Todos los números que nombra, el PR primero.
  List<int> get numbers => [?pr, ?issue];

  /// El PR, o la issue si no hay PR.
  Uri get url => Uri.parse(
    pr != null
        ? '$kWhatsNewUpstreamRepoUrl/pull/$pr'
        : '$kWhatsNewUpstreamRepoUrl/issues/$issue',
  );

  bool get shipped => shippedPrs.contains(pr ?? issue);
}

class WhatsNewRelease {
  const WhatsNewRelease({
    required this.version,
    required this.build,
    required this.highlights,
    required this.fixes,
    required this.credits,
  });

  /// versionName base, sin build ni sufijo de QA (`1.5.0`).
  final String version;

  /// versionCode de Counter que publica estas notas (`14069`).
  final int build;

  final List<WhatsNewHighlight> highlights;
  final List<WhatsNewText> fixes;

  /// Todos los candidatos; la ventana enseña [shippedCredits].
  final List<WhatsNewCredit> credits;

  List<WhatsNewCredit> get shippedCredits => [
    for (final credit in credits)
      if (credit.shipped) credit,
  ];
}

/// Una entrada por build publicado, la más nueva primero.
const whatsNewReleases = <WhatsNewRelease>[
  WhatsNewRelease(
    version: '1.5.0',
    build: 14069,
    highlights: [
      WhatsNewHighlight(
        WhatsNewTopic.look,
        title: WhatsNewText.polishTitle,
        text: WhatsNewText.polish,
      ),
      WhatsNewHighlight(
        WhatsNewTopic.chat,
        title: WhatsNewText.quoteFollowUpTitle,
        text: WhatsNewText.quoteFollowUp,
      ),
      WhatsNewHighlight(
        WhatsNewTopic.look,
        title: WhatsNewText.foldFadeTitle,
        text: WhatsNewText.foldFade,
      ),
    ],
    fixes: [
      WhatsNewText.fixBubblePolish,
      WhatsNewText.fixColdStart,
      WhatsNewText.fixQueueMask,
      WhatsNewText.fixQuoteCapsule,
    ],
    credits: [],
  ),
];

/// La versión más nueva con novedades (la que reabre Acerca de).
WhatsNewRelease get whatsNewLatest => whatsNewReleases.first;

/// versionName sin build (`+14050`) ni sufijo de QA (`-qa`).
String whatsNewVersionKey(String versionName) =>
    versionName.trim().split(RegExp('[-+]')).first;

/// Las novedades de [versionName] para un [build] concreto, si las hay.
WhatsNewRelease? whatsNewForBuild(String versionName, int build) {
  final key = whatsNewVersionKey(versionName);
  for (final release in whatsNewReleases) {
    if (release.version == key && release.build == build) return release;
  }
  return null;
}

/// Las novedades de [versionName], la última publicada para esa base.
WhatsNewRelease? whatsNewForVersion(String versionName) {
  final key = whatsNewVersionKey(versionName);
  for (final release in whatsNewReleases) {
    if (release.version == key) return release;
  }
  return null;
}
