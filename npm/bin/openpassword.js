#!/usr/bin/env node
// OpenPassword installer and launcher. No dependencies.
//   npx openpassword install   download the latest notarized app from GitHub Releases
//   npx openpassword mcp       run the MCP bridge (use as the MCP "command" in Claude)
//   npx openpassword run ...   run the lease CLI (openpassword run --lease ... -- cmd)
// The download is accepted only if macOS Gatekeeper reports it as notarized and it is
// signed by the expected Developer ID team.
'use strict';
const { spawnSync, spawn } = require('child_process');
const fs = require('fs');
const os = require('os');
const path = require('path');
const https = require('https');

const REPO = 'eliasconrad/openpassword';
const TEAM_ID = 'W767M6TSQ7';
const APP_NAME = 'OpenPassword.app';
const BUNDLE_ID = 'eu.eliasconrad.openpassword';
const REQUIREMENT = `=anchor apple generic and identifier "${BUNDLE_ID}" and certificate 1[field.1.2.840.113635.100.6.2.6] exists and certificate leaf[field.1.2.840.113635.100.6.1.13] exists and certificate leaf[subject.OU] = "${TEAM_ID}"`;

function plistValue(app, key) {
  const r = run('/usr/bin/plutil', ['-extract', key, 'raw', '-o', '-', path.join(app, 'Contents', 'Info.plist')]);
  return r.ok ? r.out.trim() : null;
}

function compareVersions(a, b) {
  const pa = a.split('.').map(Number), pb = b.split('.').map(Number);
  for (let i = 0; i < Math.max(pa.length, pb.length); i++) {
    const d = (pa[i] || 0) - (pb[i] || 0);
    if (d) return d;
  }
  return 0;
}

function fail(message) { console.error(`openpassword: ${message}`); process.exit(1); }
if (process.platform !== 'darwin') fail('OpenPassword runs on macOS only for now.');

function installedApp() {
  for (const dir of ['/Applications', path.join(os.homedir(), 'Applications')]) {
    const app = path.join(dir, APP_NAME);
    if (fs.existsSync(app)) return app;
  }
  return null;
}

function get(url, headers) {
  return new Promise((resolve, reject) => {
    https.get(url, { headers: { 'User-Agent': 'openpassword-npm', ...headers } }, res => {
      if ([301, 302, 303, 307, 308].includes(res.statusCode) && res.headers.location) {
        res.resume();
        return resolve(get(res.headers.location, headers));
      }
      if (res.statusCode !== 200) { res.resume(); return reject(new Error(`HTTP ${res.statusCode} for ${url}`)); }
      resolve(res);
    }).on('error', reject);
  });
}

async function json(url) {
  const res = await get(url, { Accept: 'application/vnd.github+json' });
  let body = '';
  for await (const chunk of res) body += chunk;
  return JSON.parse(body);
}

function run(cmd, args) {
  const r = spawnSync(cmd, args, { encoding: 'utf8' });
  return { ok: r.status === 0, out: `${r.stdout || ''}${r.stderr || ''}` };
}

async function install() {
  const release = await json(`https://api.github.com/repos/${REPO}/releases/latest`);
  const asset = (release.assets || []).find(a => /^OpenPassword-.*\.zip$/.test(a.name));
  if (!asset) fail(`no app download in release ${release.tag_name || ''}`);
  const work = fs.mkdtempSync(path.join(os.tmpdir(), 'openpassword-'));
  const zip = path.join(work, asset.name);
  process.stdout.write(`Downloading ${asset.name}... `);
  const res = await get(asset.browser_download_url, {});
  await new Promise((resolve, reject) => res.pipe(fs.createWriteStream(zip)).on('finish', resolve).on('error', reject));
  console.log('done');

  const unpack = path.join(work, 'app');
  fs.mkdirSync(unpack);
  if (!run('/usr/bin/ditto', ['-x', '-k', zip, unpack]).ok) fail('could not unpack the download');
  const app = path.join(unpack, APP_NAME);
  if (!fs.existsSync(app)) fail('the download does not contain OpenPassword.app');

  const gate = run('/usr/sbin/spctl', ['-a', '-vv', '-t', 'exec', app]);
  if (!gate.ok || !/Notarized Developer ID/.test(gate.out)) fail(`Gatekeeper rejected the download:\n${gate.out}`);
  // codesign enforces the identity: Developer ID chain, our team, our bundle ID.
  const sig = run('/usr/bin/codesign', ['--verify', '--deep', '--strict', '-R', REQUIREMENT, app]);
  if (!sig.ok) fail(`the download is not signed by the OpenPassword team:\n${sig.out}`);

  const version = plistValue(app, 'CFBundleShortVersionString');
  const tag = String(release.tag_name || '').replace(/^v/, '');
  if (!version || version !== tag) fail(`the app version (${version || 'unknown'}) does not match the release (${tag})`);
  const current = installedApp();
  const currentVersion = current ? plistValue(current, 'CFBundleShortVersionString') : null;
  if (currentVersion && compareVersions(version, currentVersion) < 0 && !rest.includes('--force')) {
    fail(`installed ${currentVersion} is newer than ${version}. Use --force to downgrade.`);
  }

  let targetDir = '/Applications';
  try { fs.accessSync(targetDir, fs.constants.W_OK); } catch { targetDir = path.join(os.homedir(), 'Applications'); fs.mkdirSync(targetDir, { recursive: true }); }
  const target = path.join(targetDir, APP_NAME);
  if (fs.existsSync(target)) {
    run('/usr/bin/osascript', ['-e', `tell application id "${BUNDLE_ID}" to quit`]);
    fs.rmSync(target, { recursive: true, force: true });
  }
  if (!run('/usr/bin/ditto', [app, target]).ok) fail(`could not copy the app to ${targetDir}`);
  fs.rmSync(work, { recursive: true, force: true });
  console.log(`Installed ${release.tag_name} to ${target}. Later updates arrive inside the app.`);
  console.log('MCP config: { "command": "npx", "args": ["-y", "openpassword", "mcp"], "env": { "OPENPASSWORD_TOKEN": "<token>" } }');
}

function helper(name, args) {
  const app = installedApp();
  if (!app) fail('OpenPassword is not installed. Run: npx openpassword install');
  const child = spawn(path.join(app, 'Contents', 'Helpers', name), args, { stdio: 'inherit' });
  child.on('exit', code => process.exit(code == null ? 1 : code));
}

const [command, ...rest] = process.argv.slice(2);
switch (command) {
  case 'install':
  case 'update':
    install().catch(err => fail(err.message));
    break;
  case 'mcp':
    helper('openpassword-mcp', rest);
    break;
  case 'run':
    helper('openpassword', ['run', ...rest]);
    break;
  default:
    console.log('Usage: npx openpassword install | mcp | run --lease <id> --token <token> -- <command>');
    process.exit(command ? 1 : 0);
}
