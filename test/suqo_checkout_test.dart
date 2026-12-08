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

    test('falls back to the SuqoProvider default when no per-call arg is given', () {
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

    test('leaves the URL unchanged when no theme/colour args are given at all', () {
      final url = resolveOpenUrl(sessionId: 'cks_abc');
      expect(url, 'https://test.suqo.ai/c/cks_abc');
    });
  });
}
