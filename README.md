# iOS CI on TestMu Embody

A GitHub Action that uses [TestMu Embody](https://www.npmjs.com/package/@testmuai/embody-sdk) as its iOS build machine.
The runner is a plain `ubuntu-latest`; Xcode, the iOS Simulator and (optionally) a real iPhone are Embody leases.

On every PR it:
1. leases a cloud Mac,
2. builds the sample app with Xcode,
3. runs the XCTest suite on the iOS Simulator,
4. archives an IPA,
5. drives the app like a user (sign in, add a note) and records a video,
6. checks a real iPhone Duo in four postures (fold, unfold, rotate), with a screenshot of each,
7. releases the Mac and posts a summary table on the run.

## Setup
Repo secrets: `LT_USERNAME`, `LT_ACCESS_KEY` (your TestMu / LambdaTest credentials).
Optional repo variables: `EMBODY_API_URL` (empty = prod), `IPHONE_APP` (`lt://` or https IPA, installed on the real iPhone),
`DUO_CHECK` (`false` to skip the real iPhone Duo check: folded/unfolded, portrait/landscape, a screenshot each).

Everything is in `.github/workflows/embody-ios.yml`: each stage is its own step, driving the lease through the
SDK. The lease id passes between steps in `GITHUB_ENV`, and the last step always releases the Mac.
