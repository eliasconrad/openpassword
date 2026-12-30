'use strict';
/* OpenPassword toolbar popup. Copy actions put values on the Mac clipboard from the app
   (with auto-clear); secret values never pass through this page. */
const $ = id => document.getElementById(id);
const esc = s => String(s == null ? '' : s).replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
const send = msg => chrome.runtime.sendMessage(msg).catch(e => ({ ok: false, error: String(e && e.message || e) }));

const ICONS = {
  user: '<svg viewBox="0 0 16 16" fill="none"><circle cx="8" cy="5.5" r="2.6" stroke="currentColor" stroke-width="1.4"/><path d="M3 13.5c.8-2.4 2.8-3.6 5-3.6s4.2 1.2 5 3.6" stroke="currentColor" stroke-width="1.4" stroke-linecap="round"/></svg>',
  key: '<svg viewBox="0 0 16 16" fill="none"><circle cx="5.5" cy="8" r="3" stroke="currentColor" stroke-width="1.4"/><path d="M8.5 8h6M12.5 8v2.5" stroke="currentColor" stroke-width="1.4" stroke-linecap="round"/></svg>',
  otp: '<svg viewBox="0 0 16 16" fill="none"><circle cx="8" cy="8.5" r="5.5" stroke="currentColor" stroke-width="1.4"/><path d="M8 5.5v3l2 1.5M6.5 1.5h3" stroke="currentColor" stroke-width="1.4" stroke-linecap="round"/></svg>',
};

let tab = null;
let unlocked = false;
let timer = null;

function setState(state, text) { const el = $('state'); el.dataset.state = state; el.textContent = text; $('lock').textContent = state === 'unlocked' ? 'Lock' : 'Unlock'; }

function toast(text) {
  const t = document.createElement('div');
  t.className = 'toast';
  t.textContent = text;
  document.body.appendChild(t);
  setTimeout(() => t.remove(), 1600);
}

function empty(title, text, action) {
  $('body').innerHTML = `<div class="empty"><strong>${esc(title)}</strong>${esc(text)}${action ? `<br><button class="primary" id="emptyAction" type="button">${esc(action.label)}</button>` : ''}</div>`;
  if (action) $('emptyAction').addEventListener('click', action.run);
}

function itemHTML(item, canFill) {
  const initial = esc((item.title || '?').trim().charAt(0).toUpperCase());
  return `<div class="item" data-id="${esc(item.id)}">
    <span class="tile">${initial}</span>
    <span class="info"><div class="t1">${esc(item.title)}</div><div class="t2">${esc(item.username || item.url || '')}</div></span>
    <span class="acts">
      ${item.username ? `<button class="icon" data-copy="username" title="Copy username" aria-label="Copy username">${ICONS.user}</button>` : ''}
      ${item.hasPassword ? `<button class="icon" data-copy="password" title="Copy password" aria-label="Copy password">${ICONS.key}</button>` : ''}
      ${item.hasTOTP ? `<button class="icon" data-copy="totp" title="Copy one-time code" aria-label="Copy one-time code">${ICONS.otp}</button>` : ''}
    </span>
    ${canFill && item.match && item.match !== 'none' ? '<button class="fill" data-fill type="button">Fill</button>' : ''}
  </div>`;
}

function render(sections) {
  const html = sections.filter(s => s.items.length).map(s => `<div class="label">${esc(s.label)}</div>${s.items.map(i => itemHTML(i, s.fill)).join('')}`).join('');
  if (!html) { empty('No logins found', 'Nothing matches this site or search.'); return; }
  $('body').innerHTML = html;
}

function handleFailure(res) {
  if (res.code === 'locked') {
    unlocked = false;
    setState('locked', 'Locked');
    empty('OpenPassword is locked', 'Unlock the app to see your logins.', { label: 'Unlock OpenPassword', run: () => send({ type: 'popup:unlock' }).then(() => window.close()) });
    return;
  }
  setState('error', 'Offline');
  empty('Cannot reach OpenPassword', res.error || 'Open the app and turn on browser support in Settings > Browser.', { label: 'Open app', run: () => send({ type: 'popup:open' }) });
}

async function load() {
  const status = await send({ type: 'popup:status' });
  if (!status.ok) { handleFailure(status); return; }
  unlocked = !!status.unlocked;
  if (!unlocked) { handleFailure({ code: 'locked' }); return; }
  setState('unlocked', 'Unlocked');
  await refresh();
}

async function refresh() {
  const q = $('q').value.trim();
  const url = tab && /^https?:/.test(tab.url || '') ? tab.url : '';
  if (q) {
    const res = await send({ type: 'popup:search', query: q, url });
    if (!res.ok) { handleFailure(res); return; }
    render([{ label: 'Results', items: res.items || [], fill: true }]);
    return;
  }
  if (!url) { empty('No website', 'Search to find a login.'); return; }
  const res = await send({ type: 'popup:matches', url });
  if (!res.ok) { handleFailure(res); return; }
  let host = '';
  try { host = new URL(url).hostname; } catch (_) {}
  if (!(res.items || []).length) { empty('No logins for this site', `Nothing saved for ${host}. Search to find another login.`); return; }
  render([{ label: `Logins for ${host}`, items: res.items, fill: true }]);
}

$('body').addEventListener('click', async e => {
  const row = e.target.closest('.item');
  if (!row) return;
  const id = row.dataset.id;
  const copy = e.target.closest('[data-copy]');
  if (copy) {
    const res = await send({ type: 'popup:copy', itemId: id, field: copy.dataset.copy });
    toast(res.ok ? 'Copied. The clipboard clears itself.' : (res.error || 'Could not copy.'));
    return;
  }
  if (e.target.closest('[data-fill]') && tab) {
    const res = await send({ type: 'popup:fill', tabId: tab.id, itemId: id });
    if (res && res.ok) window.close(); else toast((res && res.error) || 'Could not fill.');
  }
});

$('q').addEventListener('input', () => { clearTimeout(timer); timer = setTimeout(() => { if (unlocked) refresh(); }, 150); });
$('open').addEventListener('click', () => send({ type: 'popup:open' }).then(() => window.close()));
$('lock').addEventListener('click', async () => {
  if (unlocked) { await send({ type: 'popup:lock' }); unlocked = false; handleFailure({ code: 'locked' }); }
  else { await send({ type: 'popup:unlock' }); window.close(); }
});

// The user hid OpenPassword on this site from the inline menu: offer to show it again.
async function hiddenNotice() {
  if (!tab || !tab.url) return;
  const res = await send({ type: 'popup:hidden', url: tab.url });
  if (!res || !res.hidden) return;
  const bar = document.createElement('div');
  bar.className = 'hidden-note';
  bar.innerHTML = '<span>OpenPassword is hidden on this site.</span><button type="button" class="ghost" id="unhide">Show again</button>';
  document.querySelector('.search').after(bar);
  $('unhide').addEventListener('click', async () => { await send({ type: 'popup:unhide', url: tab.url }); bar.remove(); toast('Reload the page to see OpenPassword again'); });
}

chrome.tabs.query({ active: true, currentWindow: true }).then(tabs => { tab = tabs[0] || null; load(); hiddenNotice(); });
$('q').focus();
