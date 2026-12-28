// «Novedades de esta versión»: cuándo sale la ventana tras actualizar.
//
// La marca es versionName+versionCode (`1.5.0+14069`): cada build publicado
// con novedades sale una vez tras actualizar, aunque comparta versionName.
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/whats_new/whats_new_entries.dart';
import 'package:hermes_android/core/whats_new/whats_new_gate.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _release = WhatsNewRelease(
  version: '1.5.0',
  build: 14051,
  highlights: [
    WhatsNewHighlight(
      WhatsNewTopic.chat,
      title: WhatsNewText.chatFolderBranchTitle,
      text: WhatsNewText.chatFolderBranch,
    ),
  ],
  fixes: [WhatsNewText.fixSignInAgain],
  credits: [],
);

const _nextRelease = WhatsNewRelease(
  version: '1.5.0',
  build: 14052,
  highlights: [
    WhatsNewHighlight(
      WhatsNewTopic.settings,
      title: WhatsNewText.appNetworkTitle,
      text: WhatsNewText.appNetwork,
    ),
  ],
  fixes: [WhatsNewText.fixTerminalCrash],
  credits: [],
);

Future<WhatsNewGate> _gate(
  Map<String, Object> prefs, {
  List<WhatsNewRelease> releases = const [_release],
}) async {
  SharedPreferences.setMockInitialValues(prefs);
  return WhatsNewGate(
    await SharedPreferences.getInstance(),
    releases: releases,
  );
}

void main() {
  setUp(WhatsNewGate.resetForTesting);

  test('al actualizar a un build con novedades sale una vez y la marca queda '
      'en versión+build', () async {
    final gate = await _gate({kWhatsNewSeenVersionKey: '1.4.4'});
    expect(
      gate.due('1.5.0', build: 14051, upgraded: true),
      same(_release),
    );
    await gate.markShown('1.5.0', 14051);
    expect(gate.due('1.5.0', build: 14051, upgraded: true), isNull);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(kWhatsNewSeenVersionKey), '1.5.0+14051');
  });

  test('instalación nueva: no sale y se guarda la marca del build', () async {
    final gate = await _gate({});
    expect(gate.due('1.5.0', build: 14051, upgraded: false), isNull);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(kWhatsNewSeenVersionKey), '1.5.0+14051');
    WhatsNewGate.resetForTesting();
    expect(gate.due('1.5.0', build: 14051, upgraded: true), isNull,
        reason: 'la siguiente apertura ya tiene marca de este build');
  });

  test('quien llega de una versión anterior sin marca la ve: la marca nace '
      'en versión+build', () async {
    final gate = await _gate({});
    expect(
      gate.due('1.5.0', build: 14051, upgraded: true),
      same(_release),
    );
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(kWhatsNewSeenVersionKey), isNull,
        reason: 'mirar no marca: marca quien la enseña');
  });

  test('mismo versionName, build nuevo con sus novedades: vuelve a salir',
      () async {
    final gate = await _gate(
      {kWhatsNewSeenVersionKey: '1.5.0+14051'},
      releases: const [_nextRelease, _release],
    );
    expect(
      gate.due('1.5.0', build: 14052, upgraded: true),
      same(_nextRelease),
    );
  });

  test('mismo build no se repite; sufijo de QA con el mismo build tampoco',
      () async {
    final gate = await _gate({kWhatsNewSeenVersionKey: '1.5.0+14051'});
    expect(gate.due('1.5.0', build: 14051, upgraded: true), isNull);
    expect(gate.due('1.5.0-qa', build: 14051, upgraded: true), isNull);
    expect(gate.due('1.5.0+14051', build: 14051, upgraded: true), isNull);
  });

  test('un build sin novedades escritas no enseña nada y queda marcado',
      () async {
    final gate = await _gate({kWhatsNewSeenVersionKey: '1.5.0+14051'});
    expect(gate.due('1.5.0', build: 14052, upgraded: true), isNull);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(kWhatsNewSeenVersionKey), '1.5.0+14052');
  });

  test('una versión nueva sin novedades escritas no enseña nada y queda '
      'marcada', () async {
    final gate = await _gate({kWhatsNewSeenVersionKey: '1.5.0+14051'});
    expect(gate.due('1.5.1', build: 14053, upgraded: true), isNull);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(kWhatsNewSeenVersionKey), '1.5.1+14053');
  });

  test('arrancar dos veces seguidas: un solo disparo aunque la marca aún no '
      'se haya escrito', () async {
    final first = await _gate({kWhatsNewSeenVersionKey: '1.4.4'});
    expect(
      first.due('1.5.0', build: 14051, upgraded: true),
      same(_release),
    );
    // El primer arranque la reclama; el segundo (otro HermesApp en el mismo
    // proceso) lee las mismas prefs antes de que la escritura termine.
    final pending = first.markShown('1.5.0', 14051);
    final second = WhatsNewGate(
      await SharedPreferences.getInstance(),
      releases: const [_release],
    );
    expect(second.due('1.5.0', build: 14051, upgraded: true), isNull);
    await pending;
    // Y un proceso nuevo (estado estático limpio) tampoco: ya hay marca.
    WhatsNewGate.resetForTesting();
    expect(second.due('1.5.0', build: 14051, upgraded: true), isNull);
  });
}
