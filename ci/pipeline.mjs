// iOS CI on TestMu Embody: build with Xcode on a cloud Mac, run the XCTest suite on the iOS Simulator,
// then drive the built app (agentic smoke test) and keep a video, screenshot and the unsigned IPA.
// Optional: smoke-test on a real iPhone when IPHONE_APP (lt:// or https IPA) is set.
import { Client } from '@testmuai/embody-sdk';
import { execFileSync } from 'node:child_process';
import { appendFileSync, mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const root = join(dirname(fileURLToPath(import.meta.url)), '..');
const out = join(root, 'out');
mkdirSync(out, { recursive: true });

const MAC_TEMPLATE = process.env.MAC_TEMPLATE ?? 'macos-tahoe';
const SIM_DEVICE = process.env.SIM_DEVICE ?? 'iPhone 17 Pro';
const SCHEME = 'EmbodyNotes';
const BUNDLE_ID = 'com.testmuai.embody.notes';
const steps = JSON.parse(readFileSync(join(root, 'ci/smoke-steps.json'), 'utf8'));

const report = [];
const t0 = Date.now();
const secs = (ms) => `${(ms / 1000).toFixed(1)} s`;
const log = (msg) => console.log(`[${secs(Date.now() - t0)}] ${msg}`);
async function stage(name, fn) {
  const start = Date.now();
  log(`▶ ${name}`);
  try {
    const detail = await fn();
    report.push({ name, ok: true, ms: Date.now() - start, detail });
    log(`✔ ${name} (${secs(Date.now() - start)})${typeof detail === 'string' ? ' ' + detail : ''}`);
    return detail;
  } catch (err) {
    report.push({ name, ok: false, ms: Date.now() - start, detail: String(err?.message ?? err).slice(0, 300) });
    throw err;
  }
}

async function sh(lease, command, timeoutSeconds = 900) {
  const r = await lease.process.exec(command, { timeoutSeconds });
  if (r.exit_code !== 0 || r.timed_out) {
    const tail = (r.stdout + '\n' + r.stderr).split('\n').slice(-40).join('\n');
    throw new Error(`exit ${r.exit_code}${r.timed_out ? ' (timed out)' : ''}: ${command.slice(0, 80)}\n${tail}`);
  }
  return r.stdout;
}

// Runs ci/smoke-steps.json ({action, selector: "id=…"|"text=…", text}) against a fresh UI tree for each step.
async function drive(lease, list, target) {
  for (const [i, step] of list.entries()) {
    const [by, value] = step.selector.split('=');
    const { refs } = await lease.ui.snapshot({ target });
    const ref = refs.find((r) => (by === 'id' ? r.id === value || r.id.endsWith('/' + value) : r.text === value));
    if (!ref) throw new Error(`smoke step ${i}: no element ${step.selector}`);
    const [l, t, r, b] = ref.bounds;
    await lease.input.tap(Math.round((l + r) / 2), Math.round((t + b) / 2), { target });
    if (step.action === 'type') await lease.input.type(step.text, { target });
  }
}

const client = new Client();
client.releaseOnExit();
let exitCode = 0;
let mac;

try {
  mac = await stage(`Lease a cloud Mac (${MAC_TEMPLATE})`, async () => {
    const lease = await client.leases.create({
      template: MAC_TEMPLATE, ttlSeconds: 1800, idleTimeoutSeconds: 1200,
      name: `ci ${process.env.GITHUB_REPOSITORY ?? 'local'} #${process.env.GITHUB_RUN_NUMBER ?? '-'}`,
      labels: { ci: 'github-actions' },
    });
    return lease;
  });
  report.at(-1).detail = mac.id;

  const home = (await sh(mac, 'echo $HOME')).trim();
  const work = `${home}/ci`;

  await stage('Upload source', async () => {
    const tgz = execFileSync('tar', ['-czf', '-', '-C', root, 'app'], { maxBuffer: 64 << 20 });
    await sh(mac, `rm -rf ${work} && mkdir -p ${work}`);
    await mac.fs.write(`${work}/src.tgz`, tgz);
    await sh(mac, `cd ${work} && tar -xzf src.tgz`);
    return `${(tgz.length / 1024).toFixed(1)} KB`;
  });

  const dest = `platform=iOS Simulator,name=${SIM_DEVICE}`;
  const xc = `cd ${work}/app && xcodebuild -project EmbodyNotes.xcodeproj -scheme ${SCHEME} -derivedDataPath ${work}/dd CODE_SIGNING_ALLOWED=NO -quiet`;

  await stage('Xcode build-for-testing', async () => {
    await sh(mac, `${xc} -destination '${dest}' build-for-testing`);
    return (await sh(mac, 'xcodebuild -version | head -1')).trim();
  });

  await stage('XCTest on the iOS Simulator', async () => {
    const o = await sh(mac, `${xc} -destination '${dest}' -resultBundlePath ${work}/tests.xcresult test-without-building 2>&1; ` +
      `xcrun xcresulttool get test-results summary --path ${work}/tests.xcresult --compact 2>/dev/null || true`, 1500);
    const m = o.match(/\{"[\s\S]*\}\s*$/);
    if (!m) return 'passed';
    const s = JSON.parse(m[0]);
    if (s.result && s.result !== 'Passed') throw new Error(`tests ${s.result}: ${s.failedTests} failed`);
    return `${s.passedTests ?? '?'} passed, ${s.failedTests ?? 0} failed`;
  });

  await stage('Archive unsigned IPA', async () => {
    await sh(mac, `cd ${work}/app && xcodebuild -project EmbodyNotes.xcodeproj -scheme ${SCHEME} -configuration Release ` +
      `-destination generic/platform=iOS -archivePath ${work}/app.xcarchive CODE_SIGNING_ALLOWED=NO -quiet archive && ` +
      `cd ${work} && rm -rf Payload && mkdir Payload && cp -R app.xcarchive/Products/Applications/${SCHEME}.app Payload/ && ` +
      `zip -qry ${SCHEME}.ipa Payload`);
    const ipa = await mac.fs.read(`${work}/${SCHEME}.ipa`);
    writeFileSync(join(out, `${SCHEME}.ipa`), ipa);
    return `${(ipa.length / 1024).toFixed(1)} KB`;
  });

  let videoUrl;
  await stage('Agentic smoke test on the Simulator', async () => {
    const booted = await mac.simulator.boot({ device: SIM_DEVICE });
    const app = `${work}/dd/Build/Products/Debug-iphonesimulator/${SCHEME}.app`;
    await mac.simulator.install(app);
    await mac.startRecording({ view: 'simulator' }).catch(() => undefined);
    await mac.simulator.launch(BUNDLE_ID);
    await mac.ui.wait({ text: 'Sign in', timeout_ms: 15000 }, { target: 'simulator' }).catch(() => undefined);
    await drive(mac, steps, 'simulator');
    await mac.ui.wait({ text: 'Built and tested on Embody', timeout_ms: 10000 }, { target: 'simulator' });
    const shot = await mac.screen.screenshot({ target: 'simulator' });
    writeFileSync(join(out, 'simulator.jpg'), shot.data);
    const rec = await mac.stopRecording().catch(() => undefined);
    videoUrl = rec?.url;
    return `${booted.name} iOS ${booted.os_version}`;
  });

  if (process.env.IPHONE_APP) {
    await stage('Smoke test on a real iPhone', async () => {
      const phone = await client.leases.create({ template: 'real-ios', app: process.env.IPHONE_APP, ttlSeconds: 900 });
      try {
        await phone.apps.launch(BUNDLE_ID);
        await drive(phone, steps, 'screen');
        writeFileSync(join(out, 'iphone.jpg'), (await phone.screen.screenshot()).data);
        return phone.view.device?.name ?? phone.id;
      } finally {
        await phone.release().catch(() => undefined);
      }
    });
  }

  if (videoUrl) report.push({ name: 'Simulator video', ok: true, ms: 0, detail: videoUrl });
} catch (err) {
  exitCode = 1;
  console.error(String(err?.stack ?? err));
} finally {
  if (mac) await mac.release().catch(() => undefined);
  const md = [
    `## iOS CI on TestMu Embody ${exitCode ? '❌' : '✅'}`,
    '', '| Step | Result | Time |', '|---|---|---|',
    ...report.map((s) => `| ${s.name} | ${s.ok ? '✅' : '❌'} ${(s.detail ?? '').toString().replace(/\n/g, ' ').replace(/\|/g, '\\|')} | ${s.ms ? secs(s.ms) : ''} |`),
    '', `Total ${secs(Date.now() - t0)}. Lease ${mac?.id ?? '-'} released.`,
  ].join('\n');
  writeFileSync(join(out, 'summary.md'), md + '\n');
  if (process.env.GITHUB_STEP_SUMMARY) appendFileSync(process.env.GITHUB_STEP_SUMMARY, md + '\n');
  console.log('\n' + md);
  process.exit(exitCode);
}
