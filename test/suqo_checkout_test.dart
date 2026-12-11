import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:suqo_checkout/src/suqo_checkout.dart';
import 'package:suqo_checkout/src/suqo_provider.dart';

void main() {
  group('resolveOpenUrl', () {
    test('threads a single per-call theme arg into the built URL', () {
      final url = resolveOpenUrl(sessionId: 'cks_abc', theme: 'dark');
      expect(url, 'https://test.suqo.ai/c/cks_abc#theme=dark');
    });

    test('threads multiple per-call colour args into the built URL', () {
      final url = resolveOpenUrl(
        sessionId: 'cks_abc',
        backgroundColor: '#101010',
        textColor: '#FFFFFF',
      );
      expect(
        url,
        'https://test.suqo.ai/c/cks_abc#backgroundColor=%23101010&textColor=%23FFFFFF',
      );
    });

    test('falls back to the SuqoProvider default when no per-call arg is given',
        () {
      const defaults = SuqoProvider(
        theme: 'dark',
        child: SizedBox(),
      );
      final url = resolveOpenUrl(sessionId: 'cks_abc', defaults: defaults);
      expect(url, 'https://test.suqo.ai/c/cks_abc#theme=dark');
    });

    test('a per-call arg beats the SuqoProvider default', () {
      const defaults = SuqoProvider(
        primaryColor: '#000000',
        child: SizedBox(),
      );
      final url = resolveOpenUrl(
        sessionId: 'cks_abc',
        primaryColor: '#00A86B',
        defaults: defaults,
      );
      expect(url, 'https://test.suqo.ai/c/cks_abc#primaryColor=%2300A86B');
    });

    test('leaves the URL unchanged when no theme/colour args are given at all',
        () {
      final url = resolveOpenUrl(sessionId: 'cks_abc');
      expect(url, 'https://test.suqo.ai/c/cks_abc');
    });

    test(
        'threads each of the six per-call args into its own, correctly named hash entry',
        () {
      // Distinct sentinel per field so a cross-wire (e.g. textColor landing under
      // borderColor) fails this test even though every value is still a String.
      final url = resolveOpenUrl(
        sessionId: 'cks_abc',
        theme: 'theme-val',
        backgroundColor: 'background-val',
        textColor: 'text-val',
        borderColor: 'border-val',
        borderSelectedColor: 'border-selected-val',
        primaryColor: 'primary-val',
      );
      expect(
        url,
        'https://test.suqo.ai/c/cks_abc#theme=theme-val&backgroundColor=background-val'
        '&textColor=text-val&borderColor=border-val'
        '&borderSelectedColor=border-selected-val&primaryColor=primary-val',
      );
    });

    test('falls back to each of the six SuqoProvider defaults independently',
        () {
      const defaults = SuqoProvider(
        theme: 'theme-def',
        backgroundColor: 'background-def',
        textColor: 'text-def',
        borderColor: 'border-def',
        borderSelectedColor: 'border-selected-def',
        primaryColor: 'primary-def',
        child: SizedBox(),
      );
      final url = resolveOpenUrl(sessionId: 'cks_abc', defaults: defaults);
      expect(
        url,
        'https://test.suqo.ai/c/cks_abc#theme=theme-def&backgroundColor=background-def'
        '&textColor=text-def&borderColor=border-def'
        '&borderSelectedColor=border-selected-def&primaryColor=primary-def',
      );
    });
  });
}
