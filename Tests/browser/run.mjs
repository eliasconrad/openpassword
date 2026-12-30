// Headless Chrome for Testing + the real OpenPassword extension + native host + debug app.
import { createRequire } from 'node:module';
const puppeteer = createRequire(new URL('./package.json', import.meta.url).pathname)('puppeteer-core');
import fs from 'node:fs';
const [,, chromePath, extDir, profile, hostBin, pagesDir] = process.argv;
fs.mkdirSync(profile + '/NativeMessagingHosts', { recursive: true });
fs.writeFileSync(profile + '/NativeMessagingHosts/eu.eliasconrad.openpassword.json', JSON.stringify({
  name: 'eu.eliasconrad.openpassword', description: 'test', path: hostBin, type: 'stdio',
  allowed_origins: ['chrome-extension://iemgdemcbododambidbpkaccobmfbdmf/'] }));
const browser = await puppeteer.launch({ executablePath: chromePath, headless: true, userDataDir: profile,
  args: [`--disable-extensions-except=${extDir}`, `--load-extension=${extDir}`, '--no-first-run', '--no-default-browser-check'] });
const results = [];
const check = (name, ok, extra = '') => { results.push(`${ok ? 'PASS' : 'FAIL'} ${name}${extra ? ' - ' + extra : ''}`); };
const sleep = ms => new Promise(r => setTimeout(r, ms));
async function open(url, file) {
  const page = await browser.newPage();
  await page.setRequestInterception(true);
  page.on('request', req => {
    const u = new URL(req.url());
    const f = pagesDir + '/' + (u.hostname + u.pathname).replace(/[^a-z0-9.]/gi, '_') + '.html';
    if (fs.existsSync(f)) req.respond({ status: 200, contentType: 'text/html', body: fs.readFileSync(f) });
    else if (req.url().startsWith('chrome') ) req.continue(); else req.respond({ status: 404, body: '' });
  });
  page.on('console', m => { if (/OPTEST|OPDBG/.test(m.text())) console.log(m.text()); });
  await page.bringToFront();
  await page.goto(url, { waitUntil: 'domcontentloaded' });
  await sleep(800);
  return page;
}
// Clicks a menu row by its visible title. The UI is in a closed shadow root, so we find the
// row's position through the extension's test-free path: Accessibility tree.
async function rowBox(page, label) {
  const snap = await page.accessibility.snapshot({ interestingOnly: false });
  let found = null;
  const walk = n => { if (!n || found) return; if ((n.role === 'menuitem' || n.role === 'button') && n.name && n.name.includes(label)) found = n; (n.children || []).forEach(walk); };
  walk(snap);
  return found;
}
const exported = { browser, open, check, sleep, rowBox, results };
const scenario = await import(new URL('./scenario.mjs', import.meta.url).pathname);
try { await scenario.default(exported); } catch (e) { check('scenario threw', false, e.stack); }
console.log(results.join('\n'));
await browser.close();
process.exit(results.some(r => r.startsWith('FAIL')) ? 1 : 0);
