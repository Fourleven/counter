// SPDX-License-Identifier: GPL-3.0-only
// SPDX-FileCopyrightText: Copyright (c) 2026 Fourleven Studio
import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:path_provider/path_provider.dart';

/// En release el texto de la excepción se pierde: el [ErrorWidget] por
/// defecto es un recuadro gris liso y la línea de consola no va a ningún
/// sitio. Esto deja los dos sitios donde un error de build se puede leer:
/// en pantalla (sale en una captura) y al final de
/// `<app support>/flutter_errors.log` (se trae con hdc).
void installCrashSurface() {
  ErrorWidget.builder = (details) => _CrashMessage(details: details);
  final previous = FlutterError.onError;
  FlutterError.onError = (details) {
    (previous ?? FlutterError.presentError)(details);
    unawaited(_appendCrashLog(details));
  };
}

Future<void> _appendCrashLog(FlutterErrorDetails details) async {
  try {
    final dir = await getApplicationSupportDirectory();
    final file = File('${dir.path}/flutter_errors.log');
    final buffer = StringBuffer()
      ..writeln('==== ${DateTime.now().toIso8601String()} ====')
      ..writeln(details.exceptionAsString())
      ..writeln(
        'library: ${details.library ?? '-'}  '
        'context: ${details.context ?? '-'}',
      )
      ..writeln(details.stack ?? '(no stack)');
    if (await file.exists() && await file.length() > 200 * 1024) {
      await file.writeAsString('', flush: true);
    }
    await file.writeAsString(
      buffer.toString(),
      mode: FileMode.append,
      flush: true,
    );
  } catch (_) {
    // Reporting a crash must never become a crash.
  }
}

class _CrashMessage extends StatelessWidget {
  const _CrashMessage({required this.details});

  final FlutterErrorDetails details;

  @override
  Widget build(BuildContext context) {
    final stack = details.stack?.toString() ?? '';
    final frames = stack.split('\n').take(14).join('\n');
    final text =
        '${details.exceptionAsString()}\n'
        '${details.library == null ? '' : 'at ${details.library}\n'}'
        '${details.context == null ? '' : '${details.context}\n'}'
        '$frames';
    return Directionality(
      textDirection: TextDirection.ltr,
      child: ClipRect(
        child: ColoredBox(
          color: const Color(0xFF7F1D1D),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Text(
              text,
              style: const TextStyle(
                color: Color(0xFFFFFFFF),
                fontSize: 11,
                height: 1.25,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
