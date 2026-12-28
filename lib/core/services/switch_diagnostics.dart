// SPDX-License-Identifier: GPL-3.0-only
// SPDX-FileCopyrightText: Copyright (c) 2026 Fourleven Studio

import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// Append-only trace for instance switches. It deliberately contains no
/// credentials or token text: only ids, targets, node state and request
/// outcomes. The file lives in the app support directory
/// (`switch_diag.jsonl`) and is small enough to pull with `hdc file recv`.
class SwitchDiagnostics {
  SwitchDiagnostics._();

  static Future<void>? _tail;

  static void record(String event, [Map<String, Object?> data = const {}]) {
    final line = jsonEncode({
      't': DateTime.now().toUtc().toIso8601String(),
      'event': event,
      ...data,
    });
    _tail = (_tail ?? Future<void>.value()).then((_) async {
      try {
        final dir = await getApplicationSupportDirectory();
        final file = File('${dir.path}/switch_diag.jsonl');
        if (await file.exists() && await file.length() > 256 * 1024) {
          final rotated = File('${file.path}.1');
          if (await rotated.exists()) await rotated.delete();
          await file.rename(rotated.path);
        }
        await file.writeAsString('$line\n', mode: FileMode.append, flush: true);
      } catch (error) {
        debugPrint('[switch-diag] $error');
      }
    });
  }
}
