// End-to-end checks of the extension in Chrome for Testing against the debug app (demo data,
// auto-approve). Run with Tests/browser/run.sh.
import { shadowBoxes, clickRow } from './lib.mjs';

export default async function ({ browser, open, check, sleep }) {
  const values = (page, ids) => page.evaluate(list => list.map(id => document.getElementById(id).value), ids);

  // Login fill by mouse.
  const page = await open('https://github.com/login');
  await page.click('#login_field');
  await sleep(1500);
  check('inline button appears on the username field', (await shadowBoxes(page, 'btn')).some(b => b.w > 0));
  check('GitHub is offered and fills', (await clickRow(page, sleep, 'GitHub')).ok);
  await sleep(1300);
  const filled = await values(page, ['login_field', 'password']);
  check('username and password filled', filled[0] && filled[1]);

  // Lookalike domain and page scripts.
  const evil = await open('https://github.com.evil.example/login');
  await evil.click('#login_field');
  await sleep(1500);
  check('no logins on a lookalike domain', !(await shadowBoxes(evil, 'row')).some(r => /GitHub/.test(r.text)));
  const p3 = await open('https://github.com/login');
  await p3.click('#login_field');
  await sleep(1500);
  const synthetic = await p3.evaluate(() => {
    document.querySelector('openpassword-ui').dispatchEvent(new MouseEvent('click', { bubbles: true }));
    return document.querySelector('#password').value.length;
  });
  check('a page script cannot trigger a fill', synthetic === 0);

  // Keyboard.
  const k = await open('https://github.com/login');
  await k.focus('#login_field');
  await sleep(500);
  await k.keyboard.press('ArrowDown');
  await sleep(1400);
  await k.keyboard.press('Enter');
  await sleep(1200);
  const kv = await values(k, ['login_field', 'password']);
  check('keyboard: Down then Enter fills', kv[0] && kv[1]);

  // Multi-step sign-in in one tab.
  const m = await open('https://github.com/step1');
  await m.click('#email');
  await sleep(1500);
  await clickRow(m, sleep, 'GitHub');
  await sleep(1200);
  await m.goto('https://github.com/step2', { waitUntil: 'domcontentloaded' });
  await sleep(900);
  await m.click('#pw');
  await sleep(1800);
  const rows = await shadowBoxes(m, 'row');
  check('step 2 offers "Continue as" first', rows.length && /Continue as/.test(rows[0].text));
  await sleep(600);
  // A menu that opened by itself has no preselected row: choose with an arrow key first.
  if (!(await shadowBoxes(m, 'sel')).length) { await m.keyboard.press('ArrowDown'); await sleep(200); }
  await m.keyboard.press('Enter');
  await sleep(1200);
  check('step 2 fills the password', (await values(m, ['pw']))[0]);

  // Cards and addresses.
  const c = await open('https://shop.example.test/checkout');
  await c.click('#cc');
  await sleep(1500);
  const cardRow = (await shadowBoxes(c, 'row')).find(r => /••••/.test(r.text));
  check('saved card is offered', Boolean(cardRow));
  if (cardRow) { await sleep(600); await c.mouse.click(cardRow.x, cardRow.y); }
  await sleep(2500);
  check('card number, name, expiry and CVC filled', (await values(c, ['cc', 'ccname', 'mm', 'yy', 'cvc'])).every(Boolean));
  await c.click('#fn');
  await sleep(1500);
  const idRow = (await shadowBoxes(c, 'row')).find(r => !/Hide/.test(r.text));
  if (idRow) { await sleep(600); await c.mouse.click(idRow.x, idRow.y); }
  await sleep(1500);
  check('identity fills the address form', (await values(c, ['fn', 'em', 'tel', 'addr'])).filter(Boolean).length >= 3);
  const hiddenAddr = await values(c, ['hiddenaddr', 'fadedaddr', 'clippedaddr']);
  check('hidden, faded and clipped address fields stay empty', hiddenAddr.every(v => v === ''), JSON.stringify(hiddenAddr));
  // Address forms inside a frame from another website get nothing.
  const fr = await open('https://shop.example.test/framed');
  await sleep(800);
  const frame = fr.frames().find(f => f.url().includes('forms.other.test'));
  const box = frame && await (await frame.$('#fn')).boundingBox();
  if (box) await fr.mouse.click(box.x + 10, box.y + box.height / 2);
  await sleep(1500);
  const frameTarget = browser.targets().find(t => t.type() !== 'page' && t.type() !== 'tab' && t.url().includes('forms.other.test'));
  const frRows = await shadowBoxes(fr, 'row', frameTarget);
  const frNotes = await shadowBoxes(fr, 'note', frameTarget);
  check('no address fill into a third-party frame', Boolean(box) && !frRows.some(r => /Passport/.test(r.text)) && frNotes.some(n => /another website/.test(n.text)), frNotes.map(n => n.text).join(' | '));
  const h = await open('http://insecure.example.test/checkout');
  await h.click('#cc');
  await sleep(1500);
  check('no cards on http pages', !(await shadowBoxes(h, 'row')).some(r => /••••/.test(r.text)));

  // Hide on this site (last: it hides github.com for the rest of the run).
  const hd = await open('https://github.com/login');
  await hd.click('#login_field');
  await sleep(1500);
  const hid = await clickRow(hd, sleep, 'Hide OpenPassword');
  await sleep(800);
  const hd2 = await open('https://github.com/login');
  await hd2.click('#login_field');
  await sleep(1500);
  check('hidden site shows no button', hid.ok && !(await shadowBoxes(hd2, 'btn')).some(b => b.w > 0 && b.h > 0));
}
