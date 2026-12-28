import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'whats_new_entries.dart';
import 'whats_new_sheet.dart';

/// versionName+versionCode (`1.5.0+14069`) de la última vez que salió la
/// ventana, o de la instalación nueva que no la enseñó.
const kWhatsNewSeenVersionKey = 'whats_new_seen_version';

/// Identidad de una entrega de novedades: versión base y build.
String whatsNewReleaseKey(String versionName, int build) =>
    '${whatsNewVersionKey(versionName)}+$build';

/// Decide si toca enseñar «Novedades de esta versión».
///
/// * La marca es build a build: cada build publicado con novedades sale una
///   vez tras actualizar, aunque comparta versionName con el anterior.
/// * Instalación nueva (sin marca y sin la intro hecha al arrancar): no sale,
///   solo se guarda la marca.
/// * Sin marca pero con la intro hecha: quien llega desde una versión anterior,
///   cuando la marca no existía. Sale.
/// * Un solo disparo por proceso aunque la app arranque dos veces seguidas:
///   quien la enseña la reclama ([markShown]) antes de escribir la marca.
class WhatsNewGate {
  WhatsNewGate(this._prefs, {List<WhatsNewRelease>? releases})
    : _releases = releases ?? whatsNewReleases;

  final SharedPreferences _prefs;
  final List<WhatsNewRelease> _releases;

  static bool _claimed = false;

  @visibleForTesting
  static void resetForTesting() => _claimed = false;

  /// Lo que toca enseñar para [versionName] y [build], o null.
  ///
  /// [upgraded]: la intro ya estaba hecha al arrancar este proceso (se lee
  /// antes de que la intro de una instalación nueva la marque).
  ///
  /// Solo escribe cuando no habrá ventana para este build (instalación nueva,
  /// build sin novedades), para que la próxima actualización sí la tenga.
  /// Mirar no marca: marca quien la enseña.
  WhatsNewRelease? due(
    String versionName, {
    required int build,
    required bool upgraded,
  }) {
    if (_claimed) return null;
    final version = whatsNewVersionKey(versionName);
    if (version.isEmpty) return null;
    final id = whatsNewReleaseKey(versionName, build);
    final seen = _prefs.getString(kWhatsNewSeenVersionKey);
    if (seen == id) return null;
    WhatsNewRelease? release;
    for (final candidate in _releases) {
      if (candidate.version == version && candidate.build == build) {
        release = candidate;
      }
    }
    if (release == null || (seen == null && !upgraded)) {
      unawaited(_prefs.setString(kWhatsNewSeenVersionKey, id));
      return null;
    }
    return release;
  }

  /// La reclama para este proceso y guarda la marca. Se llama al enseñarla,
  /// no al cerrarla: si la app muere con la ventana abierta, no vuelve.
  Future<void> markShown(String versionName, int build) {
    _claimed = true;
    return _prefs.setString(
      kWhatsNewSeenVersionKey,
      whatsNewReleaseKey(versionName, build),
    );
  }
}

/// Enseña la ventana; por defecto [showWhatsNew].
typedef WhatsNewPresenter =
    Future<void> Function(BuildContext context, WhatsNewRelease release);

/// Saca «Novedades de esta versión» en la primera pantalla estable tras
/// actualizar.
///
/// Espera, sin marcar nada, mientras [busy] (primer frame, intro, bloqueo,
/// una apertura pendiente), mientras haya una ruta sobre la raíz (bloqueo,
/// inicio de sesión, un chat, una hoja) o un campo de texto con el foco
/// (el chat en el panel de detalle de una tablet). Reintenta al cambiar
/// [retryOn], al volver a la raíz y al soltarse el foco.
///
/// No toca el arranque: no lee nada hasta [start], que se llama después del
/// primer frame, y la versión se lee una sola vez.
class WhatsNewLauncher extends NavigatorObserver {
  WhatsNewLauncher({
    required SharedPreferences prefs,
    required this.upgraded,
    required this.navigatorKey,
    required this.busy,
    this.retryOn,
    Future<String> Function()? versionName,
    Future<int> Function()? buildNumber,
    WhatsNewPresenter? present,
  }) : _gate = WhatsNewGate(prefs),
       _versionName = versionName ?? _platformVersionName,
       _buildNumber = buildNumber ?? _platformBuildNumber,
       _present = present ?? _showRelease;

  final bool upgraded;
  final GlobalKey<NavigatorState> navigatorKey;
  final bool Function() busy;
  final Listenable? retryOn;

  final WhatsNewGate _gate;
  final Future<String> Function() _versionName;
  final Future<int> Function() _buildNumber;
  final WhatsNewPresenter _present;

  static Future<String> _platformVersionName() async =>
      (await PackageInfo.fromPlatform()).version;

  static Future<int> _platformBuildNumber() async =>
      int.tryParse((await PackageInfo.fromPlatform()).buildNumber) ?? 0;

  static Future<void> _showRelease(
    BuildContext context,
    WhatsNewRelease release,
  ) => showWhatsNew(context, release: release);

  bool _started = false;
  bool _listening = false;
  bool _scheduled = false;
  bool _finished = false;
  String? _version;
  int? _build;

  /// Empieza a mirar cuando acabe [after] (el destino de arranque: un chat
  /// recordado gana y la ventana espera a volver a la raíz); más llamadas
  /// no hacen nada.
  void start({Future<void>? after}) {
    if (_started || _finished) return;
    _started = true;
    unawaited(_readVersion(after));
  }

  Future<void> _readVersion(Future<void>? after) async {
    try {
      await after;
    } catch (_) {
      // Lo informa quien lo lanzó; aquí solo se esperaba a que acabara.
    }
    if (_finished) return;
    try {
      _version = await _versionName();
      _build = await _buildNumber();
    } catch (e) {
      // Sin versión no hay nada que comparar: no se enseña ni se marca.
      debugPrint('[whats-new] sin versión: $e');
      _finish();
      return;
    }
    _attempt();
  }

  void _attempt() {
    _scheduled = false;
    final version = _version;
    if (_finished || version == null) return;
    final build = _build ?? 0;
    final release = _gate.due(version, build: build, upgraded: upgraded);
    if (release == null) return _finish();
    final navigator = navigatorKey.currentState;
    if (navigator == null ||
        !navigator.mounted ||
        busy() ||
        navigator.canPop() ||
        _editingText()) {
      return _listen();
    }
    _finish();
    unawaited(_gate.markShown(version, build));
    unawaited(_present(navigator.context, release));
  }

  static bool _editingText() {
    final context = FocusManager.instance.primaryFocus?.context;
    if (context == null) return false;
    return context.widget is EditableText ||
        context.findAncestorWidgetOfExactType<EditableText>() != null;
  }

  void _listen() {
    if (_listening) return;
    _listening = true;
    retryOn?.addListener(_schedule);
    FocusManager.instance.addListener(_schedule);
  }

  /// Después del frame: la ruta que sale ya no cuenta y el foco ya se movió.
  void _schedule() {
    if (_finished || _scheduled || _version == null) return;
    _scheduled = true;
    WidgetsBinding.instance
      ..addPostFrameCallback((_) => _attempt())
      ..ensureVisualUpdate();
  }

  void _finish() {
    _finished = true;
    if (!_listening) return;
    _listening = false;
    retryOn?.removeListener(_schedule);
    FocusManager.instance.removeListener(_schedule);
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _schedule();

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _schedule();

  void dispose() => _finish();
}
