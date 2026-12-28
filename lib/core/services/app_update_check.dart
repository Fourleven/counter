import 'package:http/http.dart' as http;

import '../counter/counter_brand.dart';

/// SharedPreferences key: whether the app checks GitHub for a newer Counter
/// release when it launches (default on; the About switch turns it off).
const String kAppUpdateAutoCheckPref = 'app_update_auto_check';

final class AppReleaseCheck {
  const AppReleaseCheck({required this.tag, required this.newer});

  final String tag;
  final bool newer;
}

/// Reads the latest Counter release tag from the GitHub redirect (no API, no
/// token) and compares it with [currentVersion] (`version+build`). Returns null
/// when the network or the redirect fails; throws nothing.
Future<AppReleaseCheck?> checkLatestAppRelease({
  required String currentVersion,
  http.Client? client,
}) async {
  final own = client == null;
  final c = client ?? http.Client();
  try {
    final req = http.Request(
      'GET',
      Uri.parse('${CounterBrand.repoUrl}/releases/latest'),
    );
    req.followRedirects = false;
    final res = await c.send(req).timeout(const Duration(seconds: 12));
    final location = res.headers['location'] ?? '';
    await res.stream.drain<void>();
    if (res.statusCode < 300 || res.statusCode >= 400 || location.isEmpty) {
      return null;
    }
    final segments = Uri.parse(location).pathSegments;
    final tag = segments.isEmpty ? '' : segments.last;
    if (tag.isEmpty) return null;
    final latest = RegExp(
      r'^v?(\d+(?:\.\d+)+)(?:-ohos\.(\d+))?',
    ).firstMatch(tag);
    final latestBase = latest?.group(1) ?? '';
    final latestBuild = int.tryParse(latest?.group(2) ?? '') ?? 0;
    final parts = currentVersion.split('+');
    final currentBase = parts.first.split('-').first;
    final currentBuild = parts.length > 1
        ? int.tryParse(parts[1]) ?? 0
        : 0;
    final byBase = compareAppVersions(latestBase, currentBase);
    final newer =
        latestBase.isNotEmpty &&
        (byBase > 0 || (byBase == 0 && latestBuild > currentBuild));
    return AppReleaseCheck(tag: tag, newer: newer);
  } catch (_) {
    return null;
  } finally {
    if (own) c.close();
  }
}

/// Numeric dotted-version comparison: -1, 0 or 1.
int compareAppVersions(String a, String b) {
  final pa = a.split('.').map((p) => int.tryParse(p) ?? 0).toList();
  final pb = b.split('.').map((p) => int.tryParse(p) ?? 0).toList();
  final n = pa.length > pb.length ? pa.length : pb.length;
  for (var i = 0; i < n; i++) {
    final va = i < pa.length ? pa[i] : 0;
    final vb = i < pb.length ? pb[i] : 0;
    if (va != vb) return va < vb ? -1 : 1;
  }
  return 0;
}
