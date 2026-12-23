# iOS CI on TestMu Embody

Build, test and ship-check an iOS app from a plain `ubuntu-latest` GitHub runner, with no Mac in your CI fleet.

Every push and pull request:

1. **Leases a cloud Mac** on [TestMu Embody](https://embody.lambdatest.com) (macOS with Xcode), records its screen, and prints a link to watch it live.
2. **Builds the app** with `xcodebuild` on that Mac.
3. **Runs the unit and UI tests** on the iOS Simulator.
4. **Archives an IPA.**
5. **Uses the app like a person** on the Simulator: signs in and adds a note.
6. **Installs the same IPA on a real iPhone** and repeats the check there. On a foldable iPhone it also checks the app folded and unfolded.
7. **Releases both machines** and posts the dashboard and video links in the run.

The runner only orchestrates. Xcode, the Simulator and the iPhone are Embody machines billed by the minute, so there are no Macs to buy, patch or keep busy.

## What you see in a run

- **Run summary:** a table with each check's result, plus links to each machine's live dashboard and screen recording.
- **Annotations:** the same links appear on the run page.
- **Artifact `embody-ios`:** the IPA and screenshots from the Simulator and the real iPhone.

## Use it in your repo

1. Copy `.github/workflows/embody-ios.yml`.
2. Add two repository secrets: `LT_USERNAME` and `LT_ACCESS_KEY`. They are your TestMu AI username and access key, from your account settings.
3. Change the scheme, bundle id and the checks in `signInAndAddNote` to match your app. The checks find elements by accessibility identifier.

Optional repository variables:

| Variable | Default | Use |
|---|---|---|
| `REAL_IPHONE` | `iPhone 17` | The real iPhone model to test on, for example `iPhone Duo`. Set it to `none` to skip the real-device step |

## How it works

The first step writes one small `embody` command on top of [`@testmuai/embody-sdk`](https://www.npmjs.com/package/@testmuai/embody-sdk), so every other step is one readable line:

```yaml
- run: embody lease macos-tahoe
- run: embody run "$XCODEBUILD $SIMULATOR build-for-testing"
- run: embody run "$XCODEBUILD $SIMULATOR test-without-building"
- run: embody smoke
- run: embody iphone
- run: embody release
```

- **Signing:** the build is unsigned. Embody re-signs the IPA for the real iPhone, so you need no certificates or profiles in CI.
- **Pricing:** a run uses one Mac lease and a few minutes of one real iPhone, billed per minute at TestMu Embody rates.

## The sample app

`app/` is **Embody Notes**, a small SwiftUI app: sign in, add a note. It has 4 unit tests and 1 UI test. Edit `app/project.yml` and run `xcodegen generate` to regenerate the project.
