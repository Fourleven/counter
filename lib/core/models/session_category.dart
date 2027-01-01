/// Categorías estables de la biblioteca publicadas por Hermes Desktop 0.20,
/// plus Counter's A2A category so machine-to-machine sessions never share the
/// human Chats page.
enum SessionCategory { chats, automation, a2a, channels, all }

/// Fuentes que Hermes Agent 0.20 considera automatización.
///
/// El orden es canónico porque también se usa al serializar `sources` y
/// `exclude_sources`; no se añaden heurísticas por nombre o prefijo.
abstract final class AutomationSessionSources {
  static const List<String> values = <String>[
    'cron',
    'kanban',
    'subagent',
    'tool',
    'acp',
    'hermes_flow',
    'vulcan_delegate',
    'webhook',
    // `hermes -z` / `chat -q` one-shot runs (Desktop SIDEBAR_EXCLUDED_SOURCES).
    'oneshot',
  ];

  static const Set<String> _set = <String>{
    'cron',
    'kanban',
    'subagent',
    'tool',
    'acp',
    'hermes_flow',
    'vulcan_delegate',
    'webhook',
    'oneshot',
  };

  static bool contains(String source) => _set.contains(source.trim().toLowerCase());
}

/// Sources that are not human chats even though they are not automation runs.
/// A2A is agent-to-agent; bot_room is a hosted room (Counter has its own room
/// screen). Channels are Hermes messaging-platform sessions; they get their own
/// tab so long-lived peer threads never mix with local chats.
abstract final class ChannelSessionSources {
  static const Set<String> _set = <String>{
    'telegram', 'discord', 'whatsapp', 'whatsapp_cloud', 'slack', 'signal',
    'mattermost', 'matrix', 'email', 'sms', 'bluebubbles', 'relay',
    'weixin', 'wechat', 'qqbot', 'qq', 'feishu', 'line', 'teams', 'irc',
    'google_chat', 'buzz', 'ntfy', 'raft', 'simplex', 'photon',
  };
  static const List<String> values = <String>[
    'telegram', 'discord', 'whatsapp', 'whatsapp_cloud', 'slack', 'signal',
    'mattermost', 'matrix', 'email', 'sms', 'bluebubbles', 'relay',
    'weixin', 'wechat', 'qqbot', 'qq', 'feishu', 'line', 'teams', 'irc',
    'google_chat', 'buzz', 'ntfy', 'raft', 'simplex', 'photon',
  ];
  static bool contains(String source) => _set.contains(source.trim().toLowerCase());
}

abstract final class NonChatSessionSources {
  static const String a2a = 'a2a';
  static const String botRoom = 'bot_room';
  static const List<String> values = <String>[a2a, botRoom];
  static const Set<String> _set = <String>{a2a, botRoom};
  static bool contains(String source) => _set.contains(source.trim().toLowerCase());
}

extension SessionCategoryScope on SessionCategory {
  List<String> get sources => switch (this) {
    SessionCategory.automation => AutomationSessionSources.values,
    SessionCategory.a2a => const <String>[NonChatSessionSources.a2a],
    SessionCategory.channels => ChannelSessionSources.values,
    SessionCategory.chats || SessionCategory.all => const <String>[],
  };

  List<String> get excludeSources => switch (this) {
    SessionCategory.chats => const <String>[
      ...AutomationSessionSources.values,
      ...NonChatSessionSources.values,
      ...ChannelSessionSources.values,
    ],
    SessionCategory.automation ||
    SessionCategory.a2a ||
    SessionCategory.channels ||
    SessionCategory.all => const <String>[],
  };

  bool includesSource(String source) => switch (this) {
    SessionCategory.chats =>
      !AutomationSessionSources.contains(source) &&
          !NonChatSessionSources.contains(source) &&
          !ChannelSessionSources.contains(source),
    SessionCategory.automation => AutomationSessionSources.contains(source),
    SessionCategory.a2a =>
      source.trim() == NonChatSessionSources.a2a,
    SessionCategory.channels => ChannelSessionSources.contains(source),
    SessionCategory.all => true,
  };
}
