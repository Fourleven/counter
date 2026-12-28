import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/services/tailnet_acl.dart';

void main() {
  test('tailnetAclTemplate is valid JSON scoped to the tag three ports', () {
    final text = tailnetAclTemplate(targetHost: '100.64.1.2');
    final decoded = jsonDecode(text) as Map<String, dynamic>;

    expect(decoded['tagOwners'], {
      'tag:counter-app': ['autogroup:admin'],
    });
    final acls = decoded['acls'] as List<dynamic>;
    expect(acls, hasLength(1));
    final rule = acls.single as Map<String, dynamic>;
    expect(rule['action'], 'accept');
    expect(rule['src'], ['tag:counter-app']);
    expect(rule['dst'], [
      '100.64.1.2:9119',
      '100.64.1.2:9131',
      '100.64.1.2:8642',
    ]);
  });

  test('tailnetAclTemplate falls back to a placeholder when host is empty', () {
    final text = tailnetAclTemplate(targetHost: '  ');
    expect(text, contains('<Hermes 地址>:9119'));
    expect(() => jsonDecode(text), returnsNormally);
  });

  test('tailnetAclTemplate accepts a MagicDNS name and custom ports', () {
    final text = tailnetAclTemplate(
      targetHost: 'demo-host.tail1234.ts.net',
      ports: [9119, 22],
    );
    final decoded = jsonDecode(text) as Map<String, dynamic>;
    final rule =
        (decoded['acls'] as List<dynamic>).single as Map<String, dynamic>;
    expect(rule['dst'], [
      'demo-host.tail1234.ts.net:9119',
      'demo-host.tail1234.ts.net:22',
    ]);
  });
}
