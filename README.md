# Fasomeebo

A local-only Mac app that tracks money sent to and spent on investments in Burkina Faso. No network access, no third-party dependencies. Terms are defined in [GLOSSARY.md](GLOSSARY.md).

## Develop

Needs macOS 14 or later and Xcode 27.

```sh
xcodebuild -scheme Fasomeebo -destination 'platform=macOS' -derivedDataPath .derivedData build test
./scripts/build-macos.sh                 # dist/Fasomeebo-<version>-<arch>.dmg
./scripts/build-macos.sh --arch x86_64
```

The build script fails if the app is not sandboxed or has a network entitlement.

- `Domain/` holds every money rule and knows nothing about SwiftData or SwiftUI. Views never compute money.
- `Data/` holds the versioned schema and `Repository`, the only place that writes.
- Interface text is French, in `Localizable.xcstrings`. Code is English.

## Releases

Squash-merge PRs with a conventional title: the title becomes the commit that python-semantic-release reads on `main`. `feat` gives a minor version, `fix` and `perf` a patch, other types no release. The release gets one `.dmg` per architecture, with its SHA-256.

Needs the `RELEASE_TOKEN` secret: a fine-grained token for this repository with Contents read and write, whose author may bypass the protection of `main`.

The app is ad hoc signed and not notarised, so macOS blocks the first launch of each download: allow it in System Settings > Privacy & Security.
