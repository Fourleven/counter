/// Settled status of a tool call from a gateway `tool.complete` event.
///
/// Conservative on purpose: a user denial is only recognised from structured
/// fields (`result.status` / `error_type`), never from free text such as
/// "permission denied". Unknown shapes fall back to failed/completed.
String toolOutcomeForEvent(Map<String, dynamic> event) {
  final result = event['result'];
  var status = '';
  var errorType = '';
  if (result is Map) {
    status = (result['status'] ?? '').toString().trim().toLowerCase();
    errorType = (result['error_type'] ?? '').toString().trim().toLowerCase();
  }
  final direct = (event['status'] ?? '').toString().trim().toLowerCase();
  if (direct.isNotEmpty) status = direct;
  if (status == 'cancelled' ||
      status == 'canceled' ||
      event['cancelled'] == true) {
    return 'cancelled';
  }
  if (status == 'denied' ||
      status == 'declined' ||
      status == 'rejected' ||
      errorType == 'approval_denied' ||
      event['denied'] == true) {
    return 'denied';
  }
  var failed = event['error'] == true;
  if (!failed && result is Map) {
    if (result['success'] == false || result['ok'] == false) {
      failed = true;
    } else if (result['error'] is String &&
        (result['error'] as String).trim().isNotEmpty) {
      failed = true;
    } else if (result['exit_code'] is int &&
        result['exit_code'] is! bool &&
        result['exit_code'] != 0) {
      failed = true;
    }
  }
  return failed ? 'failed' : 'completed';
}
