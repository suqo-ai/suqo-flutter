// URL construction and navigation classification. Pure — no Flutter, no plugins.

import 'errors.dart';
import 'types.dart';

/// The embedded checkout route, with `:id` standing in for the checkout session id.
///
/// Configurable because this route is owned by a different repo and may be renamed. The
/// default is the route that exists today.
const String kDefaultCheckoutPath = '/c/:id';

/// Where a live checkout is served from.
const String kLiveOrigin = 'https://app.suqo.ai';

/// Where a sandbox checkout is served from.
const String kSandboxOrigin = 'https://test.suqo.ai';

String _originForMode(SuqoMode? mode) =>
    mode == SuqoMode.live ? kLiveOrigin : kSandboxOrigin;

/// Resolves the base URL [buildCheckoutUrl] loads.
///
/// An explicit [baseUrl] always wins — it is how an app points at something other than
/// `app.suqo.ai` / `test.suqo.ai` (a staging mirror, a local mock server). Otherwise [mode]
/// picks between [kLiveOrigin] and [kSandboxOrigin], defaulting to sandbox so an app that
/// names neither cannot accidentally take a live payment.
String resolveBaseUrl(String? baseUrl, [SuqoMode? mode]) {
  if (baseUrl != null && baseUrl.trim().isNotEmpty) return baseUrl;
  return _originForMode(mode);
}

/// The URL the sheet loads.
///
/// Nothing is appended to the query string, ever. NPS appends its own return parameters with
/// a literal `?` rather than `&`, so anything added to a query string that reaches a gateway
/// comes back mangled and swallows the gateway's own transaction id. That constraint is why
/// the browser SDK puts its host origin in the URL hash, and it applies equally here.
///
/// Throws [SuqoConfigError] for a base URL that is not http(s), or an empty session id.
String buildCheckoutUrl(
  String baseUrl,
  String sessionId, [
  String checkoutPath = kDefaultCheckoutPath,
]) {
  final trimmed = baseUrl.trim();
  if (!RegExp(r'^https?://', caseSensitive: false).hasMatch(trimmed)) {
    throw SuqoConfigError(
        'baseUrl must be an http(s) URL — received "$baseUrl"');
  }
  // Validated and used as the same value. Guarding on `sessionId.trim()` and then encoding
  // the raw string let ' cks_9f2c41a8 ' through as `/c/%20cks_9f2c41a8%20` — a 404 the
  // buyer meets as the generic 12-second timeout panel, for a session id that is correct
  // apart from whitespace a form or a backend response left on it.
  final id = sessionId.trim();
  if (id.isEmpty) {
    throw const SuqoConfigError('sessionId is required');
  }

  final origin = trimmed.replaceAll(RegExp(r'/+$'), '');
  final path = checkoutPath.contains(':id')
      ? checkoutPath.replaceFirst(':id', Uri.encodeComponent(id))
      : '${checkoutPath.replaceAll(RegExp(r'/+$'), '')}/${Uri.encodeComponent(id)}';

  final url = origin + (path.startsWith('/') ? path : '/$path');

  // The `^https?://` test above is a shape check, not a parse: `https://[bad/c/x`,
  // `https://a b.com:xy/c/x` and `https://@@/c/x` all satisfy it and all make `Uri.parse`
  // throw `FormatException`. That parse happens in the WebView's `initState`, where a
  // throw means the screen never renders and the awaited `open` never completes — the
  // host is left holding a future that cannot resolve. Failing here instead keeps the
  // promise this function's doc makes: a bad configuration is a `SuqoConfigError` thrown
  // before anything is shown.
  if (Uri.tryParse(url) == null) {
    throw SuqoConfigError(
        'baseUrl does not form a valid URL — received "$baseUrl"');
  }

  return url;
}

final RegExp _httpOriginRe = RegExp(r'^https?://[^/?#]*', caseSensitive: false);
final RegExp _schemeAuthorityRe =
    RegExp(r'^([a-z][a-z0-9+.-]*)://', caseSensitive: false);

/// The scheme, host and port of an http(s) URL — everything up to the first `/`, `?` or `#`.
/// Returns [url] unchanged if it is not an http(s) URL with an origin to extract.
///
/// Used to rebase a deep link onto the checkout session's actual, already-trusted origin —
/// see [resumeFromUrl] on [SuqoCheckout]. Only ever applied to a session's own url, which
/// [buildCheckoutUrl] already guarantees is http(s) — never to the deep link itself, which
/// typically names no real host at all (see [pathAndQueryOf]).
String originOf(String url) {
  final trimmed = url.trim();
  final match = _httpOriginRe.firstMatch(trimmed);
  return match != null ? match.group(0)! : trimmed;
}

/// Everything after the origin: path, query and fragment.
///
/// For an http(s) URL this strips the scheme and host like [originOf]'s complement. For
/// anything else — a custom scheme, which is what a deep link actually is — there is no real
/// host to strip: `myapp://payment-success?x=1` has nothing resembling DNS between `://` and
/// the query string, so the whole remainder is the path, exactly how a platform's own deep
/// linking already routes such a link (`myapp://profile/123` → route `/profile/123`, not
/// host `profile` path `/123`). Treating `payment-success` as an authority component and
/// discarding it the way a strict URI parse would is the one thing this function exists to
/// avoid.
String pathAndQueryOf(String url) {
  final trimmed = url.trim();
  final match = _schemeAuthorityRe.firstMatch(trimmed);
  if (match == null) {
    return trimmed; // no scheme/authority marker: already a bare path
  }

  final scheme = (match.group(1) ?? '').toLowerCase();
  final rest = trimmed.substring(match.end);
  if (scheme == 'http' || scheme == 'https') {
    return rest.replaceFirst(RegExp(r'^[^/?#]*'), '');
  }
  return rest.startsWith('/') ? rest : '/$rest';
}

/// Exact names, in append order, the checkout page's `src/lib/embed/theme.ts` reads off its
/// own URL hash. Shared with the browser SDK's `THEME_HASH_PARAMS`
/// (`js-checkout/public/suqo-checkout.js`) — the two must stay in sync.
const List<String> kThemeHashParams = [
  'theme',
  'backgroundColor',
  'textColor',
  'borderColor',
  'borderSelectedColor',
  'primaryColor',
];

/// Appends the app's own return link and/or theme/colour overrides onto the checkout URL, as
/// `#appSuccessUrl=<encoded>&theme=<encoded>&...`.
///
/// All of this rides in the hash, not the query string, for the same reason the browser SDK
/// puts its host origin there: NPS appends its own return parameters with a literal `?` rather
/// than `&`, so anything added to a query string that reaches a gateway comes back mangled. A
/// hash never leaves the WebView. The six theme/colour params ride along for the same reason —
/// `appSuccessUrl` already proved this is a safe place for host-supplied values the checkout
/// page, not the gateway, is meant to read.
///
/// Each value is skipped — not emitted at all, not emitted empty — when it is null or
/// blank/whitespace-only: most integrations need none of this, and an empty `#theme=` would be
/// worse than no hash at all — something present for the checkout page to fail trying to use.
/// A value that is given is trimmed and `Uri.encodeComponent`-encoded verbatim; this function
/// does no hex-checking or contrast-guarding of the colour values — that is the checkout page's
/// own job (`theme.ts`), exactly as it is for `js-checkout`'s `appendThemeParams`.
///
/// Returns [url] unchanged when nothing is given at all.
String withHashParams(
  String url, {
  String? appSuccessUrl,
  String? theme,
  String? backgroundColor,
  String? textColor,
  String? borderColor,
  String? borderSelectedColor,
  String? primaryColor,
}) {
  final values = <String, String?>{
    'theme': theme,
    'backgroundColor': backgroundColor,
    'textColor': textColor,
    'borderColor': borderColor,
    'borderSelectedColor': borderSelectedColor,
    'primaryColor': primaryColor,
  };

  final params = <String>[];
  if (appSuccessUrl != null && appSuccessUrl.trim().isNotEmpty) {
    params.add('appSuccessUrl=${Uri.encodeComponent(appSuccessUrl.trim())}');
  }
  for (final key in kThemeHashParams) {
    final value = values[key];
    if (value != null && value.trim().isNotEmpty) {
      params.add('$key=${Uri.encodeComponent(value.trim())}');
    }
  }

  if (params.isEmpty) return url;
  return '$url#${params.join('&')}';
}

/// What the WebView should do with a navigation it is about to start.
enum NavigationKind {
  /// Let the WebView load it.
  allow,

  /// Hand it to the OS — a bank or wallet app. The WebView cannot resolve these itself.
  handoff,

  /// Neither load nor hand off. A scheme with no business in a payment flow.
  block,
}

/// The classification of one navigation, and the scheme it was made on.
class Navigation {
  const Navigation(this.kind, this.scheme);

  final NavigationKind kind;

  /// Lower-cased, without the trailing colon. Empty for a relative or scheme-less URL.
  final String scheme;
}

/// Schemes that must never reach a navigation sink or the OS.
const Set<String> kBlockedSchemes = {'javascript', 'data', 'file', 'blob'};

final RegExp _schemeRe = RegExp(r'^([a-z][a-z0-9+.-]*):', caseSensitive: false);

/// Host of an absolute URL, lowercased; null for anything unparseable. No `Uri.parse` — a
/// malformed authority throws there, and this is a best-effort check, not a navigation gate.
final RegExp _hostRe = RegExp(r'^[a-z][a-z0-9+.-]*://(?:[^/?#@]*@)?([^/?#:]+)',
    caseSensitive: false);

String? _hostOf(String url) =>
    _hostRe.firstMatch(url.trim())?.group(1)?.toLowerCase();

/// https hosts that mean "hand this to the OS", not "load it as a page".
///
/// eSewa's mobile `deeplink` is an https App Link rather than a custom scheme like Fonepay's
/// `fonepayApp://` — so unlike a custom scheme, a WebView's navigation delegate has no signal
/// in the URL itself telling it this is an app handoff and not a normal page load. Left as
/// `allow`, the single-use link gets requested by the WebView's own navigation before Android
/// ever hands it to the eSewa app — the app then opens to report the link already spent.
/// Listed here so it is lifted to the OS before the WebView ever requests it, same as every
/// other handoff. Mirrors `APP_LINK_HANDOFF_HOSTS` in the React Native SDK (`src/urls.ts`).
const Set<String> kAppLinkHandoffHosts = {
  'rc-links.esewa.com.np',
  'links.esewa.com.np',
};

/// Classifies a navigation.
///
/// The interesting case is [NavigationKind.handoff]. ConnectIPS and NPS hand off to bank apps
/// through custom-protocol deeplinks (`fonepayApp://…`) and, on Android, `intent://` URLs. A
/// WebView resolves neither — an `intent://` navigation inside one simply fails, and an
/// unhandled custom scheme does nothing at all. Both have to be lifted out to the OS, which
/// is the single reason this function exists rather than the WebView being left to itself.
///
/// Return pages are deliberately **allowed** to load. `/payment-success` is what posts the
/// verification call; intercepting it to read the outcome off the query string would skip
/// verification entirely and report a payment nobody confirmed.
Navigation classifyNavigation(String url) {
  final match = _schemeRe.firstMatch(url.trim());
  // Relative or scheme-less: same-document.
  if (match == null) return const Navigation(NavigationKind.allow, '');

  final scheme = (match.group(1) ?? '').toLowerCase();
  if (scheme == 'http' || scheme == 'https') {
    final host = _hostOf(url);
    if (host != null && kAppLinkHandoffHosts.contains(host)) {
      return Navigation(NavigationKind.handoff, scheme);
    }
    return Navigation(NavigationKind.allow, scheme);
  }
  // about:blank, the initial load.
  if (scheme == 'about') return Navigation(NavigationKind.allow, scheme);
  if (kBlockedSchemes.contains(scheme)) {
    return Navigation(NavigationKind.block, scheme);
  }
  return Navigation(NavigationKind.handoff, scheme);
}

/// Whether [url] needs the OS rather than the WebView.
bool isAppHandoff(String url) =>
    classifyNavigation(url).kind == NavigationKind.handoff;
