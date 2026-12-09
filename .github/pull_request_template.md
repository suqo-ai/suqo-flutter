## Pre-PR checklist

`hooks/pre-push` (`git config core.hooksPath hooks`) runs format/analyze/test automatically, but
deliberately skips the publish dry run — it fails on any uncommitted change to a tracked file,
which would block pushing clean commits from a dirty working tree. Run it yourself before opening
the PR:

- [ ] `dart format --output=none --set-exit-if-changed .` — no files listed as changed.
- [ ] `flutter analyze` — no issues.
- [ ] `flutter test` — all green.
- [ ] `flutter pub publish --dry-run` — no new warnings. Catches pub's package-layout rules (e.g.
      top-level directories must be singular — `doc/`, not `docs/` — see RELEASING.md's "First
      publish" step for why `doc/` is the one this repo already uses) before CI's "Publish dry
      run" step does.
- [ ] No manual version edits in `pubspec.yaml` / `lib/suqo_checkout.dart` — the release PR is the
      only thing that bumps the version (RELEASING.md, "Never bump the version by hand").

## Summary

<!-- What changed and why -->

## Test plan

<!-- How this was verified -->
