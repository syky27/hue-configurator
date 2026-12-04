---
name: update-changelog
description: Use when a commit in this repo changes what Hue Configurator users see or can do, when asked to update the changelog or write release notes, or before tagging a v* release.
---

# Update CHANGELOG.md

`CHANGELOG.md` is for people who use the app. The release workflow publishes the
section of the tagged version as the GitHub release notes, so whatever is there
ships word for word.

## The file

```markdown
# Changelog

## [Unreleased]

### Added
- One line per thing a user can now do.

### Changed
- One line per thing that now works differently.

### Fixed
- One line per thing that was broken and now works.

## [1.0.0] - 2026-12-10
...
```

Only these three headings, in this order, and only the ones that have entries.
Newest version first. `[Unreleased]` is always the top section.

## Updating `[Unreleased]`

1. Range: `git describe --tags --abbrev=0` gives the last release tag; use
   `<tag>..HEAD`. No tag yet: the whole history.
2. For each commit, read the diff (`git show --stat <sha>`, then the files under
   `lib/`), not only the message. Messages can name the code, not what changed
   for the user.
3. An entry belongs only if a user of the app would notice it: a screen, a
   button, a message, what gets written to the bridge, install or upgrade. A
   commit that only touches `test/`, `docs/`, `tool/`, `.github/`, code
   comments, README or `.gitignore` gets no entry.
4. Write each entry as the user sees it, in plain English, present tense,
   starting with the thing: "Switches: right-click a cell to copy just that
   button." Name the screen first when there is one. No class names, file
   names, commit hashes or the words refactor/implement.
5. Merge with what is already under `[Unreleased]`: edit an existing line rather
   than adding a second line about the same feature.

## Releasing

1. Rename `## [Unreleased]` to `## [X.Y.Z] - YYYY-MM-DD` (today) and put a new
   empty `## [Unreleased]` above it.
2. Set `version: X.Y.Z+N` in `pubspec.yaml` (N = previous N + 1).
3. Commit both ("Release X.Y.Z"), then the tag `vX.Y.Z` is ready to be pushed.

## Check before committing

- Every entry passes step 3 and reads as a sentence a user understands.
- The tag section exists exactly as `## [X.Y.Z]`, which the release workflow
  looks for.
