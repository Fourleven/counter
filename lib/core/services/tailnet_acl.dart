/// Tailnet ACL 模板：生成一段可粘进 tailnet policy 的策略文本。
///
/// 只拼文本，不解析、不校验策略本身（由 Tailscale 的 huJSON 校验）。
/// 默认只放行 `tag:counter-app` 到 Hermes 用到的三个端口：
/// 9119 Dashboard、9131 Console Agents、8642 Gateway。
String tailnetAclTemplate({
  required String targetHost,
  List<int> ports = const [9119, 9131, 8642],
  String tag = 'tag:counter-app',
  String fallbackHost = '<Hermes 地址>',
}) {
  final host = targetHost.trim().isEmpty ? fallbackHost : targetHost.trim();
  final dst = ports.map((p) => '"$host:$p"').join(', ');
  return '{\n'
      '  "tagOwners": {\n'
      '    "$tag": ["autogroup:admin"]\n'
      '  },\n'
      '  "acls": [\n'
      '    {\n'
      '      "action": "accept",\n'
      '      "src": ["$tag"],\n'
      '      "dst": [$dst]\n'
      '    }\n'
      '  ]\n'
      '}';
}
