import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dartssh2/dartssh2.dart';

import 'tsnet_auto.dart';

/// SSH 走应用节点：当内置节点在跑、目标是 tailnet 地址（100.64.0.0/10 的 IP
/// 或 *.ts.net 名字）时，
/// 先向本地代理（127.0.0.1:localPort）发 CONNECT，再把隧道 socket 交给
/// dartssh2。别的地址（公网）照旧直连。
///
/// 本地代理只放行 tailnet 和当前 Hermes 目标（见 Go 的 proxyTargetFor），
/// 并要 per-start 随机凭据（407），所以这里必须带上 Proxy-Authorization。
bool isTailnetIPv4(String host) {
  final parts = host.split('.');
  if (parts.length != 4) return false;
  final nums = <int>[];
  for (final p in parts) {
    final v = int.tryParse(p);
    if (v == null || v < 0 || v > 255) return false;
    nums.add(v);
  }
  return nums[0] == 100 && nums[1] >= 64 && nums[1] <= 127;
}

/// True for tailnet MagicDNS names such as `demo-host.tail1234.ts.net`.
bool isTailnetDNSName(String host) {
  final h = host.trim().toLowerCase();
  return h.length > '.ts.net'.length && h.endsWith('.ts.net');
}

/// True for a tailnet address: CGNAT IPv4 literal or a `.ts.net` name.
bool isTailnetHost(String host) => isTailnetIPv4(host) || isTailnetDNSName(host);

/// Opens the SSH socket for [host]:[port]. Uses the local proxy tunnel when
/// the app's node is up and the host is a tailnet address; direct otherwise.
Future<SSHSocket> openSshSocket(
  String host,
  int port, {
  Duration? timeout,
}) async {
  final status = TsnetAutoService.instance.status;
  if (status.isRunning && status.localPort > 0 && isTailnetHost(host)) {
    return connectTunnelledSocket(
      proxyHost: '127.0.0.1',
      proxyPort: status.localPort,
      proxyUser: status.proxyUser,
      proxyPass: status.proxyPass,
      host: host,
      port: port,
      timeout: timeout ?? const Duration(seconds: 12),
    );
  }
  return SSHSocket.connect(host, port, timeout: timeout);
}

/// Sends `CONNECT host:port` to the local HTTP proxy and wraps the tunnelled
/// socket as an [SSHSocket]. The response headers are consumed here; any bytes
/// that arrive in the same chunk after `\r\n\r\n` (an early SSH banner) are
/// kept for the SSH stream.
Future<SSHSocket> connectTunnelledSocket({
  required String proxyHost,
  required int proxyPort,
  required String proxyUser,
  required String proxyPass,
  required String host,
  required int port,
  Duration timeout = const Duration(seconds: 12),
}) async {
  final socket = await Socket.connect(proxyHost, proxyPort, timeout: timeout);
  final authority = host.contains(':') ? '[$host]:$port' : '$host:$port';
  final credentials = base64Encode(utf8.encode('$proxyUser:$proxyPass'));
  socket.write('CONNECT $authority HTTP/1.1\r\n'
      'Host: $authority\r\n'
      'Proxy-Authorization: Basic $credentials\r\n'
      '\r\n');
  await socket.flush();

  final streamController = StreamController<Uint8List>();
  final headBuffer = BytesBuilder(copy: false);
  final headerReady = Completer<String>();
  var headerDone = false;

  void abort(Object error) {
    if (!headerReady.isCompleted) headerReady.completeError(error);
    if (!streamController.isClosed) streamController.close();
  }

  socket.listen(
    (data) {
      if (!headerDone) {
        headBuffer.add(data);
        final bytes = headBuffer.toBytes();
        final end = _headerEnd(bytes);
        if (end < 0) return;
        headerDone = true;
        final head = latin1.decode(bytes.sublist(0, end));
        headerReady.complete(head);
        final rest = bytes.sublist(end + 4);
        if (rest.isNotEmpty) streamController.add(rest);
        return;
      }
      streamController.add(data);
    },
    onError: (Object error, StackTrace stack) => abort(error),
    onDone: () {
      if (!headerDone && !headerReady.isCompleted) {
        abort(const SocketException('local proxy closed before CONNECT reply'));
      }
      if (!streamController.isClosed) streamController.close();
    },
    cancelOnError: true,
  );

  final String head;
  try {
    head = await headerReady.future.timeout(timeout);
  } catch (e) {
    socket.destroy();
    rethrow;
  }
  final statusLine = head.split('\r\n').first;
  if (!statusLine.contains(' 200')) {
    socket.destroy();
    throw SocketException('local proxy refused CONNECT $authority: $statusLine');
  }
  return _TunnelledSocket(socket, streamController.stream);
}

int _headerEnd(Uint8List bytes) {
  for (var i = 0; i + 3 < bytes.length; i++) {
    if (bytes[i] == 13 &&
        bytes[i + 1] == 10 &&
        bytes[i + 2] == 13 &&
        bytes[i + 3] == 10) {
      return i;
    }
  }
  return -1;
}

class _TunnelledSocket implements SSHSocket {
  _TunnelledSocket(this._socket, this._stream);

  final Socket _socket;
  final Stream<Uint8List> _stream;

  @override
  Stream<Uint8List> get stream => _stream;

  @override
  StreamSink<List<int>> get sink => _socket;

  @override
  Future<void> get done => _socket.done.then((_) {});

  @override
  Future<void> close() async {
    await _socket.close();
  }

  @override
  void destroy() {
    _socket.destroy();
  }

  @override
  String toString() {
    final a = _socket.remoteAddress.host;
    return '_TunnelledSocket($a:${_socket.remotePort})';
  }
}
