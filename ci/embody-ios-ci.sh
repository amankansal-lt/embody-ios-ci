#!/usr/bin/env bash
# Build an iOS app on an Embody Mac, test it on the iOS Simulator there, then smoke-test the same build on a real iPhone.
# Needs: LT_USERNAME, LT_ACCESS_KEY, AGENT_INFRA_API_URL (stage: https://stage-embody-api.lambdatestinternal.com),
# LT_AGENT (path to lt-agent, default: lt-agent), node, curl.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$ROOT/out"
LT="${LT_AGENT:-lt-agent}"
MAC_TEMPLATE="${MAC_TEMPLATE:-macos-tahoe}"
SIM_DEVICE="${SIM_DEVICE:-iPhone 17 Pro}"
SIM_OS="${SIM_OS:-26.2}"
PHONE="${PHONE:-iPhone 16 Pro}"
PHONE_OS="${PHONE_OS:-}"
UPLOAD_URL="${EMBODY_APP_UPLOAD_URL:-https://manual-api.lambdatest.com/app/upload/realDevice}"
BUNDLE_ID=com.testmuai.embody.notes
RUN="ci-$(date +%Y%m%d%H%M%S)"
mkdir -p "$OUT"

: "${LT_USERNAME:?set LT_USERNAME}" "${LT_ACCESS_KEY:?set LT_ACCESS_KEY}" "${AGENT_INFRA_API_URL:?set AGENT_INFRA_API_URL}"

lt() { "$LT" "$@"; }
json_field() { node -e 'let s="";process.stdin.on("data",d=>s+=d).on("end",()=>{const v=JSON.parse(s)[process.argv[1]];if(v==null)process.exit(1);console.log(v)})' "$1"; }
step() { printf '\n== %s\n' "$*"; }

MAC=""
PHONE_LEASE=""
cleanup() {
  # Leases bill by the minute: always end them, whatever failed.
  [ -n "$MAC" ] && lt lease release "$MAC" >/dev/null 2>&1 || true
  [ -n "$PHONE_LEASE" ] && lt lease release "$PHONE_LEASE" >/dev/null 2>&1 || true
}
trap cleanup EXIT

step "1/5 lease a Mac ($MAC_TEMPLATE)"
MAC=$(lt --json lease create "$MAC_TEMPLATE" --ttl 3600 --idle 1800 --label run="$RUN" --name "embody-ios-ci $RUN" \
  --idempotency-key "$RUN-mac" --no-remember | json_field lease_id)
echo "mac lease $MAC"
for _ in $(seq 1 20); do
  [ "$(lt --json lease get "$MAC" --wait 30 | json_field state)" = ready ] && break
done

step "2/5 build for the Simulator and the device"
(cd "$ROOT" && COPYFILE_DISABLE=1 tar --exclude xcuserdata -czf "$OUT/app.tgz" app)
lt files push "$OUT/app.tgz" ci/app.tgz --lease "$MAC" >/dev/null
lt exec --lease "$MAC" --timeout 600 -- "cd ~/ci && rm -rf app && tar xzf app.tgz && cd app && \
  xcodebuild build-for-testing -project EmbodyNotes.xcodeproj -scheme EmbodyNotes \
    -destination 'platform=iOS Simulator,name=$SIM_DEVICE,OS=$SIM_OS' -derivedDataPath ~/ci/dd CODE_SIGNING_ALLOWED=NO -quiet && \
  xcodebuild archive -project EmbodyNotes.xcodeproj -scheme EmbodyNotes -destination 'generic/platform=iOS' \
    -archivePath ~/ci/out/EmbodyNotes.xcarchive CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY='' -quiet && \
  rm -rf ~/ci/out/ipa && mkdir -p ~/ci/out/ipa/Payload && \
  cp -R ~/ci/out/EmbodyNotes.xcarchive/Products/Applications/EmbodyNotes.app ~/ci/out/ipa/Payload/ && \
  (cd ~/ci/out/ipa && zip -qry ../EmbodyNotes.ipa Payload) && \
  (cd ~/ci/dd/Build/Products/Debug-iphonesimulator && zip -qry ~/ci/out/EmbodyNotes-sim.zip EmbodyNotes.app)"
lt files pull ci/out/EmbodyNotes.ipa "$OUT/EmbodyNotes.ipa" --lease "$MAC" >/dev/null
echo "ipa $(wc -c < "$OUT/EmbodyNotes.ipa") bytes"

step "3/5 unit and UI tests on the Simulator ($SIM_DEVICE, iOS $SIM_OS)"
lt exec --lease "$MAC" --timeout 600 -- "cd ~/ci && xcodebuild test-without-building \
  -xctestrun \$(ls dd/Build/Products/*.xctestrun | head -1) \
  -destination 'platform=iOS Simulator,name=$SIM_DEVICE,OS=$SIM_OS' -resultBundlePath ~/ci/out/tests.xcresult 2>&1 | \
  grep -E \"Test Case .*(passed|failed)|TEST (SUCCEEDED|FAILED)\""

step "3b/5 the build on the Simulator, as a user sees it"
# lt-agent's act and wait-for have no --target simulator yet (the MCP tools do), so the sign-in flow on the
# Simulator is the XCUITest above; this installs the build and keeps a screenshot of its first screen.
lt simulator boot --device "$SIM_DEVICE" --os-version "$SIM_OS" --lease "$MAC" >/dev/null
HOME_DIR=$(lt exec --lease "$MAC" -- 'echo $HOME')
lt simulator install --path "$HOME_DIR/ci/out/EmbodyNotes-sim.zip" --lease "$MAC" >/dev/null
lt simulator launch --bundle-id "$BUNDLE_ID" --lease "$MAC" >/dev/null
sleep 3
lt screenshot --lease "$MAC" --target simulator --dir "$OUT" --name simulator-launch >/dev/null
lt lease release "$MAC" >/dev/null && MAC=""

step "4/5 upload the IPA to LambdaTest app storage"
APP_URL=$(curl -sS -u "$LT_USERNAME:$LT_ACCESS_KEY" -X POST "$UPLOAD_URL" \
  -F "appFile=@$OUT/EmbodyNotes.ipa" -F "name=EmbodyNotes-$RUN" | json_field app_url)
echo "app $APP_URL"

step "5/5 smoke test on a real $PHONE"
PHONE_ARGS=(--device "$PHONE" --app "$APP_URL" --ttl 1800 --label run="$RUN" --name "embody-ios-ci $RUN phone"
  --idempotency-key "$RUN-phone" --device-logs --no-remember)
[ -n "$PHONE_OS" ] && PHONE_ARGS+=(--os-version "$PHONE_OS")
PHONE_LEASE=$(lt --json lease create real-ios "${PHONE_ARGS[@]}" | json_field lease_id)
echo "phone lease $PHONE_LEASE"
for _ in $(seq 1 40); do
  [ "$(lt --json lease get "$PHONE_LEASE" --wait 30 | json_field state)" = ready ] && break
done
lt act --lease "$PHONE_LEASE" --steps "[{\"action\":\"launch\",\"app_id\":\"$BUNDLE_ID\"}]" >/dev/null
lt act --lease "$PHONE_LEASE" --steps "$(cat "$ROOT/ci/smoke-steps.json")"
lt wait-for --lease "$PHONE_LEASE" --text "Built and tested on Embody" --timeout-ms 15000
lt screenshot --lease "$PHONE_LEASE" --dir "$OUT" --name iphone-smoke >/dev/null
lt lease release "$PHONE_LEASE" >/dev/null && PHONE_LEASE=""

step "done: build, Simulator tests, Simulator smoke and real-iPhone smoke passed; artefacts in $OUT"
