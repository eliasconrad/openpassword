'use strict';
/* OpenPassword background service worker.
   Content scripts and the popup talk to this worker; this worker talks to the native host
   (openpassword-browser-host), which talks to the OpenPassword app on 127.0.0.1.
   The page URL and origin always come from `sender` (set by the browser), never from the page.
   Secrets returned by the app are sent back only to the frame that asked for them. */

const HOST_NAME = 'eu.eliasconrad.openpassword';
const SAVE_TTL_MS = 2 * 60 * 1000;

let port = null;
let nextId = 1;
const pending = new Map();
const passkeyBusy = new Set();

function connect() {
  if (port) return port;
  port = chrome.runtime.connectNative(HOST_NAME);
  port.onMessage.addListener(msg => {
    const entry = pending.get(String(msg && msg.id));
    if (!entry) return;
    pending.delete(String(msg.id));
    clearTimeout(entry.timer);
    entry.resolve(msg);
  });
  port.onDisconnect.addListener(() => {
    const reason = (chrome.runtime.lastError && chrome.runtime.lastError.message) || 'The OpenPassword host stopped.';
    for (const entry of pending.values()) {
      clearTimeout(entry.timer);
      entry.resolve({ ok: false, code: 'host', error: hostErrorText(reason) });
    }
    pending.clear();
    port = null;
  });
  return port;
}

function hostErrorText(reason) {
  if (/not found|forbidden|not allowed/i.test(reason)) return 'Browser support is not installed. Open OpenPassword > Settings > Browser.';
  return reason;
}

/** Sends one request to the host. Always resolves with {ok, ...}. */
function hostCall(type, payload = {}, timeoutMs = 20000) {
  return new Promise(resolve => {
    let p;
    try { p = connect(); } catch (e) { resolve({ ok: false, code: 'host', error: hostErrorText(String(e && e.message || e)) }); return; }
    const id = String(nextId++);
    const timer = setTimeout(() => { pending.delete(id); resolve({ ok: false, code: 'timeout', error: 'OpenPassword did not answer in time.' }); }, timeoutMs);
    pending.set(id, { resolve, timer });
    try { p.postMessage({ id, type, payload }); } catch (e) {
      clearTimeout(timer); pending.delete(id);
      resolve({ ok: false, code: 'host', error: String(e && e.message || e) });
    }
  });
}

/* ---------- helpers ---------- */

function senderURL(sender) {
  try {
    const url = new URL(sender.url);
    if (url.protocol !== 'https:' && url.protocol !== 'http:') return null;
    return url;
  } catch (_) { return null; }
}

function isLoopback(host) { return host === 'localhost' || host === '127.0.0.1' || host === '[::1]' || host.endsWith('.localhost'); }

function fromPopup(sender) { return sender.id === chrome.runtime.id && !sender.tab; }

function b64url(bytes) {
  let s = '';
  const arr = bytes instanceof Uint8Array ? bytes : new Uint8Array(bytes);
  for (let i = 0; i < arr.length; i++) s += String.fromCharCode(arr[i]);
  return btoa(s).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
}

async function sha256(bytes) { return new Uint8Array(await crypto.subtle.digest('SHA-256', bytes)); }

function isB64url(s, max = 4096) { return typeof s === 'string' && s.length <= max && /^[A-Za-z0-9_-]*$/.test(s); }

function topOrigin(sender) { try { return new URL(sender.tab.url).origin; } catch (_) { return ''; } }

/* ---------- save prompt state (memory-only session storage) ---------- */

async function setPendingSave(tabId, data) { await chrome.storage.session.set({ ['save:' + tabId]: data }); }
async function getPendingSave(tabId) {
  const key = 'save:' + tabId;
  const got = await chrome.storage.session.get(key);
  const data = got[key];
  if (!data) return null;
  if (Date.now() - data.at > SAVE_TTL_MS) { await chrome.storage.session.remove(key); return null; }
  return data;
}
async function clearPendingSave(tabId) { await chrome.storage.session.remove('save:' + tabId); }
chrome.tabs.onRemoved.addListener(tabId => { clearPendingSave(tabId); passkeyBusy.delete(tabId); chrome.storage.session.remove('recent:' + tabId); });

/* ---------- multi-step sign-in: the login used in this tab a moment ago ---------- */

const RECENT_TTL_MS = 3 * 60 * 1000;
// Last two labels of the host: enough to follow login.example.com -> example.com. The app
// still checks the real address on every fill.
function siteOf(host) { const parts = String(host || '').split('.'); return parts.slice(-2).join('.'); }
async function setRecent(tabId, url, item) {
  await chrome.storage.session.set({ ['recent:' + tabId]: { at: Date.now(), site: siteOf(url.hostname), ...item } });
}
async function getRecent(tabId, url) {
  const key = 'recent:' + tabId;
  const got = (await chrome.storage.session.get(key))[key];
  if (!got || Date.now() - got.at > RECENT_TTL_MS || got.site !== siteOf(url.hostname)) return null;
  return { itemId: got.itemId, title: got.title, username: got.username };
}

/* ---------- sites where the user hid OpenPassword ---------- */

async function isHidden(url) { const key = 'hidden:' + url.hostname; return Boolean((await chrome.storage.local.get(key))[key]); }

function promptView(data) {
  let host = '';
  try { host = new URL(data.url).hostname; } catch (_) {}
  return { action: data.action, title: data.title || host, username: data.username || '', host };
}

/* ---------- passkeys ---------- */

async function passkeyCreate(sender, o) {
  const url = senderURL(sender);
  if (!url || !o || typeof o !== 'object') return { fallback: true };
  if (url.protocol !== 'https:' && !isLoopback(url.hostname)) return { fallback: true };
  // Cross-origin iframes need a permissions policy we cannot check here: let the browser decide.
  if (sender.frameId !== 0 && topOrigin(sender) !== url.origin) return { fallback: true };
  const algs = Array.isArray(o.pubKeyCredParams) ? o.pubKeyCredParams.map(p => p && p.alg).filter(Number.isInteger) : [];
  if (algs.length && !algs.includes(-7)) return { fallback: true };
  if (!isB64url(o.challenge) || !o.user || !isB64url(o.user.id, 128)) return { error: 'TypeError', message: 'Invalid options.' };
  const rpId = (o.rp && typeof o.rp.id === 'string' && o.rp.id) || url.hostname;
  const res = await hostCall('passkey.create', {
    origin: url.origin, rpId, rpName: (o.rp && o.rp.name) || rpId,
    userId: o.user.id, userName: o.user.name || '', userDisplayName: o.user.displayName || '',
    algorithms: algs.length ? algs : [-7],
    excludeCredentials: (o.excludeCredentials || []).map(c => c && c.id).filter(id => isB64url(id)),
  }, 200000);
  if (!res.ok) {
    if (res.code === 'InvalidStateError' || res.code === 'SecurityError' || res.code === 'TypeError') return { error: res.code, message: res.error || '' };
    return { fallback: true };
  }
  const clientDataJSON = JSON.stringify({ type: 'webauthn.create', challenge: o.challenge, origin: url.origin, crossOrigin: false });
  return {
    credential: {
      id: res.credentialId, rawId: res.credentialId, type: 'public-key', authenticatorAttachment: 'platform',
      response: {
        clientDataJSON: b64url(new TextEncoder().encode(clientDataJSON)),
        attestationObject: res.attestationObject, authenticatorData: res.authenticatorData,
        publicKey: res.publicKey, publicKeyAlgorithm: res.publicKeyAlgorithm, transports: res.transports || ['internal'],
      },
      clientExtensionResults: o.extensions && o.extensions.credProps ? { credProps: { rk: true } } : {},
    },
  };
}

async function passkeyGet(sender, o) {
  const url = senderURL(sender);
  if (!url || !o || typeof o !== 'object') return { fallback: true };
  if (url.protocol !== 'https:' && !isLoopback(url.hostname)) return { fallback: true };
  if (sender.frameId !== 0 && topOrigin(sender) !== url.origin) return { fallback: true };
  if (!isB64url(o.challenge)) return { error: 'TypeError', message: 'Invalid options.' };
  const rpId = (typeof o.rpId === 'string' && o.rpId) || url.hostname;
  const clientDataJSON = JSON.stringify({ type: 'webauthn.get', challenge: o.challenge, origin: url.origin, crossOrigin: false });
  const clientBytes = new TextEncoder().encode(clientDataJSON);
  const res = await hostCall('passkey.get', {
    origin: url.origin, rpId,
    allowCredentials: (o.allowCredentials || []).map(c => c && c.id).filter(id => isB64url(id)),
    clientDataHash: b64url(await sha256(clientBytes)),
    waitForUnlock: true,
  }, 200000);
  if (!res.ok) {
    if (res.code === 'SecurityError' || res.code === 'TypeError') return { error: res.code, message: res.error || '' };
    return { fallback: true };
  }
  if (!res.found) return { fallback: true };
  return {
    credential: {
      id: res.credentialId, rawId: res.credentialId, type: 'public-key', authenticatorAttachment: 'platform',
      response: { clientDataJSON: b64url(clientBytes), authenticatorData: res.authenticatorData, signature: res.signature, userHandle: res.userHandle || null },
      clientExtensionResults: {},
    },
  };
}

/* ---------- message router ---------- */

async function handle(msg, sender) {
  const type = msg && msg.type;
  if (typeof type !== 'string') return { ok: false, error: 'Bad message.' };

  if (type.startsWith('popup:')) {
    if (!fromPopup(sender)) return { ok: false, error: 'Not allowed.' };
    switch (type) {
      case 'popup:status': return hostCall('status');
      case 'popup:matches': return hostCall('matches', { url: String(msg.url || '') });
      case 'popup:search': return hostCall('search', { query: String(msg.query || ''), url: String(msg.url || '') });
      case 'popup:copy': return hostCall('copy', { itemId: String(msg.itemId || ''), field: String(msg.field || '') });
      case 'popup:open': return hostCall('open');
      case 'popup:unlock': return hostCall('unlock');
      case 'popup:lock': return hostCall('lock');
      case 'popup:hidden': try { return { ok: true, hidden: await isHidden(new URL(String(msg.url || ''))) }; } catch (_) { return { ok: true, hidden: false }; }
      case 'popup:unhide': try { await chrome.storage.local.remove('hidden:' + new URL(String(msg.url || '')).hostname); return { ok: true }; } catch (_) { return { ok: false }; }
      case 'popup:fill':
        // The content script in the tab's top frame asks for the values itself, with its own URL.
        try {
          return await chrome.tabs.sendMessage(Number(msg.tabId), { type: 'op:fillFromPopup', itemId: String(msg.itemId || '') }, { frameId: 0 });
        } catch (_) { return { ok: false, error: 'This page cannot be filled.' }; }
      default: return { ok: false, error: 'Unknown message.' };
    }
  }

  if (!sender.tab) return { ok: false, error: 'Not allowed.' };
  const tabId = sender.tab.id;
  const url = senderURL(sender);

  switch (type) {
    case 'op:matches':
      if (!url) return { ok: false, code: 'url', error: 'Unsupported page.' };
      return hostCall('matches', { url: url.href });
    case 'op:fill': {
      if (!url) return { ok: false, code: 'url', error: 'Unsupported page.' };
      const itemId = String(msg.itemId || '');
      const res = await hostCall('fill', { url: url.href, itemId, fields: Array.isArray(msg.fields) ? msg.fields.map(String) : undefined });
      if (res.ok) await setRecent(tabId, url, { itemId, title: String(msg.title || ''), username: res.username || '' });
      return res;
    }
    case 'op:recent':
      if (!url) return { ok: true, recent: null };
      return { ok: true, recent: await getRecent(tabId, url) };
    case 'op:wallet':
      if (!url) return { ok: false, code: 'url', error: 'Unsupported page.' };
      return hostCall('wallet', { url: url.href, topUrl: String(sender.tab.url || ''), kind: msg.kind === 'identity' ? 'identity' : 'card' });
    case 'op:fillWallet':
      if (!url) return { ok: false, code: 'url', error: 'Unsupported page.' };
      // The app checks both the frame and the tab's page (a card form in a payment iframe).
      return hostCall('fill.wallet', { url: url.href, topUrl: String(sender.tab.url || ''), itemId: String(msg.itemId || '') }, 200000);
    case 'op:hidden':
      return { ok: true, hidden: url ? await isHidden(url) : false };
    case 'op:hideSite':
      if (!url) return { ok: false };
      await chrome.storage.local.set({ ['hidden:' + url.hostname]: Date.now() });
      return { ok: true };
    case 'op:generate':
      return hostCall('generate', {});
    case 'op:unlock':
      return hostCall('unlock');
    case 'op:capture': {
      if (!url || typeof msg.password !== 'string' || !msg.password) return { ok: false };
      const username = typeof msg.username === 'string' ? msg.username.slice(0, 512) : '';
      const password = msg.password.slice(0, 4096);
      const check = await hostCall('save.check', { url: url.href, username, password });
      if (!check.ok || !check.action || check.action === 'none') return { ok: true, prompt: null };
      const data = { at: Date.now(), action: check.action, itemId: check.itemId || null, title: check.title || '', url: url.href, username, password };
      await setPendingSave(tabId, data);
      const view = promptView(data);
      try { await chrome.tabs.sendMessage(tabId, { type: 'op:showSave', prompt: view }, { frameId: 0 }); } catch (_) {}
      return { ok: true };
    }
    case 'op:pendingSave': {
      if (sender.frameId !== 0) return { ok: true, prompt: null };
      const data = await getPendingSave(tabId);
      return { ok: true, prompt: data ? promptView(data) : null };
    }
    case 'op:saveConfirm': {
      if (sender.frameId !== 0) return { ok: false };
      const data = await getPendingSave(tabId);
      if (!data) return { ok: false, error: 'Nothing to save.' };
      await clearPendingSave(tabId);
      return hostCall('save', { url: data.url, username: data.username, password: data.password, itemId: data.itemId || undefined });
    }
    case 'op:saveDismiss':
      if (sender.frameId === 0) await clearPendingSave(tabId);
      return { ok: true };
    case 'op:passkeyCreate':
    case 'op:passkeyGet': {
      if (passkeyBusy.has(tabId)) return { error: 'NotAllowedError', message: 'Another passkey request is open.' };
      passkeyBusy.add(tabId);
      try {
        return type === 'op:passkeyCreate' ? await passkeyCreate(sender, msg.options) : await passkeyGet(sender, msg.options);
      } finally { passkeyBusy.delete(tabId); }
    }
    default:
      return { ok: false, error: 'Unknown message.' };
  }
}

chrome.runtime.onMessage.addListener((msg, sender, sendResponse) => {
  handle(msg, sender).then(sendResponse, err => sendResponse({ ok: false, error: String(err && err.message || err) }));
  return true;
});
