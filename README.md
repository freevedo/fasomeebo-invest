# Fasomeebo

A local-only Mac app that tracks money sent to and spent on investments in Burkina Faso. No network access, no third-party dependencies. Terms are defined in [GLOSSARY.md](GLOSSARY.md).

## Develop

Needs macOS 14 or later and Xcode 27.

```sh
xcodebuild -scheme Fasomeebo -destination 'platform=macOS' -derivedDataPath .derivedData -only-testing:FasomeeboTests build test
./scripts/build-macos.sh                 # dist/Fasomeebo-<version>-<arch>.dmg
./scripts/build-macos.sh --arch x86_64
```

CI also runs the UI tests in `FasomeeboUITests`. To run them locally, drop `-only-testing`: macOS asks for your password, and the test then drives the mouse and keyboard.

The build script fails if the app is not sandboxed or has a network entitlement.

- `Domain/` holds every money rule and knows nothing about SwiftData or SwiftUI. Views never compute money.
- `Services/` holds the backup. Each one is a folder: `data.json` (everything, the only file a restore will read), `transfers.csv`, `expenses.csv` and `attachments/`. A change to the format of `data.json` needs a new `schemaVersion`.
- A restore only works in an empty app. To empty it, quit the app and move every `Fasomeebo.store*` file and the hidden `.Fasomeebo_SUPPORT` folder, if there is one, out of `~/Library/Containers/com.freevedo.fasomeebo/Data/Library/Application Support/`. Keep them until the restore is checked.
- `FasomeeboTests/Fixtures/schema-v1.store` was written by v0.1.0: a test opens it to prove that an update keeps the data. Add one for each new schema version, never replace one.
- `Data/` holds the versioned schema and `Repository`, the only place that writes.
- Interface text is French, in `Localizable.xcstrings`. Code is English.

## Releases

Squash-merge PRs with a conventional title: the title becomes the commit that python-semantic-release reads on `main`. `feat` gives a minor version, `fix` and `perf` a patch, other types no release. The release gets one `.dmg` per architecture, with its SHA-256.

Needs the `RELEASE_TOKEN` secret: a fine-grained token for this repository with Contents read and write, whose author may bypass the protection of `main`.

The app is ad hoc signed and not notarised, so macOS blocks the first launch of each download: allow it in System Settings > Privacy & Security.
