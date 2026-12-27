import 'package:flutter/foundation.dart';

/// Where the Nyaya Kural backend (Express API) lives. Set it at build time:
///
///   flutter build apk --release --dart-define=API_BASE_URL=https://nyayaapi.deepwebstudio.dev/api/v1
///
/// * Release builds default to the production API, so a build that forgets the flag can never ship pointing at a
///   developer machine. A release build that is given an address that is not `https://` (localhost, a LAN address,
///   plain http) refuses to start rather than send accounts and tokens somewhere unprotected.
/// * Debug and profile builds default to the staging API ([developmentUrl]), not a local backend. To use a backend on
///   this machine instead, pass --dart-define=API_BASE_URL=http://localhost:5000/api/v1 (Android emulators reach the
///   host machine at http://10.0.2.2:5000/api/v1).
///
/// Never put a secret in the app: it only needs this public address.
class ApiConfig {
  const ApiConfig._();

  /// The deployed production API.
  static const productionUrl = 'https://nyayaapi.deepwebstudio.dev/api/v1';

  /// The backend a debug or profile build talks to when no API_BASE_URL is given (the staging API).
  static const developmentUrl = 'https://nyayaapi.deepwebstudio.dev/api/v1';

  static const _fromBuild = String.fromEnvironment('API_BASE_URL');

  /// The API address this build talks to, without a trailing slash.
  static final String baseUrl = resolve(_fromBuild, release: kReleaseMode);

  /// The full address of a profile picture. The server saves a path such as `/api/v1/avatars/ID?v=VERSION`, which is joined to
  /// this API's own origin; an absolute https address is used as it is. Anything else (empty, other schemes) gives "" so no
  /// picture is requested.
  static String avatarUrl(String raw, {String? base}) {
    final r = raw.trim();
    if (r.isEmpty) return '';
    final b = Uri.tryParse(base ?? baseUrl);
    if (r.startsWith('/') && !r.startsWith('//')) {
      if (b == null || !b.hasAuthority) return '';
      return '${b.scheme}://${b.authority}$r';
    }
    final u = Uri.tryParse(r);
    if (u == null || u.host.isEmpty) return '';
    return u.isScheme('https') || (b != null && b.isScheme('http') && u.isScheme('http')) ? r : '';
  }

  /// True when the app is talking to the production API.
  static bool get isProduction => baseUrl == productionUrl;

  /// Picks the address for [fromBuild] (the `API_BASE_URL` value, possibly empty). Throws a [StateError] for a release
  /// build whose address is not a secure `https://` one.
  @visibleForTesting
  static String resolve(String fromBuild, {required bool release}) {
    var url = fromBuild.trim();
    if (url.isEmpty) url = release ? productionUrl : developmentUrl;
    while (url.endsWith('/')) {
      url = url.substring(0, url.length - 1);
    }
    if (release) {
      final u = Uri.tryParse(url);
      final host = u?.host.toLowerCase() ?? '';
      final local = host.isEmpty || host == 'localhost' || host == '10.0.2.2' || host.endsWith('.local') || RegExp(r'^(127|10|192\.168)\.|^172\.(1[6-9]|2\d|3[01])\.').hasMatch(host);
      if (u == null || u.scheme != 'https' || local) {
        throw StateError('API_BASE_URL must be a public https:// address in a release build (got "$url"). '
            'Use --dart-define=API_BASE_URL=$productionUrl');
      }
    }
    return url;
  }
}
