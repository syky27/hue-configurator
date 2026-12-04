# Hue Configurator: notes for agents

- Flutter desktop app (macOS, Windows, Linux). `flutter analyze` and `flutter test` must pass before every commit; run `dart format` on files you touch.
- Never write to a real Hue bridge unless its owner says so in the conversation. Build and test write features against `FakeBridge` and `test/fixtures/home.json`.
- Every write goes through `GuardedBridge`, and where possible through a `ChangeSet` change, so it is pending, undoable and covered by the snapshot.
- After a commit that changes what users see or can do, update `CHANGELOG.md` with the `update-changelog` skill (`.claude/skills/update-changelog/SKILL.md`) and commit it. A release needs a `## [X.Y.Z]` section there; the release workflow publishes it as the release notes.
- Releasing, signing and Homebrew: `docs/RELEASE_SIGNING.md`.
