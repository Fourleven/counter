/// Categorías estables de la biblioteca publicadas por Hermes Desktop 0.20,
/// plus Counter's A2A category so machine-to-machine sessions never share the
/// human Chats page.
enum SessionCategory { chats, automation, a2a, all }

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

  static bool contains(String source) => _set.contains(source.trim());
}

/// Sources that are not human chats even though they are not automation runs.
/// A2A is agent-to-agent; bot_room is a hosted room (Counter has its own room
/// screen). Both stay in `Todo` / the dedicated A2A tab.
abstract final class NonChatSessionSources {
  static const String a2a = 'a2a';
  static const String botRoom = 'bot_room';
  static const List<String> values = <String>[a2a, botRoom];
  static const Set<String> _set = <String>{a2a, botRoom};
  static bool contains(String source) => _set.contains(source.trim());
}

extension SessionCategoryScope on SessionCategory {
  List<String> get sources => switch (this) {
    SessionCategory.automation => AutomationSessionSources.values,
    SessionCategory.a2a => const <String>[NonChatSessionSources.a2a],
    SessionCategory.chats || SessionCategory.all => const <String>[],
  };

  List<String> get excludeSources => switch (this) {
    SessionCategory.chats => const <String>[
      ...AutomationSessionSources.values,
      ...NonChatSessionSources.values,
    ],
    SessionCategory.automation ||
    SessionCategory.a2a ||
    SessionCategory.all => const <String>[],
  };

  bool includesSource(String source) => switch (this) {
    SessionCategory.chats =>
      !AutomationSessionSources.contains(source) &&
          !NonChatSessionSources.contains(source),
    SessionCategory.automation => AutomationSessionSources.contains(source),
    SessionCategory.a2a =>
      source.trim() == NonChatSessionSources.a2a,
    SessionCategory.all => true,
  };
}
