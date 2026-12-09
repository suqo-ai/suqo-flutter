# Embed Theme Passthrough (suqo-flutter) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.
>
> On execution, copy this file to `suqo-flutter/docs/superpowers/plans/2026-12-08-embed-theme-passthrough.md` (the project's own plan-tracking convention — see `js-checkout/docs/superpowers/plans/2026-12-04-embed-theme-passthrough.md` for the precedent) and commit it there as the first step of Task 1.

**Goal:** Let a Flutter host app using `suqo_checkout` ask the embedded checkout page to render
in SUQO's built-in dark palette, or in the host's own colours, by passing six theme options to
`SuqoCheckout.open()` or `SuqoProvider` — porting the feature `js-checkout` just shipped
(`feat/embed-theme-passthrough`) to this SDK.

**Architecture:** The checkout page (`frontend/src/lib/embed/theme.ts`) reads six optional
params off its own URL **hash** — `theme=dark` (overrides everything else) or
`backgroundColor`/`textColor`/`borderColor`/`borderSelectedColor`/`primaryColor` (one 3- or
6-digit hex colour each) — and validates/contrast-guards them itself; an SDK only has to get the
string there intact. `suqo-flutter` already has exactly one place that writes to this URL's
hash — `withAppSuccessUrl()` in `lib/src/urls.dart`, called once from `SuqoCheckout.open()` — so
this plan extends that single function to also accept the six theme/colour fields, threads them
through `SuqoCheckout.open()`'s named args and `SuqoProvider`'s defaults (mirroring the existing
`appSuccessUrl` field and its precedence), and documents them. Unlike `js-checkout`, there is no
`parentOrigin` here and none is added — that param is browser-embed-only (the WebView
authenticates itself differently; see `js-checkout` commit `580abf1`).

**Tech Stack:** Dart/Flutter, package floor Dart 2.18, `flutter_test` (existing suite under
`test/`), no new dependencies.

**Spec:** `js-checkout`'s already-merged-to-branch reference implementation —
`js-checkout/public/suqo-checkout.js` (`defaults`, `THEME_HASH_PARAMS`, `appendThemeParams`,
`buildUrl()`) and its plan
`js-checkout/docs/superpowers/plans/2026-12-04-embed-theme-passthrough.md` — define the exact
six field names and the frame-side validation contract this plan must stay compatible with.
`frontend/src/lib/embed/theme.ts` is the frame that consumes whatever this plan produces; it is
not touched by this plan.

## Global Constraints

- Six field names, exact spelling, matching `js-checkout` and `frontend/src/lib/embed/theme.ts`:
  `theme`, `backgroundColor`, `textColor`, `borderColor`, `borderSelectedColor`, `primaryColor`.
  All `String?`.
- No `parentOrigin` field is added anywhere in this package — confirmed absent today
  (`grep -rn "parentOrigin"` across `suqo-flutter` has zero hits) and it stays that way.
- Values are passed through **trimmed, URL-encoded (`Uri.encodeComponent`), unvalidated** — no
  hex-checking or contrast-guarding in this package; that is the frame's job. A null or
  blank/whitespace-only value is skipped entirely — it must never emit an empty `theme=`.
- `lib/src/urls.dart`'s hash-writing function is the **only** place that builds the URL hash.
  Do not add a second assembly point; extend the existing one.
- Precedence for each of the six fields: per-call `SuqoCheckout.open()` argument beats
  `SuqoProvider` default beats unset — identical to the existing `appSuccessUrl` precedence
  (`lib/src/suqo_checkout.dart:67`, `appSuccessUrl ?? defaults?.appSuccessUrl`).
- Existing `appSuccessUrl` hash behavior (its own tests, `test/urls_test.dart:147-172`) must not
  regress: it stays the first param in the hash when present, trimmed and encoded exactly as
  today.
- `flutter analyze` and `flutter test` must both stay clean — no new lint, no broken existing
  test.
- Nothing in `lib/suqo_checkout.dart` (the public export barrel) needs a new export: all six
  fields are plain `String?` named args/fields on already-exported classes
  (`SuqoCheckout`, `SuqoProvider`).

## Review Focus

- **Empty attribute value** (`theme: ''`, or any of the six passed as `''`/whitespace) must not
  inject an empty `theme=` param — skipped exactly like a null, same as the existing
  `appSuccessUrl` empty-string test (`test/urls_test.dart:167-170`).
- **A colour value containing `&` or `#`** (e.g. `primaryColor: '#00A86B&evil=1'`) must come out
  as one opaque `Uri.encodeComponent`-ed value, never corrupting the hash or opening a second
  param.
- **`appSuccessUrl` set together with one or more theme params** must still produce one `#`,
  `&`-joined (`#appSuccessUrl=…&theme=dark`), not two `#` characters.
- **Precedence** — a per-call `SuqoCheckout.open(... backgroundColor: 'x')` must beat a
  `SuqoProvider(backgroundColor: 'y')` default, matching the already-documented `appSuccessUrl`
  precedence, not a new rule.
- **No theme/colour args given at all** must leave the built URL byte-for-byte identical to
  today's output — no regression for every existing integration that never heard of this
  feature.

---

## File Structure

| File | Responsibility |
|---|---|
| `lib/src/urls.dart` | Rename/extend `withAppSuccessUrl` into `withHashParams`, the single hash-assembly point for `appSuccessUrl` + the six theme/colour fields. Add `kThemeHashParams`. |
| `test/urls_test.dart` | Migrate the existing `withAppSuccessUrl` group to `withHashParams` (same assertions), add a new group for the six theme/colour fields covering Review Focus. |
| `lib/src/suqo_provider.dart` | Add the six fields as `SuqoProvider` defaults (constructor, field docs, `updateShouldNotify`). |
| `lib/src/suqo_checkout.dart` | Add the six named args to `SuqoCheckout.open()`, resolve against `SuqoProvider` defaults, pass into `withHashParams`. |
| `README.md` | Six new "Options" table rows + a new "Theming the embed" section. |
| `doc/usage.md` | Same additions, merchant-facing mirror of the README. |
| `example/lib/main.dart` | Optional: one commented example block, not required for completeness. |

---

### Task 1: Hash-param passthrough in `lib/src/urls.dart`

**Files:**
- Modify: `lib/src/urls.dart` (`withAppSuccessUrl`, currently lines 123–136)
- Test: `test/urls_test.dart` (`group('withAppSuccessUrl', ...)`, currently lines 147–172)

**Interfaces:**
- Produces: `const List<String> kThemeHashParams` — the six names, in the order they are
  appended: `['theme', 'backgroundColor', 'textColor', 'borderColor', 'borderSelectedColor', 'primaryColor']`.
- Produces:
  ```dart
  String withHashParams(
    String url, {
    String? appSuccessUrl,
    String? theme,
    String? backgroundColor,
    String? textColor,
    String? borderColor,
    String? borderSelectedColor,
    String? primaryColor,
  })
  ```
  Builds a `List<String>` of `key=Uri.encodeComponent(value.trim())` entries — `appSuccessUrl`
  first (unchanged behavior), then each of `kThemeHashParams` whose matching named arg is
  non-null and non-blank after `.trim()`. Returns `url` unchanged if the list ends up empty;
  otherwise returns `'$url#' + entries.join('&')`. This replaces `withAppSuccessUrl` — same
  file, same call site, new name and signature.
- Consumed by: Task 3's `SuqoCheckout.open()`.

- [ ] **Step 1: Rewrite `withAppSuccessUrl`'s existing test group as `withHashParams`, same
  assertions, calling the new signature with only `appSuccessUrl:` set**

```dart
group('withHashParams', () {
  test("appends the app's own return link as a hash, not a query param", () {
    expect(
      withHashParams(checkoutUrl, appSuccessUrl: 'suqoexample://payment-success'),
      '$checkoutUrl#appSuccessUrl=suqoexample%3A%2F%2Fpayment-success',
    );
  });

  test('percent-encodes characters the hash cannot carry raw', () {
    final result = withHashParams(checkoutUrl, appSuccessUrl: value);
    // same body as the existing test at test/urls_test.dart:157-166
  });

  test('leaves the url unchanged when nothing is given', () {
    expect(withHashParams(checkoutUrl), checkoutUrl);
    expect(withHashParams(checkoutUrl, appSuccessUrl: ''), checkoutUrl);
    expect(withHashParams(checkoutUrl, appSuccessUrl: '   '), checkoutUrl);
  });
});
```

- [ ] **Step 2: Add the new theme/colour test cases to the same group, covering every Review
  Focus line**

```dart
test('appends a single theme param', () {
  expect(withHashParams(checkoutUrl, theme: 'dark'), '$checkoutUrl#theme=dark');
});

test('appends multiple colour params in kThemeHashParams order', () {
  expect(
    withHashParams(checkoutUrl, backgroundColor: '#101010', textColor: '#FFFFFF'),
    '$checkoutUrl#backgroundColor=%23101010&textColor=%23FFFFFF',
  );
});

test('skips an empty or whitespace-only colour value, not emitting the key at all', () {
  expect(withHashParams(checkoutUrl, theme: ''), checkoutUrl);
  expect(withHashParams(checkoutUrl, primaryColor: '   '), checkoutUrl);
});

test('percent-encodes a colour value containing structural URL characters', () {
  final result = withHashParams(checkoutUrl, primaryColor: '#00A86B&evil=1');
  expect(result, '$checkoutUrl#primaryColor=${Uri.encodeComponent('#00A86B&evil=1')}');
  expect(result.split('#').length, 2); // exactly one '#', no second fragment opened
});

test('joins appSuccessUrl and theme params with one # and &, not two #s', () {
  final result = withHashParams(
    checkoutUrl,
    appSuccessUrl: 'suqoexample://payment-success',
    theme: 'dark',
  );
  expect(result, startsWith('$checkoutUrl#appSuccessUrl='));
  expect(result, endsWith('&theme=dark'));
  expect('#'.allMatches(result).length, 1);
});
```

- [ ] **Step 3: Run the test file to verify every new/renamed test fails (function doesn't
  exist yet / name mismatch)**

Run: `flutter test test/urls_test.dart`
Expected: FAIL — `withHashParams` undefined, or old `withAppSuccessUrl` calls now unresolved.

- [ ] **Step 4: Implement `kThemeHashParams` and `withHashParams` in `lib/src/urls.dart`,
  replacing `withAppSuccessUrl`**

Keep the existing doc comment's NPS `?`-vs-`#` rationale, extended with one sentence noting the
theme/colour params ride the same hash for the same reason, and the "no validation here, the
frame's job" note from `js-checkout`'s `appendThemeParams`.

- [ ] **Step 5: Run the test file to verify it passes**

Run: `flutter test test/urls_test.dart`
Expected: PASS, all cases including the five Review Focus cases above.

- [ ] **Step 6: `flutter analyze`**

Run: `flutter analyze`
Expected: no new issues.

- [ ] **Step 7: Commit**

```bash
git add lib/src/urls.dart test/urls_test.dart
git commit -m "feat: pass theme and host-colour hash params through to the checkout URL"
```

---

### Task 2: `SuqoProvider` defaults

**Files:**
- Modify: `lib/src/suqo_provider.dart` (constructor lines 14–25, fields after line 57,
  `updateShouldNotify` lines 72–81)

**Interfaces:**
- Consumes: nothing new — plain `String?` fields, same shape as `appSuccessUrl`.
- Produces: `SuqoProvider` gains six new `final String?` fields — `theme`, `backgroundColor`,
  `textColor`, `borderColor`, `borderSelectedColor`, `primaryColor` — each settable in the
  constructor, each compared in `updateShouldNotify`.
- Consumed by: Task 3's `SuqoCheckout.open()` via `SuqoProvider.maybeOf(context)`.

- [ ] **Step 1: Add the six fields to the constructor and field declarations**, immediately
  after `appSuccessUrl` (constructor param and field), with a one-line doc comment each pointing
  at `SuqoCheckout.open`'s fuller doc (added in Task 3) rather than repeating the full contract.

- [ ] **Step 2: Add the six fields to `updateShouldNotify`'s comparison chain**, same pattern as
  the existing `appSuccessUrl != oldWidget.appSuccessUrl` line.

- [ ] **Step 3: `flutter analyze`**

Run: `flutter analyze`
Expected: no new issues (no test file exists for `SuqoProvider` in isolation today — it is
exercised indirectly via `SuqoCheckout.open`'s own tests in Task 3).

- [ ] **Step 4: Commit**

```bash
git add lib/src/suqo_provider.dart
git commit -m "feat: add theme/colour defaults to SuqoProvider"
```

---

### Task 3: `SuqoCheckout.open()` wiring

**Files:**
- Modify: `lib/src/suqo_checkout.dart` (named args lines 38–49, URL-build block lines 60–68)
- Test: `test/checkout_screen_test.dart` (existing suite that exercises `SuqoCheckout.open`'s
  URL-building path — add assertions there for the new args; follow that file's existing style
  for asserting on the WebView's loaded URL)

**Interfaces:**
- Consumes: `withHashParams` from Task 1 (`lib/src/urls.dart`); the six `SuqoProvider` fields
  from Task 2.
- Produces: `SuqoCheckout.open(context, { ..., String? theme, String? backgroundColor,
  String? textColor, String? borderColor, String? borderSelectedColor, String? primaryColor })`
  — six new optional named args, each resolved as `arg ?? defaults?.field` (same pattern as
  `appSuccessUrl ?? defaults?.appSuccessUrl` today) and passed into `withHashParams` alongside
  `appSuccessUrl`.

- [ ] **Step 1: Add a failing test asserting the resolved checkout URL carries the theme hash
  param when `theme: 'dark'` is passed to `open`**, following `test/checkout_screen_test.dart`'s
  existing pattern for asserting on the built URL (same mechanism it already uses to check
  `appSuccessUrl` ends up in the URL, if such a case exists there — otherwise mirror the closest
  existing URL-assertion test in that file).

- [ ] **Step 2: Run it to verify it fails**

Run: `flutter test test/checkout_screen_test.dart`
Expected: FAIL — `open` has no `theme` parameter yet.

- [ ] **Step 3: Add the six named args to `open()` and thread them into the existing
  `withHashParams` call** (replacing the current `withAppSuccessUrl(buildCheckoutUrl(...), ...)`
  chain), resolving each against `defaults?.<field>` exactly like `appSuccessUrl` is resolved at
  `lib/src/suqo_checkout.dart:67` today. Update the doc comment above `open` to mention the six
  new params and link to README.md's new "Theming the embed" section (added in Task 4), matching
  how the existing doc comment covers `appSuccessUrl`.

- [ ] **Step 4: Run it to verify it passes**

Run: `flutter test test/checkout_screen_test.dart`
Expected: PASS.

- [ ] **Step 5: Run the full suite**

Run: `flutter test`
Expected: all pass, no regressions.

- [ ] **Step 6: `flutter analyze`**

Run: `flutter analyze`
Expected: no new issues.

- [ ] **Step 7: Commit**

```bash
git add lib/src/suqo_checkout.dart test/checkout_screen_test.dart
git commit -m "feat: accept theme and host-colour options on SuqoCheckout.open"
```

---

### Task 4: Documentation

**Files:**
- Modify: `README.md` (Options table lines 74–89)
- Modify: `doc/usage.md` (Options table lines 157–172)

**Interfaces:**
- Consumes: the six field names and the precedence rule from Tasks 1–3.

- [ ] **Step 1: `README.md` — add six rows to the "Options" table**, after the `appSuccessUrl`
  row, same one-line density as the existing rows, each pointing at the new "Theming the embed"
  section for the full contract.

- [ ] **Step 2: `README.md` — new "Theming the embed" section**, placed after "Options" and
  before "Outcomes". Content: the three priority cases (`theme: 'dark'` overrides everything;
  otherwise whichever colour args are given apply, SUQO keeps its default for the rest;
  otherwise SUQO's light defaults), accepted hex format (3- or 6-digit, with or without a
  leading `#`), that an invalid value or a failed contrast check is silently dropped by the
  frame — not an SDK error (`backgroundColor`/`textColor` checked as a pair against WCAG AA,
  `primaryColor` alone against the Pay button's label, `borderColor`/`borderSelectedColor`
  uncovered — same wording as `js-checkout`'s README "Theming the embed" section), and that this
  is safe to ship ahead of a frontend deployment that doesn't yet understand these params.

- [ ] **Step 3: Mirror Steps 1–2 into `doc/usage.md`**'s "Options" table and add the same
  "Theming the embed" section in the equivalent position relative to that file's existing
  heading order.

- [ ] **Step 4: Commit**

```bash
git add README.md doc/usage.md
git commit -m "docs: document the theme/colour options on SuqoCheckout.open"
```

---

### Task 5 (optional, not required for completeness): Example app

**Files:**
- Modify: `example/lib/main.dart`

**Interfaces:**
- Consumes: the six named args from Task 3.

- [ ] **Step 1: Add one commented-out example near the existing `appSuccessUrl` usage**
  (`example/lib/main.dart:115-126`), showing `theme: 'dark'` passed to `SuqoCheckout.open`, for
  manual verification parity with `js-checkout`'s commented demo blocks.

- [ ] **Step 2: Commit**

```bash
git add example/lib/main.dart
git commit -m "docs(example): add a commented dark-theme usage example"
```

---

## Verification (end-to-end, after all tasks)

- `flutter test` — full suite green.
- `flutter analyze` — clean.
- Manual: run `example/` against a real sandbox session, pass `theme: 'dark'`, and either log
  or breakpoint the resolved URL in `lib/src/suqo_checkout.dart` to confirm it ends in
  `#theme=dark` (or `#appSuccessUrl=…&theme=dark` if both are set), and that the WebView renders
  SUQO's dark palette — same manual check `js-checkout`'s plan used against the frame.
