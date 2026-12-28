/// Process-wide identity of the connection that currently owns the loopback
/// proxy. All embedded connections share `127.0.0.1:<port>`, so a client left
/// over from the previous instance must not send its token to the new target
/// (or refresh it there) while a switch is in flight.
class EmbeddedRoute {
  EmbeddedRoute._();

  static String? activeOwner;
  static int epoch = 0;
  static bool enabled = false;

  static bool isLoopbackBaseUrl(String baseUrl) {
    final host = Uri.tryParse(baseUrl)?.host.toLowerCase();
    return host == '127.0.0.1' || host == 'localhost' || host == '::1';
  }

  static void beginSwitch() {
    enabled = true;
    epoch++;
    activeOwner = null;
  }

  static void published(String owner) {
    enabled = true;
    epoch++;
    activeOwner = owner;
  }

  static bool isCurrent(String owner, String baseUrl) {
    if (!enabled || owner.isEmpty) return true;
    if (!isLoopbackBaseUrl(baseUrl)) return true;
    final active = activeOwner;
    return active != null && active == owner;
  }

  static void resetForTesting() {
    enabled = false;
    activeOwner = null;
    epoch = 0;
  }
}

/// A request from a connection that no longer owns the loopback proxy.
/// Deliberately not an auth failure: it must never clear the stored token or
/// open the login sheet.
class DashboardTargetChanged implements Exception {
  const DashboardTargetChanged();

  @override
  String toString() => 'DashboardTargetChanged';
}
