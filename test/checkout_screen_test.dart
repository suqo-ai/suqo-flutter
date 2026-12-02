import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:suqo_checkout/src/bridge.dart';
import 'package:suqo_checkout/src/resume.dart' as resume;
import 'package:suqo_checkout/src/session.dart';
import 'package:suqo_checkout/src/suqo_checkout.dart';
import 'package:suqo_checkout/src/types.dart';
import 'package:suqo_checkout/src/ui/checkout_screen.dart';
import 'package:suqo_checkout/src/ui/checkout_webview.dart';
import 'package:suqo_checkout/src/ui/error_state.dart';

/// The screen with its WebView stubbed out.
///
/// `webview_flutter` renders a platform view the widget tester cannot create, so these
/// tests drive the screen's own state machine — deadlines, phases, settling — through the
/// handlers the real WebView would otherwise call. The WebView itself is covered by the
/// manual run against a real checkout page.
class Harness {
  Harness(this.session, this.events);

  final CheckoutSession session;
  final List<SuqoEvent> events;
  late WebViewHandlers handlers;

  /// How many times the screen asked the WebView to reload the current page, rather than
  /// remounting it on the original checkout URL.
  int reloads = 0;

  /// Every URL the screen asked the WebView to navigate to via `resumeFromUrl`, in order.
  final List<String> navigated = <String>[];

  /// Stands in for a message arriving on the JavaScript channel.
  void send(InboundMessage message) => handlers.onMessage(message);
}

Future<Harness> pumpScreen(
  WidgetTester tester, {
  String loadingLabel = 'Loading secure checkout',
  String url = 'https://test.suqo.ai/c/cks_abc',
}) async {
  final events = <SuqoEvent>[];
  final session = CheckoutSession(sessionId: 'cks_abc', onEvent: events.add);
  final harness = Harness(session, events);

  await tester.pumpWidget(
    MaterialApp(
      home: CheckoutScreen(
        session: session,
        url: url,
        title: 'Secure payment',
        loadingLabel: loadingLabel,
        debug: false,
        onEvent: events.add,
        webViewBuilder: (handlers) {
          harness.handlers = handlers;
          // What the real CheckoutWebView does at the end of its initState.
          handlers.onReloader?.call(() async => harness.reloads++);
          handlers.onNavigator?.call((url) async => harness.navigated.add(url));
          return const SizedBox.expand();
        },
      ),
    ),
  );

  return harness;
}

void main() {
  testWidgets('starts on the loading state, with the label under the spinner',
      (tester) async {
    await pumpScreen(tester);

    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('Loading secure checkout'), findsOneWidget);
    expect(find.text('Secure payment'), findsOneWidget);
  });

  testWidgets('an empty loading label leaves the spinner alone',
      (tester) async {
    await pumpScreen(tester, loadingLabel: '');

    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('Loading secure checkout'), findsNothing);
  });

  testWidgets('reports open as soon as it mounts', (tester) async {
    final harness = await pumpScreen(tester);
    expect(harness.events.map((e) => e.type), contains('open'));
  });

  testWidgets('a host that calls setState from onEvent is not torn down',
      (tester) async {
    // The screen mounts during the pushing frame's build, so `open` used to reach the host
    // mid-build and anything that rebuilt there threw "setState() called during build" —
    // which is what a host does with these events, and what the example app does.
    final events = <SuqoEvent>[];
    final session = CheckoutSession(sessionId: 'cks_abc');

    await tester.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (context, setState) => CheckoutScreen(
            session: session,
            url: 'https://test.suqo.ai/c/cks_abc',
            title: 'Secure payment',
            loadingLabel: '',
            debug: false,
            onEvent: (event) => setState(() => events.add(event)),
            webViewBuilder: (_) => const SizedBox.expand(),
          ),
        ),
      ),
    );

    expect(tester.takeException(), isNull);
    expect(events.map((e) => e.type), contains('open'));
  });

  testWidgets('suqo:ready drops the loading state', (tester) async {
    final harness = await pumpScreen(tester);

    harness.send(const ReadyMessage());
    await tester.pump();

    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(harness.events.map((e) => e.type), contains('ready'));
  });

  testWidgets('the alive deadline paints the failure panel', (tester) async {
    final harness = await pumpScreen(tester);

    await tester.pump(kAliveDeadline + const Duration(seconds: 1));

    expect(find.text("Couldn't reach the payment page"), findsOneWidget);
    expect(
      harness.events.where((e) => e.type == 'load_timeout').map((e) => e.stage),
      ['alive'],
    );
  });

  testWidgets('retrying past ready reloads the current page, not the checkout',
      (tester) async {
    // The buyer is at the gateway when its page fails. Remounting the WebView would
    // reload the ORIGINAL checkout URL and discard the payment session they are in the
    // middle of, so the retry has to reload where they actually are.
    final harness = await pumpScreen(tester);

    harness.send(const ReadyMessage());
    harness.send(const GatewayMessage());
    await tester.pump();

    harness.handlers.onLoadError();
    await tester.pump();
    expect(find.byType(ErrorState), findsOneWidget);
    expect(harness.session.settled, isFalse);

    await tester.tap(find.text('Try again'));
    await tester.pump();

    expect(harness.reloads, 1);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
  });

  testWidgets('a post-ready retry arms no deadline of its own', (tester) async {
    // `suqo:alive` and `suqo:ready` belong to SUQO's own page. After the gateway leg the
    // buyer is on someone else's, which will never send either — arming a deadline there
    // would paint the panel again over a gateway that is loading perfectly well.
    final harness = await pumpScreen(tester);

    harness.send(const ReadyMessage());
    harness.send(const GatewayMessage());
    await tester.pump();
    harness.handlers.onLoadError();
    await tester.pump();

    await tester.tap(find.text('Try again'));
    await tester.pump();

    await tester.pump(kAliveDeadline + kReadyDeadline);
    expect(find.byType(ErrorState), findsNothing);
  });

  testWidgets('retrying cancels the previous attempt\'s ready timer',
      (tester) async {
    // alive at t=1 arms ready for t=26. A load error paints the panel, and the buyer
    // retries at t=24. The first attempt's ready timer used to survive into the second
    // and fire at t=26, painting "taking too long" two seconds into a fresh load.
    final harness = await pumpScreen(tester);

    harness.send(const AliveMessage());
    await tester.pump(const Duration(seconds: 1));

    harness.handlers.onLoadError();
    await tester.pump();
    expect(find.byType(ErrorState), findsOneWidget);

    await tester.pump(const Duration(seconds: 23));
    await tester.tap(find.text('Try again'));
    await tester.pump();

    // Past where the stranded timer from the first attempt would have fired.
    await tester.pump(const Duration(seconds: 4));
    expect(find.byType(ErrorState), findsNothing);
    expect(
      harness.events.where((e) => e.type == 'load_timeout'),
      isEmpty,
    );
  });

  testWidgets('suqo:alive disarms that deadline and arms the ready one',
      (tester) async {
    final harness = await pumpScreen(tester);

    harness.send(const AliveMessage());
    // Well past the alive deadline, but alive already arrived.
    await tester.pump(kAliveDeadline + const Duration(seconds: 1));
    expect(find.byType(ErrorState), findsNothing);

    // The ready deadline is the one running now.
    await tester.pump(kReadyDeadline);
    expect(find.text('The payment page is taking too long'), findsOneWidget);
  });

  testWidgets('a second suqo:alive does not strand a timer that fires later',
      (tester) async {
    // The React Native SDK reassigns its ready timer without cancelling the first, so a
    // second `alive` orphans one that later paints the error panel over a ready screen.
    final harness = await pumpScreen(tester);

    harness.send(const AliveMessage());
    await tester.pump(const Duration(seconds: 5));
    harness.send(const AliveMessage());
    harness.send(const ReadyMessage());
    await tester.pump();

    expect(find.byType(ErrorState), findsNothing);

    // Long past both deadlines. Nothing orphaned may fire.
    await tester.pump(kReadyDeadline + const Duration(seconds: 5));
    expect(find.byType(ErrorState), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('suqo:gateway leaves the screen exactly as it is',
      (tester) async {
    final harness = await pumpScreen(tester);

    harness.send(const GatewayMessage());
    await tester.pump();

    // The gateway's own page is what the buyer sees next, inside this same WebView.
    expect(find.byType(ErrorState), findsNothing);
    expect(harness.events.map((e) => e.type), contains('gateway'));

    await tester.pump(kReadyDeadline + const Duration(seconds: 5));
    expect(find.byType(ErrorState), findsNothing);
  });

  testWidgets('suqo:resize is reported but resizes nothing', (tester) async {
    // The screen is full height and the page scrolls inside it.
    final harness = await pumpScreen(tester);

    harness.send(const ResizeMessage(412));
    await tester.pump();

    final resize = harness.events.firstWhere((e) => e.type == 'resize');
    expect(resize.height, 412);
  });

  testWidgets('suqo:unavailable is reported but settles nothing',
      (tester) async {
    // No payment was attempted, so reporting a failure would be a lie. The buyer dismisses,
    // which settles as closed.
    final harness = await pumpScreen(tester);

    harness.send(const UnavailableMessage(SuqoUnavailableReason.noCustomer));
    await tester.pump();

    expect(harness.session.settled, isFalse);
    expect(
      harness.events.firstWhere((e) => e.type == 'unavailable').reason,
      SuqoUnavailableReason.noCustomer,
    );
  });

  testWidgets('suqo:result settles the session', (tester) async {
    final harness = await pumpScreen(tester);

    harness.send(const ResultMessage('success', {'pidx': 'k1'}, 'Verified'));
    await tester.pump();

    expect(harness.session.settled, isTrue);
    expect(harness.session.outcome, isA<SuqoSuccess>());
  });

  testWidgets('a duplicate result does not settle twice', (tester) async {
    // The protocol delivers one result over several paths on purpose.
    final harness = await pumpScreen(tester);

    harness.send(const ResultMessage('success', {'pidx': 'k1'}, null));
    harness.send(const ResultMessage('failed', {}, null));
    await tester.pump();

    expect(harness.session.outcome, isA<SuqoSuccess>());
  });

  testWidgets('a cancelled result stays distinct from a failed one',
      (tester) async {
    final harness = await pumpScreen(tester);

    harness.send(const ResultMessage('cancelled', {}, null));
    await tester.pump();

    expect((harness.session.outcome! as SuqoFailure).status,
        SuqoFailureStatus.cancelled);
  });

  testWidgets('the back button settles as closed', (tester) async {
    final harness = await pumpScreen(tester);

    await tester.tap(find.byTooltip('Go back'));
    await tester.pump();

    expect(harness.session.outcome, isA<SuqoClosed>());
  });

  testWidgets('a load error paints the failure panel', (tester) async {
    final harness = await pumpScreen(tester);

    harness.handlers.onLoadError();
    await tester.pump();

    expect(find.text("Couldn't load the payment page"), findsOneWidget);
    expect(harness.events.map((e) => e.type), contains('load_error'));
  });

  testWidgets('retry returns to loading and re-arms the deadline',
      (tester) async {
    await pumpScreen(tester);

    await tester.pump(kAliveDeadline + const Duration(seconds: 1));
    expect(find.byType(ErrorState), findsOneWidget);

    await tester.tap(find.text('Try again'));
    await tester.pump();
    expect(find.byType(ErrorState), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    // The fresh attempt gets the full budget again.
    await tester.pump(kAliveDeadline + const Duration(seconds: 1));
    expect(find.byType(ErrorState), findsOneWidget);
  });

  testWidgets('close from the failure panel settles as closed', (tester) async {
    final harness = await pumpScreen(tester);

    await tester.pump(kAliveDeadline + const Duration(seconds: 1));
    await tester.tap(find.text('Close'));
    await tester.pump();

    expect(harness.session.outcome, isA<SuqoClosed>());
  });

  testWidgets('a verified result arriving after a dismissal still wins',
      (tester) async {
    // Reporting `closed` there would tell the app nothing happened while the money moved.
    final harness = await pumpScreen(tester);

    await tester.tap(find.byTooltip('Go back'));
    harness.send(const ResultMessage('success', {'pidx': 'k1'}, null));
    await tester.pump();

    expect(harness.session.outcome, isA<SuqoSuccess>());
  });

  group('SuqoCheckout.resumeFromUrl', () {
    testWidgets(
        "rebuilds the deep link onto the checkout's own origin and navigates there",
        (tester) async {
      final harness = await pumpScreen(tester);

      final resumed = SuqoCheckout.resumeFromUrl(
          'suqoexample://payment-success?pidx=mock123');
      await tester.pump();

      expect(resumed, isTrue);
      expect(
        harness.navigated,
        ['https://test.suqo.ai/payment-success?pidx=mock123'],
      );
    });

    testWidgets(
        'does not remount the WebView — the navigation happens in place',
        (tester) async {
      var builds = 0;
      final events = <SuqoEvent>[];
      final session =
          CheckoutSession(sessionId: 'cks_abc', onEvent: events.add);

      await tester.pumpWidget(
        MaterialApp(
          home: CheckoutScreen(
            session: session,
            url: 'https://test.suqo.ai/c/cks_abc',
            title: 'Secure payment',
            loadingLabel: '',
            debug: false,
            webViewBuilder: (handlers) {
              builds++;
              return const SizedBox.expand();
            },
          ),
        ),
      );
      expect(builds, 1);

      SuqoCheckout.resumeFromUrl('suqoexample://payment-success?pidx=1');
      await tester.pump();

      expect(builds, 1);
    });

    testWidgets(
        'settles nothing by itself — only the page posting a result does',
        (tester) async {
      // The whole point: a deep link is a transport into the checkout page's own return
      // route, never a shortcut that trusts its query string directly.
      final harness = await pumpScreen(tester);

      SuqoCheckout.resumeFromUrl(
        'suqoexample://payment-success?pidx=mock123&status=success',
      );
      await tester.pump();

      expect(harness.session.outcome, isNull);

      harness.send(const ResultMessage('success', {'pidx': 'mock123'}, null));
      await tester.pump();

      expect(harness.session.outcome, isA<SuqoSuccess>());
    });

    testWidgets('does nothing when there is no checkout screen pushed',
        (tester) async {
      // `flutter_test` does not reliably dispose one test's widget tree just because the
      // next test started pumping its own — in production this is always cleared by
      // `dispose()`, via `Navigator.pop`, but this test wants "nothing is registered"
      // regardless of whatever an earlier test in this file left mounted.
      resume.activeResumeHandler = null;

      final resumed =
          SuqoCheckout.resumeFromUrl('suqoexample://payment-success');
      expect(resumed, isFalse);
    });
  });
}
