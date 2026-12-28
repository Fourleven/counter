import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/services/local_proxy_socket.dart';

void main() {
  group('isTailnetIPv4', () {
    test('accepts 100.64.0.0/10', () {
      expect(isTailnetIPv4('100.64.0.1'), isTrue);
      expect(isTailnetIPv4('100.64.1.2'), isTrue);
      expect(isTailnetIPv4('100.127.255.255'), isTrue);
    });

    test('rejects everything else', () {
      expect(isTailnetIPv4('100.63.255.255'), isFalse);
      expect(isTailnetIPv4('100.128.0.1'), isFalse);
      expect(isTailnetIPv4('8.8.8.8'), isFalse);
      expect(isTailnetIPv4('127.0.0.1'), isFalse);
      expect(isTailnetIPv4('demo-host'), isFalse);
      expect(isTailnetIPv4('::1'), isFalse);
      expect(isTailnetIPv4('100.64.1'), isFalse);
      expect(isTailnetIPv4('100.64.1.999'), isFalse);
    });
  });

  group('isTailnetDNSName', () {
    test('accepts .ts.net names', () {
      expect(isTailnetDNSName('demo-host.tail1234.ts.net'), isTrue);
      expect(isTailnetDNSName('X.TS.NET'), isTrue);
      expect(isTailnetDNSName('.ts.net'), isFalse);
      expect(isTailnetDNSName('ts.net'), isFalse);
      expect(isTailnetDNSName('evil.ts.net.example.com'), isFalse);
      expect(isTailnetHost('demo-host.tail1234.ts.net'), isTrue);
      expect(isTailnetHost('100.64.1.2'), isTrue);
      expect(isTailnetHost('example.com'), isFalse);
    });
  });

  group('connectTunnelledSocket', () {
    test('sends CONNECT with proxy auth and keeps an early banner', () async {
      final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final headBuf = BytesBuilder();
      var request = '';
      final servedReady = Completer<void>();
      final echo = Completer<String>();
      var headDone = false;

      server.listen((s) {
        s.listen((d) {
          if (!headDone) {
            headBuf.add(d);
            final text = latin1.decode(headBuf.toBytes());
            if (text.contains('\r\n\r\n')) {
              headDone = true;
              request = text;
              servedReady.complete();
              // Reply + SSH banner in one write: the banner is the leftover
              // that arrives in the same chunk as the response headers.
              s.write('HTTP/1.1 200 Connection Established\r\n\r\nSSH-2.0-test\r\n');
              s.flush();
            }
            return;
          }
          if (!echo.isCompleted) echo.complete(latin1.decode(d));
        });
      });

      final ssh = await connectTunnelledSocket(
        proxyHost: '127.0.0.1',
        proxyPort: server.port,
        proxyUser: 'counter-abc',
        proxyPass: 'secret',
        host: '100.64.1.2',
        port: 22,
      );
      await servedReady.future;
      expect(request.split('\r\n').first, 'CONNECT 100.64.1.2:22 HTTP/1.1');
      expect(
          request,
          contains('Proxy-Authorization: Basic '
              '${base64Encode(utf8.encode('counter-abc:secret'))}'));

      final banner = StringBuffer();
      final bannerReady = Completer<void>();
      ssh.stream.listen((d) {
        banner.write(latin1.decode(d));
        if (!bannerReady.isCompleted &&
            banner.toString().contains('SSH-2.0-test')) {
          bannerReady.complete();
        }
      });
      await bannerReady.future.timeout(const Duration(seconds: 3));
      expect(banner.toString(), contains('SSH-2.0-test'));

      // The tunnel is bidirectional after the handshake.
      ssh.sink.add(utf8.encode('ping'));
      expect(await echo.future.timeout(const Duration(seconds: 3)), 'ping');

      ssh.destroy();
      await server.close();
    });

    test('throws when the proxy answers 407', () async {
      final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((s) {
        final buf = BytesBuilder();
        s.listen((d) {
          buf.add(d);
          if (latin1.decode(buf.toBytes()).contains('\r\n\r\n')) {
            s.write('HTTP/1.1 407 Proxy Authentication Required\r\n\r\n');
            s.flush().then((_) => s.close());
          }
        });
      });

      await expectLater(
        connectTunnelledSocket(
          proxyHost: '127.0.0.1',
          proxyPort: server.port,
          proxyUser: 'u',
          proxyPass: 'p',
          host: '100.64.1.2',
          port: 22,
        ),
        throwsA(isA<SocketException>()),
      );
      await server.close();
    });
  });
}
