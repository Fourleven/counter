import 'dart:io';

import 'tsnet_auto.dart';

/// Routes the app's loopback HTTP/WebSocket traffic through the single local
/// proxy. The proxy rewrites the loopback host to the active Hermes endpoint
/// and keeps the port (9119, 9131, 8642, or anything upstream adds later).
///
/// Only loopback URLs are proxied. Direct/tailnet URLs keep their normal
/// route; when no local proxy is up, loopback requests stay DIRECT.
class LocalProxyHttpOverrides extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) {
    final client = super.createHttpClient(context);
    client.findProxy = (uri) {
      if (!_isLoopback(uri.host)) return 'DIRECT';
      final status = TsnetAutoService.instance.status;
      if (!status.isRunning || status.localPort <= 0) return 'DIRECT';
      // The local proxy requires per-start random credentials. dart:io reads
      // them from the proxy configuration string, and can also refresh them
      // through the challenge callback below.
      final user = status.proxyUser;
      final pass = status.proxyPass;
      if (user.isNotEmpty && pass.isNotEmpty) {
        return 'PROXY $user:$pass@127.0.0.1:${status.localPort}';
      }
      return 'PROXY 127.0.0.1:${status.localPort}';
    };
    client.authenticateProxy = (host, port, scheme, realm) async {
      final status = TsnetAutoService.instance.status;
      if (status.proxyUser.isEmpty || status.proxyPass.isEmpty) return false;
      client.addProxyCredentials(
        host,
        port,
        realm ?? '',
        HttpClientBasicCredentials(status.proxyUser, status.proxyPass),
      );
      return true;
    };
    return client;
  }

  static bool _isLoopback(String host) {
    final h = host.toLowerCase();
    return h == '127.0.0.1' || h == 'localhost' || h == '::1';
  }
}
