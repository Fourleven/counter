import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'connection_manager.dart';
import '../utils/vpn_interface.dart';
import 'switch_diagnostics.dart';
import 'tsnet_auto.dart';

/// Keeps the single built-in node pointed at the active saved instance.
///
/// Every embedded connection stores its real Hermes endpoint. Upstream's
/// instance switcher changes [ConnectionManager.activeConnectionId]; this
/// connector turns that into one native SetTarget call, so switching
/// instances behaves like switching direct connections: one active instance,
/// one node, one auth key.
class EmbeddedTunnelConnector {
  EmbeddedTunnelConnector({required this.connections, required this.auto});

  /// Set once at startup so the built-in-node settings page can update the
  /// active connection when the person edits its target.
  static EmbeddedTunnelConnector? current;

  final ConnectionManager connections;
  final TsnetAutoService auto;

  bool _started = false;

  void start() {
    if (_started) return;
    _started = true;
    connections.activeConnectionId.addListener(_activeChanged);
    _activeChanged();
  }

  void stop() {
    if (!_started) return;
    _started = false;
    connections.activeConnectionId.removeListener(_activeChanged);
  }

  void _activeChanged() {
    unawaited(
      ensureActive(connections.activeConnectionId.value)
          .catchError((Object error) {
            debugPrint('[embedded] retarget failed (${error.runtimeType})');
          }),
    );
  }

  /// Switches the node before the active connection is published, so the new
  /// screen never sends its token to the previous backend (which would turn a
  /// valid session into a 401 and ask for a fresh login).
  Future<void> prepareActive(String? id) async {
    if (id == null) return;
    final conn = _find(id);
    if (conn == null) return;
    if (conn.sshGateway) {
      await auto.pauseForDirect();
      return;
    }
    final embedded =
        conn.isEmbedded ||
        (conn.onDeviceLoopback && conn.kind == InstanceKind.tailscale);
    if (conn.routeMode == ConnectionRouteMode.directOnly) {
      setAutoDirect(conn.id, true);
      await auto.pauseForDirect();
      return;
    }
    if (conn.routeMode == ConnectionRouteMode.auto) {
      setAutoDirect(conn.id, await vpnInterfaceActive());
      if (autoDirectFor(conn.id)) {
        await auto.pauseForDirect();
        return;
      }
    } else {
      setAutoDirect(conn.id, false);
    }
    if (!embedded) {
      // A direct/SSH connection uses the system network; stop the app node so
      // the two identities are not both kept alive behind the user's back.
      await auto.pauseForDirect();
      return;
    }
    final target = _targetFor(conn);
    if (target == null) {
      // endpoint of its own. Never copy the current global target into it:
      // after using a cloud instance that would silently rewrite a local
      // instance to the cloud and make the next switch unreachable.
      throw StateError(
        '[embedded] ${conn.label}: no stored target; edit it first',
      );
    }
    final previousHost = auto.targetHost;
    final previousPort = auto.targetPort;
    SwitchDiagnostics.record('switch.prepare', {
      'id': conn.id,
      'target': '${target.host}:${target.port}',
      'previous': '$previousHost:$previousPort',
    });
    final port = await auto.useTarget(
      targetHost: target.host,
      targetPort: target.port,
    );
    await auto.refresh();
    final status = auto.status;
    final targetApplied =
        status.isRunning &&
        status.targetHost.trim().toLowerCase() ==
            target.host.trim().toLowerCase() &&
        status.targetPort == target.port;
    if (port <= 0 || !targetApplied) {
      SwitchDiagnostics.record('switch.prepare_failed', {
        'id': conn.id,
        'target': '${target.host}:${target.port}',
        'port': port,
        'phase': status.phase,
        'actual': '${status.targetHost}:${status.targetPort}',
      });
      // Best effort: put the old target back if retargeting failed halfway.
      if (previousHost.isNotEmpty && previousPort > 0) {
        await auto
            .useTarget(targetHost: previousHost, targetPort: previousPort)
            .catchError((Object _) => -1);
      }
      throw StateError(
        '[embedded] ${conn.label}: target ${target.host}:${target.port} '
        'not applied ($port, ${status.phase}, '
        '${status.targetHost}:${status.targetPort})',
      );
    }
    SwitchDiagnostics.record('switch.prepare_ok', {
      'id': conn.id,
      'target': '${target.host}:${target.port}',
      'localPort': status.localPort,
      'phase': status.phase,
    });
    final changed =
        previousHost.trim().toLowerCase() != target.host.trim().toLowerCase() ||
        previousPort != target.port;
    if (changed && status.localPort > 0) {
      // Preflight the new target before publishing the switch: a 502 from the
      // relay (or a dead backend) must leave the previous instance active
      // instead of switching the user into an empty list.
      final reachable = await _warmTarget(status.localPort);
      if (!reachable) {
        if (previousHost.isNotEmpty && previousPort > 0) {
          await auto
              .useTarget(targetHost: previousHost, targetPort: previousPort)
              .catchError((Object _) => -1);
          await auto.refresh().catchError((Object _) {});
        }
        throw StateError(
          '[embedded] ${conn.label}: target ${target.host}:${target.port} '
          'warm-up failed',
        );
      }
    }
  }

  /// One request through the new target, awaited before publishing the
  /// switch. 2xx/401/403 mean Hermes answered (a credential wall is still a
  /// reachable backend); 5xx/timeout means the relay or backend is down and
  /// the caller must stay on the previous target.
  Future<bool> _warmTarget(int localPort) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 6);
    try {
      final request = await client
          .getUrl(Uri.parse('http://127.0.0.1:$localPort/login'))
          .timeout(const Duration(seconds: 6));
      request.headers.set(HttpHeaders.connectionHeader, 'keep-alive');
      final response = await request.close().timeout(
        const Duration(seconds: 6),
      );
      await response.drain<void>();
      final code = response.statusCode;
      SwitchDiagnostics.record('switch.warm', {
        'localPort': localPort,
        'status': code,
      });
      return code == 200 || code == 401 || code == 403;
    } catch (error) {
      SwitchDiagnostics.record('switch.warm_failed', {
        'localPort': localPort,
        'error': '${error.runtimeType}',
      });
      return false;
    } finally {
      client.close(force: true);
    }
  }

  Future<void> ensureActive(String? id) async {
    await prepareActive(id);
  }

  /// The built-in-node settings page changed the target of the active
  /// instance: persist it on that connection before retargeting the node.
  Future<void> updateActiveTarget(EmbeddedTarget target) async {
    final id = connections.activeConnectionId.value;
    if (id == null) return;
    final conn = _find(id);
    if (conn == null) return;
    if (!conn.isEmbedded &&
        !(conn.onDeviceLoopback && conn.kind == InstanceKind.tailscale)) {
      return;
    }
    await connections.upsertConnection(
      conn.copyWith(
        embeddedTargetHost: target.host,
        embeddedTargetPort: target.port,
      ),
    );
    await ensureActive(id);
  }

  SavedConnection? _find(String id) {
    for (final conn in connections.getConnections()) {
      if (conn.id == id) return conn;
    }
    return null;
  }

  EmbeddedTarget? _targetFor(SavedConnection conn) {
    final host = conn.embeddedTargetHost?.trim() ?? '';
    final port = conn.embeddedTargetPort;
    if (host.isNotEmpty && port != null) {
      return EmbeddedTarget(host, port);
    }
    // Connections saved before per-instance targets existed have no stored
    // endpoint. The current global target is not a safe guess: it may be the
    // cloud instance selected a moment ago, and copying it would make this
    // connection permanently point at the wrong Hermes.
    return null;
  }
}
