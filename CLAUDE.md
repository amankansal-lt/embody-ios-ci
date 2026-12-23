# embody-ios-ci

Status: active (POC, TE-37097 ecosystem work)

## Goal
Use TestMu Embody as an iOS CI runner: build an app with Xcode on an Embody Mac, run its unit and UI tests on the
iOS Simulator there, then smoke-test the same build on a real iPhone, all from a cheap orchestrator (laptop or an
ubuntu GitHub runner). Target: a GitHub Action (`uses: testmuai/embody-ios-ci@v1`).

## Stack
- `app/`: sample SwiftUI app "Embody Notes" (sign in, add a note), XcodeGen `project.yml`, 4 unit tests, 1 UI test.
  Bundle `com.testmuai.embody.notes`, iOS 17+. Accessibility ids: email, password, signIn, newNote, addNote, signOut.
- `.github/workflows/embody-ios.yml`: the whole pipeline. One `embody` helper command is written in the first step
  (lease, run, put, get, smoke, duo, release); every other step is one readable line. Earlier: on `@testmuai/embody-sdk@0.1.0` (secrets
  LT_USERNAME / LT_ACCESS_KEY; vars EMBODY_API_URL, IPHONE_APP). Smoke steps are in its `SMOKE_STEPS` env.
- Repo: https://github.com/amankansal-lt/embody-ios-ci (private, default branch master).
- Local test of the YAML: `~/work/scratch/embody-ios-ci-local/run.py <repo> <api url>` with EMBODY_TOKEN set.

## Commands
```bash
cd app && xcodegen generate                       # regenerate EmbodyNotes.xcodeproj after editing project.yml
export LT_AGENT="node ~/work/wt/agent-infra-mcp/TE-37097-directory-endpoint/packages/cli/dist/main.js"
export AGENT_INFRA_API_URL=https://stage-embody-api.lambdatestinternal.com LT_USERNAME=… LT_ACCESS_KEY=…
EMBODY_APP_UPLOAD_URL=<stage realDevice upload URL> ci/embody-ios-ci.sh
```

## Proven (2026-12-17, stage, by hand through the embody-stage MCP tools; lease lse-desktop-macos-01MA1F1XC242W8NG501QBN6E5X)
- macos-tahoe lease: ready in 0.2 s (hot pool); macOS 26.4, Xcode 26.2, iOS 26.0/26.2 runtimes, 7 CPU, 8 GB, 18 GB free,
  git, github.com reachable, no Homebrew/XcodeGen, 0 signing identities. The project is generated locally (format 77
  opens in Xcode 26.2).
- Source upload: file_transfer push of a 7.7 KB tarball.
- `xcodebuild build-for-testing` (Simulator, iPhone 17 Pro iOS 26.2, CODE_SIGNING_ALLOWED=NO): 11 s.
- `xcodebuild archive` unsigned + Payload zip: 5 s, EmbodyNotes.ipa 22 KB, arm64, MinimumOSVersion 17.0, unsigned.
- `xcodebuild test-without-building`: 4 unit + 1 UI test passed, 108 s including the Simulator cold boot.
- MCP simulator boot/install/launch + act with target simulator: signed in and added a note; `look` showed it.
- file_transfer pull of the IPA back (out/EmbodyNotes.ipa).

## Proven (2026-12-22, stage, `node ci/pipeline.mjs` with a stage trial token, lease lse-desktop-macos-01MAF0VFXXCQ9NSYKH4P40PQY1)
- End to end green in 520 s: lease 259 s (cold; 69 s on the run before), upload 1.7 s, build-for-testing 51 s,
  XCTest 5 passed 120 s, unsigned IPA 10.8 s, Simulator smoke (sign in + add note) 75.8 s, video URL returned, released.
- Trial leases are capped at ttl 1800 s (ttl_seconds must be between 60 and 1800).
- SDK finding: `ui.act` on a Mac/Simulator only takes SDK steps ({tap:'@e3'}, {fill:[ref,text]}), not selectors;
  the pipeline resolves `id=` selectors itself from `ui.snapshot` (ref.id).

- 2026-12-22: the all-YAML workflow, run step by step by run.py on stage: all green (lease lse-desktop-macos-01MAF2CHVFPRHQP5DJ054SGFSA).
- Empty repo variables arrive as "" and the SDK reads EMBODY_API_URL with ??: "" breaks it. The YAML defaults it with ||.

- 2026-12-22 minimal YAML on stage: all green. Recording starts at lease, video URL printed at release as a `::notice`
  (228 s MP4); dashboard link printed at lease. No `viewer_url` came back on stage. Duo is skipped on a free trial (NOT_IN_PLAN).
- Gotchas found: quote remote `~/…` paths (the runner's shell expands them); an extensionless ESM helper runs as CommonJS
  under a parent package.json with "type": "commonjs" and exits 0 silently, so `.embody/package.json` says "type": "module".
- First GitHub run (prod, run 51083262768): lease, build and XCTest succeeded; cancelled at the archive step by a newer push.

## Proven (2026-12-23, prod, GitHub run 51333349855, PR #2 head)
- All green, no warnings, 3 min 30 s end to end: lease Mac 1 s (pre-started), upload 1 s, build 10 s, XCTest 92 s,
  archive 9 s, Simulator smoke 61 s, real iPhone 17 (upload IPA, install, sign in, add note) 16 s, release 1 s.
- Real-device step now defaults to vars.REAL_IPHONE || 'iPhone 17'; fold checked only when capabilities.fold.
  The Duo rotation check was dropped: prod refuses rotation (the app stays 375x667) until MB #8227 ships.
- Actions on v7 (Node 24) remove the Node 20 deprecation warning.

## Open / not proven
- Real iPhone: needs the IPA in LambdaTest app storage (lt://) or a public https URL; the upload needs the user's key.
  Not yet run. Unknown: whether the resigner accepts an UNSIGNED IPA (fallback: dev cert + profile as CI secrets,
  imported into a temp keychain on the Mac lease).
- Stage realDevice upload URL to confirm (prod: https://manual-api.lambdatest.com/app/upload/realDevice).
- ci/embody-ios-ci.sh not run end to end yet (needs credentials).

## Findings for Embody
- lt-agent `act` / `wait-for` have no `--target simulator` (the MCP tools have it): a CLI gap for CI use.
- MCP `act` with target simulator: the "changed" diff lists the macOS desktop tree, not the Simulator's (look is right).
- Idle timeout: create the build lease with --idle 1800 so a long xcodebuild cannot idle it out.
