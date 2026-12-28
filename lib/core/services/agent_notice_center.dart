import 'package:flutter/foundation.dart';

import '../widgets/hermes_notice.dart';

/// App-wide home for the agent notices (`notification.show`) currently shown
/// through the root Overlay as `agent-notice:<key>`.
///
/// The notice itself is drawn on the root Overlay, which outlives any
/// `ChatScreen`: keeping the [HermesNoticeHandle] in a screen's State lost it
/// when the screen went away, and a later `notification.clear` called
/// `remove(key)?.dismiss()` on an empty map — the toast stayed forever.
///
/// Handles live here instead, keyed by the notice key, so a clear from any
/// chat (or an account-scoped one) retires the notice whether or not a screen
/// is mounted. Claims follow Desktop's `store/agent-notices.ts`: one keyed
/// notice can stand for several sessions of a backend, and a scoped clear
/// only withdraws the claims it names; the notice is dismissed once no claim
/// remains.
class AgentNoticeCenter {
  AgentNoticeCenter._();

  static final AgentNoticeCenter instance = AgentNoticeCenter._();

  final Map<String, HermesNoticeHandle> _handles = <String, HermesNoticeHandle>{};

  /// `notice key` → owner tokens (`backend \u0000 session`) that raised it.
  final Map<String, Set<String>> _owners = <String, Set<String>>{};

  static const String _sep = '\u0000';

  /// The backend token of an owner: connection + profile.
  static String _backendOf(String owner) {
    final at = owner.lastIndexOf(_sep);
    return at < 0 ? owner : owner.substring(0, at);
  }

  /// Records that a session of [backend] raised the keyed notice [key].
  void claim(String key, {required String backend, required String owner}) {
    (_owners[key] ??= <String>{}).add('$backend$_sep$owner');
  }

  /// Remembers the handle showing [key] so a later clear can retire it.
  void register(String key, HermesNoticeHandle? handle) {
    if (handle == null) return;
    _handles[key] = handle;
  }

  /// Drops the claim this session holds on [key]; dismisses the notice when
  /// it was the last one (or the key had no recorded claim).
  void release(String key, {required String backend, required String owner}) {
    final owners = _owners[key];
    if (owners == null) {
      withdraw(key);
      return;
    }
    owners.remove('$backend$_sep$owner');
    if (owners.isEmpty) withdraw(key);
  }

  /// Drops every claim [backend] holds on [key] (`scope: account`): the
  /// account recovered for all its sessions.
  void releaseBackend(String key, {required String backend}) {
    final owners = _owners[key];
    if (owners == null) {
      withdraw(key);
      return;
    }
    owners.removeWhere((owner) => _backendOf(owner) == backend);
    if (owners.isEmpty) withdraw(key);
  }

  /// Withdraws the notice outright (an unscoped clear from an older gateway,
  /// or a local dismissal).
  void withdraw(String key) {
    _owners.remove(key);
    _handles.remove(key)?.dismiss();
  }

  /// Retires the notice shown for [key], if there is one.
  void dismiss(String key) => withdraw(key);

  @visibleForTesting
  bool showingForTesting(String key) => _handles.containsKey(key);

  @visibleForTesting
  int ownerCountForTesting(String key) => _owners[key]?.length ?? 0;

  @visibleForTesting
  void clearForTesting() {
    _handles.clear();
    _owners.clear();
  }
}
