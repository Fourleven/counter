/// Inner words of a mid-turn steer row (`[OUT-OF-BAND USER MESSAGE …] … [/OUT-OF-BAND USER MESSAGE]`),
/// or null when [text] is not a steer carrier. Mirrors `session_rules/turns.py:steer_marker_text`.
const String steerMarkerLead = '[OUT-OF-BAND USER MESSAGE';
const String steerMarkerClose = '[/OUT-OF-BAND USER MESSAGE]';

String? steerMarkerText(String? text) {
  if (text == null || text.isEmpty) return null;
  var start = text.indexOf(steerMarkerLead);
  if (start < 0) return null;
  final close = start + steerMarkerLead.length;
  if (text.startsWith(']', close)) {
    // Exact legacy marker: skip past its closing bracket.
    start = close + 1;
  } else {
    final newline = text.indexOf('\n', start);
    start = newline >= 0 ? newline + 1 : close;
  }
  final end = text.indexOf(steerMarkerClose, start);
  if (end < 0) return null;
  final inner = text.substring(start, end).trim();
  return inner.isEmpty ? null : inner;
}
