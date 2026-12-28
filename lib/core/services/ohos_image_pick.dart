import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:image_picker/image_picker.dart' show XFile;

import '../platform/platform.dart';

/// HarmonyOS: el canal de `image_picker` no siempre llega al plugin nativo
/// (la llamada vuelve `null` sin tocar el lado ArkTS). Este canal propio va
/// directo a `PortImagePickerPlugin` y devuelve rutas ya copiadas a caché.
const MethodChannel _channel = MethodChannel('hermes/pick_image');

Future<List<XFile>> ohosPickImages({
  required bool camera,
  int limit = 9,
}) async {
  try {
    final result = await _channel.invokeMethod<List<dynamic>>('pick', {
      'source': camera ? 'camera' : 'gallery',
      'limit': limit,
    });
    if (result == null) {
      return const [];
    }
    final paths = result.whereType<String>().toList(growable: false);
    return [for (final path in paths) XFile(path)];
  } catch (_) {
    return const [];
  }
}

/// Cierra el teclado de verdad antes de lanzar un selector del sistema.
///
/// En HarmonyOS `unfocus()` a secas no basta: al cerrarse el menú del `+`,
/// `MenuAnchor` devuelve el foco al campo de texto y el IME vuelve a subir
/// justo cuando se lanza el selector (vuelve vacío al instante). Por eso se
/// espera a que el menú termine, se quita el foco, se pide `TextInput.hide`
/// y se le da tiempo al motor a cerrar la sesión de entrada.
Future<void> waitImeHidden({int maxMs = 3500}) async {
  if (!isOhosPlatform) return;
  final binding = WidgetsBinding.instance;
  final started = DateTime.now();
  await Future<void>.delayed(const Duration(milliseconds: 250));
  FocusManager.instance.primaryFocus?.unfocus();
  await Future<void>.delayed(const Duration(milliseconds: 200));
  try {
    await SystemChannels.textInput.invokeMethod<void>('TextInput.clearClient');
    await SystemChannels.textInput.invokeMethod<void>('TextInput.hide');
  } catch (_) {
    // si el canal no responde, se sigue con la espera normal
  }
  await Future<void>.delayed(const Duration(milliseconds: 450));
  final deadline = started.add(Duration(milliseconds: maxMs));
  while (DateTime.now().isBefore(deadline) &&
      binding.lifecycleState != AppLifecycleState.resumed) {
    await Future<void>.delayed(const Duration(milliseconds: 50));
  }
}
