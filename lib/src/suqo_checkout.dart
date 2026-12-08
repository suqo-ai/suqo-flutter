import 'package:flutter/material.dart';

import 'errors.dart';
import 'log.dart';
import 'resume.dart';
import 'session.dart';
import 'suqo_provider.dart';
import 'types.dart';
import 'ui/checkout_screen.dart';
import 'urls.dart';

/// Resolves the URL [SuqoCheckout.open] loads: per-call arguments falling back to [defaults]
/// (the nearest [SuqoProvider], or null), then to the package default — identical precedence
/// to every other option `open` accepts.
///
/// A standalone, `@visibleForTesting` function rather than inline in `open` so the
/// argument-resolution and hash-param wiring can be tested directly, without pushing a route
/// or constructing a `BuildContext` — `open` always renders a real `CheckoutWebView`, which
/// `webview_flutter` cannot create under a widget tester.
@visibleForTesting
String resolveOpenUrl({
  required String sessionId,
  SuqoMode? mode,
  String? baseUrl,
  String? checkoutPath,
  String? appSuccessUrl,
  String? theme,
  String? backgroundColor,
  String? textColor,
  String? borderColor,
  String? borderSelectedColor,
  String? primaryColor,
  SuqoProvider? defaults,
}) {
  return withHashParams(
    buildCheckoutUrl(
      resolveBaseUrl(baseUrl ?? defaults?.baseUrl, mode ?? defaults?.mode),
      sessionId,
      checkoutPath ?? defaults?.checkoutPath ?? kDefaultCheckoutPath,
    ),
    appSuccessUrl: appSuccessUrl ?? defaults?.appSuccessUrl,
    theme: theme ?? defaults?.theme,
    backgroundColor: backgroundColor ?? defaults?.backgroundColor,
    textColor: textColor ?? defaults?.textColor,
    borderColor: borderColor ?? defaults?.borderColor,
    borderSelectedColor: borderSelectedColor ?? defaults?.borderSelectedColor,
    primaryColor: primaryColor ?? defaults?.primaryColor,
  );
}

/// Opens the SUQO checkout.
///
/// The host app's own backend creates the checkout session and holds its id. This opens
/// SUQO's own checkout page for that id, lets the buyer pay, and returns the outcome the
/// page verified. It makes no SUQO API calls of its own and holds no credential.
class SuqoCheckout {
  // Static-only namespace. A private constructor is the pre-Dart-3 way to say that — class
  // modifiers (`abstract final`) need Dart 3, and this package's floor is 2.18.
  const SuqoCheckout._();

  /// Pushes the payment screen and completes with exactly one [SuqoOutcome].
  ///
  /// Every named argument falls back to the nearest [SuqoProvider], then to the package
  /// default. [baseUrl] overrides [mode]; [mode] defaults to [SuqoMode.sandbox], so an app
  /// naming neither cannot take a live payment by accident.
  ///
  /// There is nothing about the buyer here. The session is created on the merchant's own
  /// backend and already carries them, so their name, email and address never pass through
  /// this SDK, never reach the device, and never end up in a log.
  ///
  /// Throws [SuqoConfigError] **before anything is shown** when [sessionId] is empty or the
  /// resolved base URL cannot produce a checkout URL.
  ///
  /// [appSuccessUrl], paired with [resumeFromUrl] on the way back, is this app's own return
  /// link for a gateway that can hand control back to it directly instead of SUQO's shared
  /// checkout domain — see [SuqoProvider.appSuccessUrl].
  ///
  /// [theme], [backgroundColor], [textColor], [borderColor], [borderSelectedColor] and
  /// [primaryColor] theme the embedded checkout page itself — `theme: 'dark'` for SUQO's
  /// built-in dark palette (overrides every colour below), or any of the five colours to keep
  /// SUQO's default for the rest. Accepted hex format, contrast-guarding and what happens to an
  /// invalid value are all the checkout page's own job, not this SDK's — see README.md
  /// "Theming the embed".
  static Future<SuqoOutcome> open(
    BuildContext context, {
    required String sessionId,
    SuqoMode? mode,
    String? baseUrl,
    String? checkoutPath,
    String? title,
    String? loadingLabel,
    bool? debug,
    SuqoEventSink? onEvent,
    String? appSuccessUrl,
    String? theme,
    String? backgroundColor,
    String? textColor,
    String? borderColor,
    String? borderSelectedColor,
    String? primaryColor,
  }) {
    final defaults = SuqoProvider.maybeOf(context);

    final resolvedDebug = debug ?? defaults?.debug ?? false;
    // Applied before anything else so a failure in the URL build below is itself loggable.
    // Idempotent: it sets one library-level boolean.
    setDebug(resolvedDebug);

    final resolvedEvents = onEvent ?? defaults?.onEvent;

    // Validated synchronously, before the route is pushed, so a caller has one failure
    // channel rather than two.
    final url = resolveOpenUrl(
      sessionId: sessionId,
      mode: mode,
      baseUrl: baseUrl,
      checkoutPath: checkoutPath,
      appSuccessUrl: appSuccessUrl,
      theme: theme,
      backgroundColor: backgroundColor,
      textColor: textColor,
      borderColor: borderColor,
      borderSelectedColor: borderSelectedColor,
      primaryColor: primaryColor,
      defaults: defaults,
    );

    // The same trimmed value `buildCheckoutUrl` resolved above, so the id the host sees on
    // every event and on the outcome is the id that was actually paid.
    final session = CheckoutSession(
      sessionId: sessionId.trim(),
      onEvent: resolvedEvents,
    );

    return _push(
      context,
      session: session,
      url: url,
      title: title ?? defaults?.title ?? 'Secure payment',
      loadingLabel:
          loadingLabel ?? defaults?.loadingLabel ?? 'Loading secure checkout',
      debug: resolvedDebug,
      onEvent: resolvedEvents,
    );
  }

  static Future<SuqoOutcome> _push(
    BuildContext context, {
    required CheckoutSession session,
    required String url,
    required String title,
    required String loadingLabel,
    required bool debug,
    SuqoEventSink? onEvent,
  }) async {
    await Navigator.of(context, rootNavigator: true).push<void>(
      PageRouteBuilder<void>(
        opaque: true,
        // Matches the React Native SDK: a trailing-edge slide, the way a pushed screen
        // moves, rather than a sheet rising from the bottom.
        transitionDuration: const Duration(milliseconds: 260),
        reverseTransitionDuration: const Duration(milliseconds: 200),
        pageBuilder: (_, __, ___) => CheckoutScreen(
          session: session,
          url: url,
          title: title,
          loadingLabel: loadingLabel,
          debug: debug,
          onEvent: onEvent,
        ),
        transitionsBuilder: (_, animation, __, child) {
          return SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(1, 0),
              end: Offset.zero,
            ).animate(
              CurvedAnimation(parent: animation, curve: Curves.easeOutCubic),
            ),
            child: child,
          );
        },
      ),
    );

    // The route is gone and its exit animation has finished. Anything that dismissed the
    // screen without going through the sheet's own handlers — a system back gesture, a
    // `Navigator.pop` from host code — lands here unsettled, and a dismissal is the honest
    // reading of it. The latch ignores this when a verified result already won.
    session.settle(const Settlement.closed());
    session.deliver();
    return session.future;
  }

  /// Re-navigates the active checkout's WebView to a URL delivered outside it — an
  /// `intent://`/custom-scheme deep link the platform handed this app directly (a return
  /// from a bank's own app, say), rather than a result posted from inside the checkout page.
  ///
  /// Only [url]'s path, query and fragment are used; they are combined with the open
  /// checkout's own, already-resolved origin — a deep link typically carries no real origin
  /// of its own (a custom scheme is not a host), and even if it did, the checkout's origin is
  /// the only one ever trusted. This is a transport for those query parameters into the
  /// checkout page's own return route, never a shortcut around it: the page still runs the
  /// same verification call and still posts its own result itself once it has, exactly as it
  /// would reaching that route by a normal in-page navigation. Nothing here settles the
  /// checkout directly from [url]'s own contents.
  ///
  /// Returns false, and logs under `debug`, when there is no checkout open to resume.
  static bool resumeFromUrl(String url) {
    final handler = activeResumeHandler;
    if (handler == null) {
      log('resume.ignored', {'reason': 'no active session'});
      return false;
    }
    return handler(url);
  }
}
