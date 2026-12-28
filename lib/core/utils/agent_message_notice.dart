/// Inter-agent message riding a `user` row (Desktop `AGENT_MESSAGE_RE` in
/// `user-message.tsx`). Hermes delivers these on the user role because the
/// recipient's turn runs on them, but they are not the human speaking.
final class AgentMessageNotice {
  const AgentMessageNotice({required this.sender, required this.body});

  final String sender;
  final String body;

  static AgentMessageNotice? parse(String text) {
    final match = _pattern.firstMatch(text.trim());
    if (match == null) return null;
    final sender = (match.group(1) ?? match.group(3) ?? 'agent').trim();
    if (sender.isEmpty) return null;
    return AgentMessageNotice(
      sender: sender,
      body: (match.group(4) ?? '').trim(),
    );
  }
}

final RegExp _pattern = RegExp(
  r"^(?:Message from (?:🤖\s*)?([^:\n(]{1,64}?)(?:\s*\(@([a-z0-9][a-z0-9_-]{0,63})(?:@[a-zA-Z0-9][a-zA-Z0-9_-]{0,63})?\))?:\s*|\[Message from agent '([^']{1,64})'\]\s*)([\s\S]*)$",
);
