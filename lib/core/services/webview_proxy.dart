import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../platform/platform.dart';

/// Routes the in-app WebView's loopback requests through the app's local
/// proxy while the embedded node is up on HarmonyOS.
///
/// The Dart HTTP stack already follows the local proxy via
/// `LocalProxyHttpOverrides`; ArkWeb does not, so the platform plugin sets a
/// proxy override on `webview.WebviewController.ProxyController`. Only
/// loopback hosts go through the proxy: everything else connects directly.
class WebViewProxyService {
  WebViewProxyService._();

  static const MethodChannel _channel = MethodChannel('hermes/webview_proxy');

  /// The proxy port currently installed in ArkWeb; 0 means no override.
  static int _appliedPort = 0;

  /// Applies or clears the WebView proxy override so it matches [localPort]
  /// (0 = clear). Safe to call often: a repeated port is a no-op.
  static Future<void> sync(int localPort) async {
    if (!isOhosPlatform) return;
    final target = localPort > 0 ? localPort : 0;
    if (target == _appliedPort) return;
    try {
      if (target > 0) {
        await _channel.invokeMethod<bool>('apply', {'port': target});
      } else {
        await _channel.invokeMethod<bool>('clear');
      }
      _appliedPort = target;
      debugPrint('[webview-proxy] synced port=$target');
    } on MissingPluginException {
      // Non-OHOS build or an older shell without this channel.
    } catch (error) {
      debugPrint('[webview-proxy] sync failed: ${error.runtimeType}');
    }
  }
}
