'use strict';

/* =========================================================================
   OpenPassword web client
   Uses the original OpenCode Console stylesheet, markup patterns and icon
   sprite for a 1:1 visual match. All vault logic lives in the Swift bridge.
   Secret values never sit in the snapshot: they are fetched per field on demand.
   ========================================================================= */

const VB = window.__OV_VIEWBOXES || {};

const TYPES = {
  login:      { title: 'Login',       plural: 'Logins',     symbol: 'globe',            tint: '#a2bcff' },
  password:   { title: 'Password',    plural: 'Passwords',  symbol: 'lock',             tint: '#f2cf76' },
  apiKey:     { title: 'API key',     plural: 'API keys',   symbol: 'providers',        tint: '#6bd586' },
  secureNote: { title: 'Secure note', plural: 'Notes',      symbol: 'file-document',    tint: '#c4a7ff' },
  creditCard: { title: 'Credit card', plural: 'Cards',      symbol: 'ov-icon-card',     tint: '#f17471' },
  identity:   { title: 'Identity',    plural: 'Identities', symbol: 'ov-icon-identity', tint: '#6bd5c8' },
  sshKey:     { title: 'SSH key',     plural: 'SSH keys',   symbol: 'code',             tint: '#49c970' },
  wifi:       { title: 'Wi-Fi',       plural: 'Wi-Fi networks', symbol: 'waveform',     tint: '#7fd4f5' },
  bankAccount:{ title: 'Bank account', plural: 'Bank accounts', symbol: 'ov-icon-vault', tint: '#e8b86b' },
  softwareLicense: { title: 'Software license', plural: 'Software licenses', symbol: 'puzzle', tint: '#a2bcff' },
  server:     { title: 'Server',      plural: 'Servers',    symbol: 'server',           tint: '#8fa3b8' },
  database:   { title: 'Database',    plural: 'Databases',  symbol: 'cube',             tint: '#6bd5c8' },
  document:   { title: 'Document',    plural: 'Documents',  symbol: 'open-file',        tint: '#d6d6d6' }
};

/* Type-specific fields stored in item.extra. Same schema as ItemType.extraFields in Models.swift. */
const TYPE_EXTRA = {
  wifi: [{ key: 'ssid', label: 'Network name' }, { key: 'security', label: 'Security', placeholder: 'WPA3' }],
  bankAccount: [{ key: 'bankName', label: 'Bank' }, { key: 'accountHolder', label: 'Account holder' }, { key: 'iban', label: 'IBAN', secret: true, mono: true }, { key: 'bic', label: 'BIC / SWIFT', mono: true }, { key: 'pin', label: 'PIN', secret: true, mono: true }],
  softwareLicense: [{ key: 'product', label: 'Product' }, { key: 'licenseKey', label: 'License key', secret: true, mono: true }, { key: 'licensedTo', label: 'Licensed to' }, { key: 'licenseEmail', label: 'Registered email' }, { key: 'productVersion', label: 'Version' }],
  server: [{ key: 'hostname', label: 'Hostname', mono: true, placeholder: 'server.example.com' }, { key: 'port', label: 'Port', mono: true, placeholder: '22' }],
  database: [{ key: 'dbType', label: 'Type', placeholder: 'PostgreSQL' }, { key: 'hostname', label: 'Hostname', mono: true }, { key: 'port', label: 'Port', mono: true, placeholder: '5432' }, { key: 'dbName', label: 'Database', mono: true }]
};
/* Types whose main secret is item.password. */
const PASSWORD_TYPES = ['login', 'password', 'wifi', 'server', 'database'];

const WATCH = {
  weak:       { title: 'Weak',           sidebar: 'Weak',          symbol: 'warning', tint: '#f17471', desc: 'Passwords that are easy to guess.' },
  reused:     { title: 'Reused',         sidebar: 'Reused',        symbol: 'reset',   tint: '#f2cf76', desc: 'The same password is used on more than one item.' },
  old:        { title: 'Password age',   sidebar: 'Password age',  symbol: 'clock',   tint: '#a2bcff', desc: 'Passwords that have not changed for more than a year.' },
  missing2FA: { title: '2FA coverage',   sidebar: '2FA coverage',  symbol: 'lock',    tint: '#c4a7ff', desc: 'Sites that offer one-time codes, but you have not set one up. Source: 2fa.directory.' },
  breached:   { title: 'Data breaches',  sidebar: 'Data breaches', symbol: 'ov-icon-shield', tint: '#f17471', desc: 'Passwords found in known breaches. Checked privately with Have I Been Pwned.' },
  unsecured:  { title: 'Unsecured sites', sidebar: 'Unsecured sites', symbol: 'outline-hexagonal-warning', tint: '#f2cf76', desc: 'Logins that use an unencrypted http:// website.' }
};

const MEMBER_ROLE = { owner: 'Owner', admin: 'Admin', member: 'Member', viewer: 'Viewer' };
const VAULT_ROLE = { viewer: 'View only', editor: 'Edit items', manager: 'Manage vault' };

const AUDIT = {
  unlock:               { symbol: 'lock',           tint: '#6bd586' },
  lock:                 { symbol: 'lock',           tint: '#f17471' },
  itemCreated:          { symbol: 'plus',           tint: '#6bd586' },
  itemUpdated:          { symbol: 'pencil-line',    tint: '#a2bcff' },
  itemDeleted:          { symbol: 'trash',          tint: '#f17471' },
  itemRestored:         { symbol: 'reset',          tint: '#6bd586' },
  itemPurged:           { symbol: 'trash',          tint: '#f17471' },
  secretCopied:         { symbol: 'copy',           tint: '#f2cf76' },
  agentAccess:          { symbol: 'mcp',            tint: '#a2bcff' },
  agentTokenCreated:    { symbol: 'lock',           tint: '#6bd586' },
  agentTokenRevoked:    { symbol: 'lock',           tint: '#f17471' },
  memberAdded:          { symbol: 'outline-globe-plus', tint: '#f2cf76' },
  memberUpdated:        { symbol: 'edit',           tint: '#f2cf76' },
  memberRemoved:        { symbol: 'minus',          tint: '#f17471' },
  shareChanged:         { symbol: 'share',          tint: '#f2cf76' },
  settingsChanged:      { symbol: 'sliders',        tint: '#aeaeae' },
  masterPasswordChanged:{ symbol: 'lock',           tint: '#6bd586' },
  export:               { symbol: 'download',       tint: '#aeaeae' },
  failedUnlock:         { symbol: 'warning',        tint: '#f17471' },
  secretRevealed:       { symbol: 'eye',            tint: '#f2cf76' },
  agentDenied:          { symbol: 'warning',        tint: '#f17471' },
  agentLease:           { symbol: 'clock',          tint: '#a2bcff' },
  agentLeaseUsed:       { symbol: 'refresh',        tint: '#a2bcff' },
  agentLeaseEnded:      { symbol: 'clock',          tint: '#6bd586' },
  agentCreate:          { symbol: 'plus',           tint: '#96e3a6' },
  agentUpdate:          { symbol: 'pencil-line',    tint: '#a2bcff' },
  agentRotate:          { symbol: 'refresh',        tint: '#96e3a6' },
  agentTrash:           { symbol: 'trash',          tint: '#f17471' },
  agentRuleBlocked:     { symbol: 'warning',        tint: '#f17471' },
  ruleChanged:          { symbol: 'ov-icon-shield', tint: '#c4a7ff' },
  importItems:          { symbol: 'download',       tint: '#aeaeae' },
  breachCheck:          { symbol: 'ov-icon-shield', tint: '#96e3a6' },
  biometricChanged:     { symbol: 'lock',           tint: '#6bd586' },
  browserFill:          { symbol: 'globe',          tint: '#a2bcff' },
  browserSave:          { symbol: 'download',       tint: '#96e3a6' },
  passkeyCreated:       { symbol: 'lock',           tint: '#96e3a6' },
  passkeyUsed:          { symbol: 'lock',           tint: '#a2bcff' }
};

const TOKEN_TEMPLATES = {
  metadata:     { label: 'Metadata only',          desc: 'Search titles and types. No secret access.', tone: 'neutral' },
  useOnly:      { label: 'Use-only (recommended)', desc: 'Use approved secrets through leases. Never sees values.', tone: 'green' },
  createRotate: { label: 'Create and rotate',       desc: 'Use-only, plus create, update, rotate and trash with approval.', tone: 'blue' },
  full:         { label: 'Full access',             desc: 'Everything, plus reveal secrets after Touch ID or password confirmation.', tone: 'red' }
};

const RULE_ACTIONS = [
  ['metadata', 'View metadata'], ['search', 'Search items'], ['use', 'Use secrets'], ['reveal', 'Reveal secrets'],
  ['create', 'Create items'], ['update', 'Update items'], ['rotate', 'Rotate secrets'], ['trash', 'Move to Trash']
];
const RULE_EFFECTS = { allow: { label: 'Allow', hint: "Keep the token's normal permissions." }, ask: { label: 'Ask', hint: 'Require approval in the app for every matching action.' }, deny: { label: 'Deny', hint: 'Block matching actions immediately.' } };

const S = {
  snap: null,
  page: 'home',
  mode: 'all',
  watchFilter: null,
  settingsTab: 'workspace',
  auditFilter: 'all',
  selectedItemId: null,
  itemQuery: '',
  vaultFilter: null,
  folderFilter: null,
  revealed: new Set(),
  revealedValues: {},
  setupDemo: false,
  setupSecretKey: null,
  recovery: null,
  ruleDraft: null,
  importPreview: null,
  importBusy: false,
  activityFilter: 'all',
  breachBusy: false,
  // Groups stay closed unless the user opens them; the group of the open page is always open.
  expanded: { watch: false, api: false, settings: false },
  sidebarHidden: false,
  commandOpen: false,
  commandQuery: '',
  commandActive: 0,
  agentPrompt: null,
  menus: { account: false },
  modal: null,
  editor: null,
  shareVaultId: null,
  tokenDraft: null,
  tokenCreated: null,
  confirm: null,
  lastRenderPage: null,
  editorError: null,
  gen: {
    mode: 'random', length: 20, numbers: true, symbols: true, avoidAmbiguous: false,
    words: 4, separator: 'hyphen', capitalize: false, fullWords: true,
    pinLength: 6, rulesLength: 20, upper: true, lower: true, digits: true, rulesSymbols: true,
    value: '', result: null, loading: false
  }
};

/* ---------- Small utilities ---------- */

function esc(v) {
  return String(v == null ? '' : v).replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
}
function icon(name, size = 16, cls = '') {
  const id = name.indexOf('ov-icon-') === 0 ? name : 'opencode-v2-icon-' + name;
  const vb = VB[id] || '0 0 16 16';
  return `<svg class="ov-ic ${cls}" width="${size}" height="${size}" viewBox="${vb}" fill="none" aria-hidden="true" focusable="false"><use href="#${id}"></use></svg>`;
}
function typeIcon(type, sizeClass = '') {
  const meta = TYPES[type] || TYPES.login;
  const px = sizeClass === 'ov-type-icon-lg' ? 20 : sizeClass === 'ov-type-icon-sm' ? 12 : 14;
  return `<span class="ov-type-icon ${sizeClass}" style="--tint:${meta.tint}">${icon(meta.symbol, px)}</span>`;
}
function badge(text, kind = '') {
  return `<span class="ov-badge ${kind ? 'ov-badge-' + kind : ''}">${esc(text)}</span>`;
}
function tag(text) { return `<span class="ov-tag">${esc(text)}</span>`; }
function cssHex(value) { return '#' + String(value || 'aeaeae').replace(/^#/, ''); }
function avatar(initials, color, size = 24) {
  return `<span class="ov-avatar" style="--size:${size}px;--color:${cssHex(color)}">${esc(initials)}</span>`;
}
/* "Update now" badge (Telegram / WhatsApp style): Sparkle downloads the update in the
   background; one click installs it and relaunches. */
function updateBadgeHTML() {
  const u = S.snap && S.snap.update;
  if (!u || !u.version) return '';
  return `<span class="ov-update-badge">${btn(u.ready ? 'Update now' : 'Update available', { action: 'update-now', variant: 'submit', size: 'small', icon: 'download', data: { funnel: 'header:update-now' } })}</span>`;
}
/* A shortcut chip. Shown on the control it triggers, so the shortcut is learned by using the app. */
/* Loading placeholder: a shimmer bar the size of the value it stands for. */
function skelHTML(width = 120, height = 12) {
  return `<span class="ov-skel" data-loading aria-label="Loading" style="width:${Number(width) || 120}px;height:${Number(height) || 12}px"></span>`;
}
function kbdAria(keys) {
  return String(keys).replace('⌘', 'Meta+').replace('⇧', 'Shift+').replace('⌥', 'Alt+').replace('⏎', 'Enter');
}
function kbdHTML(keys) {
  return `<kbd class="ov-kbd-hint" aria-hidden="true">${esc(keys)}</kbd>`;
}
function btn(label, opts = {}) {
  const clsString = String(opts.cls || '');
  const variant = opts.variant || (clsString.includes('ov-submit') ? 'submit' : 'neutral');
  const size = opts.size || 'normal';
  let dataAttrs = '';
  if (opts.action) dataAttrs += ` data-action="${esc(opts.action)}"`;
  if (opts.data) {
    for (const [k, v] of Object.entries(opts.data)) {
      if (v === null || v === undefined) continue;
      dataAttrs += ` data-${esc(k)}="${esc(v)}"`;
    }
  }
  const left = opts.icon ? icon(opts.icon, 14) : '';
  const right = (opts.rightIcon ? icon(opts.rightIcon, 14) : '') + (opts.kbd ? kbdHTML(opts.kbd) : '');
  const cls = ['inactive', opts.cls || ''].filter(Boolean).join(' ');
  return `<button type="button" class="${cls}" data-component="button-v2" data-size="${size}" data-variant="${variant}"${dataAttrs}${opts.kbd ? ` aria-keyshortcuts="${esc(kbdAria(opts.kbd))}"` : ''}${opts.disabled ? ' disabled' : ''}><span class="pointer-events-none select-none inline-grid items-center justify-items-center"><span class="pointer-events-none select-none col-start-1 row-start-1 inline-flex items-center justify-center gap-1.5" data-slot="button-content">${left}<span>${esc(label)}</span>${right}</span></span></button>`;
}
function detailBtn(label, data, opts = {}) {
  const attrs = Object.entries(data || {}).map(([k, v]) => ` data-${esc(k)}="${esc(v)}"`).join('');
  return `<button type="button" class="activity-detail-button inactive ${opts.cls || ''}" data-component="button-v2" data-size="normal" data-variant="${opts.variant || 'neutral'}" data-action="${esc(opts.action || 'nav')}"${attrs}><span>${esc(label)}</span>${icon('chevron-right', 16, 'activity-detail-chevron')}</button>`;
}
function iconBtn(iconName, action, data = {}, opts = {}) {
  const attrs = Object.entries(data || {}).map(([k, v]) => ` data-${esc(k)}="${esc(v)}"`).join('');
  return `<button type="button" class="ov-iconbtn ${opts.cls || ''}" data-action="${esc(action)}"${attrs} title="${esc(opts.title || '')}" aria-label="${esc(opts.title || '')}">${icon(iconName, opts.size || 14)}</button>`;
}

/* ---------- Bridge ---------- */

let bridgeSeq = 0;
const bridgePending = new Map();

function call(action, payload = {}) {
  return new Promise(resolve => {
    const id = ++bridgeSeq;
    bridgePending.set(id, resolve);
    try {
      window.webkit.messageHandlers.openpassword.postMessage({ id, action, payload });
    } catch (err) {
      bridgePending.delete(id);
      resolve({ ok: false, error: 'The native bridge is not available.' });
    }
  });
}
/* ---------- Usage events ----------
   Modelled on the OpenCode Console funnels (data-funnel="area:action"). Every action,
   page view and shortcut is sent in batches to a local log (events.jsonl). Names only:
   never values, titles or search text. Nothing leaves the Mac. */
const TRACK_NAME = /^[a-z0-9][a-z0-9:_.-]{0,63}$/;
const trackQueue = [];
let trackTimer = null;
function pageKey() {
  if (S.page === 'settings') return 'settings-' + (S.settingsTab || 'workspace');
  return String(S.page || 'none');
}
function track(name, page) {
  if (S.snap && S.snap.usageEventsEnabled === false) return;
  const clean = String(name || '').toLowerCase();
  if (!TRACK_NAME.test(clean)) return;
  trackQueue.push({ name: clean, page: page || pageKey() });
  if (trackQueue.length >= 20) flushTrack();
  else if (!trackTimer) trackTimer = setTimeout(flushTrack, 1500);
}
function flushTrack() {
  clearTimeout(trackTimer); trackTimer = null;
  if (!trackQueue.length) return;
  call('trackEvents', { events: trackQueue.splice(0) });
}
window.addEventListener('pagehide', flushTrack);
function trackAction(el, action) {
  const funnel = el && el.dataset ? el.dataset.funnel : '';
  if (funnel) { track(funnel); return; }
  if (action === 'toggle-dd') {
    const dd = el.closest('.ov-dd');
    track(pageKey() + ':open-' + ((dd && dd.dataset.dd) || 'menu'));
    return;
  }
  track(pageKey() + ':' + action);
}

/* Every snapshot the page receives goes through here, from a push or from a reply, so a
   lock is applied even when the caller of a bridge action ignores the reply's snapshot. */
function applySnapshot(snapshot) {
  const wasUnlocked = S.snap && S.snap.phase === 'unlocked';
  S.snap = snapshot;
  if (snapshot.phase !== 'unlocked') {
    S.modal = null; S.editor = null; S.commandOpen = false; S.editorError = null; S.agentPrompt = null;
    S.revealed = new Set(); S.revealedValues = {}; S.genRevealed = {}; S.recovery = null; S.recoveryCode = null; S.recoverMode = false; S.recoveryFormOpen = null; S.share = null; S.shareImport = null; S.travel = null; S.ruleDraft = null; S.importPreview = null; S.importBusy = false;
  }
  return wasUnlocked && snapshot.phase !== 'unlocked';
}
window.__ovResponse = function (id, data) {
  const lockedNow = data && data.snapshot ? applySnapshot(data.snapshot) : false;
  if (lockedNow) render();
  const resolve = bridgePending.get(id);
  if (!resolve) return;
  bridgePending.delete(id);
  resolve(data || { ok: false, error: 'Empty response' });
};
window.__ovPush = function (snapshot) {
  if (!snapshot) return;
  applySnapshot(snapshot);
  render();
};
window.__ovAgentRequest = function (prompt) {
  if (!prompt) return;
  S.agentPrompt = prompt;
  S.agentPromptError = '';
  render();
};
window.__ovAgentDismiss = function (id) {
  if (S.agentPrompt && S.agentPrompt.id === id) {
    S.agentPrompt = null;
    S.agentPromptError = '';
    render();
  }
};

function st() { return S.snap && S.snap.state ? S.snap.state : null; }
function phase() { return S.snap ? S.snap.phase : 'setup'; }
function settings() { return st() ? st().settings : { autoLockMinutes: 15, clipboardClearSeconds: 30, agentEnabled: false, agentPort: 47820, keepInMenuBar: true }; }
function members() { return st() ? st().members : []; }
function vaults() { return st() ? st().vaults : []; }
function folders() { return st() ? st().folders : []; }
function tokens() { return st() ? st().agentTokens : []; }
function auditEvents() { return st() ? st().auditEvents.slice().sort((a, b) => b.date - a.date) : []; }
function activeItems() { return memo('active', () => (st() ? st().items.filter(i => i.deletedAt == null) : [])); }
function trashedItems() { return st() ? st().items.filter(i => i.deletedAt != null).sort((a, b) => (b.deletedAt || 0) - (a.deletedAt || 0)) : []; }
function curUser() { const s = st(); return s ? s.members.find(m => m.id === s.currentUserID) || null : null; }
function memberById(id) { return members().find(m => m.id === id) || null; }
function vaultById(id) { return vaults().find(v => v.id === id) || null; }
function vaultName(id) { const v = vaultById(id); return v ? v.name : 'No vault'; }
function vaultTint(id) { const v = vaultById(id); return v ? v.tintHex : 'aeaeae'; }
function vaultSymbol(id) { const v = vaultById(id); return v ? v.symbol : 'folder'; }
function folderById(id) { return folders().find(f => f.id === id) || null; }
function folderName(id) { const f = folderById(id); return f ? f.name : ''; }
function itemById(id) { return st() ? st().items.find(i => i.id === id) || null : null; }
function health() {
  const base = { weak: [], reused: [], old: [], missing2FA: [], breached: [], unsecured: [], totalSecrets: 0, totalLogins: 0, score: 100 };
  return S.snap && S.snap.health ? Object.assign(base, S.snap.health) : base;
}
// Items with a problem that lowers the score. Missing 2FA is a suggestion, not counted here.
const SCORE_KEYS = ['breached', 'weak', 'reused', 'unsecured', 'old'];
function totalIssues() {
  const h = health();
  const ids = new Set();
  SCORE_KEYS.forEach(key => (h[key] || []).forEach(id => ids.add(id)));
  return ids.size;
}
/* One collator for every name sort: localeCompare with options builds a new one per call. */
const NAME_COLLATOR = new Intl.Collator('en', { sensitivity: 'base' });
/* Per-snapshot memo: several parts of one render ask for the same derived list. */
const MEMO = { snap: null, values: new Map() };
function memo(key, compute) {
  if (MEMO.snap !== S.snap) { MEMO.snap = S.snap; MEMO.values.clear(); }
  if (!MEMO.values.has(key)) MEMO.values.set(key, compute());
  return MEMO.values.get(key);
}
function maskedLen(length) { return '•'.repeat(Math.min(Math.max(Number(length) || 8, 8), 16)); }
function initialOf(name) { return (name || '?').trim().slice(0, 1).toUpperCase() || '?'; }
function initialsOf(name) {
  const parts = String(name || '').trim().split(/\s+/).slice(0, 2);
  return parts.map(p => p.slice(0, 1).toUpperCase()).join('') || '?';
}
function plural(n, one, many) { return `${n} ${n === 1 ? one : (many || one + 's')}`; }

function rel(ms) {
  if (!ms) return '—';
  const s = (Date.now() - ms) / 1000;
  if (s < 0) {
    const f = -s;
    if (f < 60) return 'in under a minute';
    if (f < 3600) return 'in ' + Math.round(f / 60) + 'm';
    if (f < 86400) return 'in ' + Math.round(f / 3600) + 'h';
    return 'on ' + shortDate(ms);
  }
  if (s < 45) return 'just now';
  if (s < 3600) return Math.max(1, Math.floor(s / 60)) + 'm ago';
  if (s < 86400) return Math.floor(s / 3600) + 'h ago';
  if (s < 7 * 86400) return Math.floor(s / 86400) + 'd ago';
  return shortDate(ms);
}
function shortDate(ms) {
  if (!ms) return '—';
  return new Date(ms).toLocaleDateString('en-US', { month: 'short', day: 'numeric' });
}
function longDate(ms) {
  if (!ms) return '—';
  return new Date(ms).toLocaleDateString('en-US', { month: 'short', day: 'numeric', year: 'numeric' });
}
function absTime(ms) {
  if (!ms) return '—';
  const d = new Date(ms);
  return longDate(ms) + ' at ' + d.toLocaleTimeString('en-US', { hour: '2-digit', minute: '2-digit', hour12: false });
}
function dayLabel(ms) {
  const d = new Date(ms);
  const today = new Date();
  const same = x => x.getFullYear() === d.getFullYear() && x.getMonth() === d.getMonth() && x.getDate() === d.getDate();
  if (same(today)) return 'Today';
  const y = new Date(today.getTime() - 86400000);
  if (same(y)) return 'Yesterday';
  return longDate(ms);
}

/* ---------- Toast ---------- */
let toastTimer = null;
/* The toast lives outside #app, so render() never destroys it mid-animation.
   A repeat while visible updates the text and gives a small pulse instead of restarting. */
function toastHost() {
  let el = document.getElementById('ov-toast');
  if (!el || el.closest('#app')) {
    if (el) el.remove();
    el = document.createElement('div');
    el.id = 'ov-toast';
    el.className = 'ov-toast';
    el.setAttribute('role', 'status');
    el.setAttribute('aria-live', 'polite');
    document.body.appendChild(el);
  }
  return el;
}
function toast(text, symbol = 'check') {
  const el = toastHost();
  const visible = el.classList.contains('show');
  el.innerHTML = icon(symbol, 14) + `<span>${esc(text)}</span>`;
  if (visible) {
    el.classList.remove('pulse'); void el.offsetWidth; el.classList.add('pulse');
  } else {
    el.classList.add('show');
  }
  clearTimeout(toastTimer);
  toastTimer = setTimeout(() => el.classList.remove('show', 'pulse'), 2200);
}

/* In-place copy feedback: the pressed button's icon turns into a check for a moment.
   Survives a render() because the key is re-applied after every render. */
let copiedKey = null, copiedTimer = 0, lastCopyEl = null;
function copyKeyOf(el) { return el ? [el.dataset.action, el.dataset.id || '', el.dataset.key || ''].join('|') : null; }
function markCopied(el) {
  copiedKey = copyKeyOf(el);
  clearTimeout(copiedTimer);
  applyCopied(true);
  copiedTimer = setTimeout(() => { const prev = copiedKey; copiedKey = null; applyCopied(false, prev); }, 1400);
}
function applyCopied(fresh, releaseKey) {
  document.querySelectorAll('[data-action^="copy"]').forEach(btn => {
    const key = copyKeyOf(btn);
    if (copiedKey && key === copiedKey) {
      if (!btn.querySelector('.ov-copy-check')) btn.insertAdjacentHTML('beforeend', `<span class="ov-copy-check" aria-hidden="true">${icon('check', 14)}</span>`);
      if (fresh) void btn.offsetWidth; // start the transition from the resting state
      btn.classList.add('ov-copied');
      if (!fresh) btn.classList.add('ov-copied-static');
    } else if (releaseKey && key === releaseKey) {
      btn.classList.remove('ov-copied', 'ov-copied-static');
    }
  });
}

/* ---------- Auth screens ---------- */

function strengthInfo(pw) {
  const lower = (pw || '').toLowerCase();
  const common = ['password', 'passw0rd', '123456', '12345678', '123456789', 'qwerty', 'letmein', 'welcome', 'admin', 'iloveyou', 'sunshine', 'monkey', 'dragon', 'abc123', 'football', 'baseball', 'master', 'login', 'secret', 'test', 'demo'];
  if (!pw) return { level: 0, label: 'Strength', hex: '#5c5c5c' };
  if (common.some(c => lower === c || lower.indexOf(c) === 0)) return { level: 1, label: 'Weak', hex: '#f17471' };
  if (pw.length < 8) return { level: 1, label: 'Weak', hex: '#f17471' };
  let pool = 0;
  if (/[a-z]/.test(pw)) pool += 26;
  if (/[A-Z]/.test(pw)) pool += 26;
  if (/[0-9]/.test(pw)) pool += 10;
  if (/[^A-Za-z0-9]/.test(pw)) pool += 32;
  if (/[^\x00-\x7F]/.test(pw)) pool += 40;
  const bits = pw.length * Math.log2(Math.max(pool, 26));
  if (bits < 40) return { level: 1, label: 'Weak', hex: '#f17471' };
  if (bits < 60) return { level: 2, label: 'Fair', hex: '#f2cf76' };
  if (bits < 80) return { level: 3, label: 'Good', hex: '#96e3a6' };
  return { level: 4, label: 'Strong', hex: '#6bd586' };
}
function strengthBars(level, hex, label) {
  let bars = '';
  for (let i = 0; i < 4; i++) bars += `<i class="${i < level ? 'on' : ''}" style="background-color:${i < level ? hex : ''}"></i>`;
  return `<div class="ov-bar" style="--tint:${hex}">${bars}</div><span class="ov-strength-label" style="color:${hex}">${esc(label)}</span>`;
}

function authCardHTML() {
  const isSetup = phase() === 'setup';
  const path = S.snap && S.snap.vaultPath ? S.snap.vaultPath : '';
  if (isSetup) {
    return `<div class="ov-auth">
      <div class="ov-auth-glow"></div>${updateBadgeHTML() ? `<div class="ov-auth-update">${updateBadgeHTML()}</div>` : ""}
      <div class="ov-auth-card">
        <div class="ov-brand">${icon('lock', 22)}</div>
        <h1>Create your vault</h1>
        <p class="ov-auth-sub">Your master password encrypts every vault on this Mac. OpenPassword also creates a Secret Key that stays in your Keychain. Both are needed to unlock.</p>
        <div class="ov-auth-form">
          <div class="ov-field">
            <label for="ov-setup-password">Master password</label>
            <span class="ov-input-wrap ov-has-trail">${icon('lock', 14)}<input id="ov-setup-password" class="ov-input ov-input-lg" type="password" placeholder="At least 10 characters" autocomplete="new-password" spellcheck="false">${eyeButton('ov-setup-password')}</span>
          </div>
          <div class="ov-field">
            <label for="ov-setup-confirm">Confirm password</label>
            <span class="ov-input-wrap">${icon('shield', 14)}<input id="ov-setup-confirm" class="ov-input ov-input-lg" type="password" placeholder="Repeat the master password" autocomplete="new-password" spellcheck="false"></span>
          </div>
          <div class="ov-strength" id="ov-setup-strength">${strengthBars(0, '#5c5c5c', 'Strength')}</div>
          <div class="ov-inset" style="padding:10px 12px">${switchRowHTML({ title: 'Load sample items', subtitle: 'Adds demo logins, API keys and a sample team. No agent tokens are created.', action: 'toggle-setup-demo', data: {}, on: !!S.setupDemo })}</div>
          <div id="ov-auth-error" class="ov-input-error" style="display:none;margin-top:0"></div>
          <button type="button" id="ov-setup-btn" class="inactive ov-submit ov-btn-block" data-component="button-v2" data-size="large" data-variant="submit" data-action="do-setup" disabled><span class="pointer-events-none select-none inline-grid items-center justify-items-center"><span class="pointer-events-none select-none col-start-1 row-start-1 inline-flex items-center justify-center gap-1.5" data-slot="button-content"><span>Create encrypted vault</span></span></span></button>
        </div>
        <div class="ov-auth-note">Stored locally at ${esc(path)}</div>
        <div class="ov-auth-foot">${icon('lock', 11)}<span>AES-256-GCM · PBKDF2-HMAC-SHA256 600,000 · Secret Key (2SKD)</span></div>
      </div>
    </div>`;
  }
  if (S.recoverMode && typeof recoveryAuthHTML === 'function') return recoveryAuthHTML();
  const needsSecret = !!(S.snap && S.snap.needsSecretKey);
  const bio = !!(S.snap && S.snap.biometricAvailable);
  const retained = S.snap && S.snap.retainedLeaseCount ? S.snap.retainedLeaseCount : 0;
  const retainedList = S.snap && Array.isArray(S.snap.retainedLeases) ? S.snap.retainedLeases : [];
  return `<div class="ov-auth">
    <div class="ov-auth-glow"></div>${updateBadgeHTML() ? `<div class="ov-auth-update">${updateBadgeHTML()}</div>` : ""}
    <div class="ov-auth-card">
      <div class="ov-brand ov-brand-logo">${typeof logoMark === 'function' ? logoMark(26) : icon('lock', 22)}</div>
      <h1>Unlock OpenPassword</h1>
      <p class="ov-auth-sub">${needsSecret ? 'Enter your master password and your Secret Key from the Emergency Kit.' : 'Enter your master password to decrypt the local vault. The Secret Key is read from your Keychain.'}</p>
      ${retained ? `<div class="ov-inset" style="margin-bottom:12px;padding:10px 12px;text-align:left"><div class="ov-inline" style="gap:8px;align-items:flex-start">${icon('clock', 14, 'ov-faint')}<span class="ov-muted" style="font-size:12px;line-height:18px;flex:1"><strong>${retained} agent session${retained === 1 ? '' : 's'} still running.</strong> ${esc(retainedList.map(x => x.tokenName + ': ' + (x.itemTitles || []).join(', ')).join(' · '))}</span></div><div class="ov-inline" style="margin-top:8px"><span class="ov-spacer"></span>${btn('End all agent sessions', { icon: 'lock', action: 'panic-lock', size: 'small', variant: 'danger' })}</div></div>` : ''}
      <div class="ov-auth-form">
        <span class="ov-input-wrap ov-has-trail">${icon('lock', 14)}<input id="ov-unlock-password" class="ov-input ov-input-lg" type="password" placeholder="Master password" autocomplete="current-password" spellcheck="false" autofocus>${eyeButton('ov-unlock-password')}</span>
        ${needsSecret ? `<span class="ov-input-wrap">${icon('lock', 14)}<input id="ov-unlock-secret" class="ov-input ov-input-lg ov-mono" type="text" placeholder="OP-XXXXX-XXXXX-XXXXX-XXXXX-XXXXXX" autocomplete="off" spellcheck="false"></span>` : ''}
        <div id="ov-auth-error" class="ov-input-error" style="display:none;margin-top:0"></div>
        <button type="button" id="ov-unlock-btn" class="inactive ov-submit ov-btn-block" data-component="button-v2" data-size="large" data-variant="submit" data-action="do-unlock"><span class="pointer-events-none select-none inline-grid items-center justify-items-center"><span class="pointer-events-none select-none col-start-1 row-start-1 inline-flex items-center justify-center gap-1.5" data-slot="button-content"><span>Unlock vault</span></span></span></button>
        ${bio ? `<div class="ov-inline" style="gap:10px;justify-content:center"><span class="ov-faint" style="font-size:11px">or</span><button type="button" class="ov-btn-icongap" data-component="button-v2" data-size="normal" data-variant="neutral" data-action="do-unlock-biometric"><span class="pointer-events-none select-none inline-grid items-center justify-items-center"><span class="pointer-events-none select-none col-start-1 row-start-1 inline-flex items-center justify-center gap-1.5" data-slot="button-content">${icon('lock', 14)}<span>${S.snap && S.snap.touchIDHardware ? 'Unlock with Touch ID' : 'Unlock with Mac password'}</span></span></span></button></div>` : ''}
        ${typeof recoveryLinkHTML === 'function' ? recoveryLinkHTML() : ''}
      </div>
      <div class="ov-auth-foot">${icon('lock', 11)}<span>AES-256-GCM · PBKDF2-HMAC-SHA256 600,000 · Secret Key (2SKD)</span></div>
    </div>
  </div>`;
}
function eyeButton(targetId) {
  return `<button type="button" class="ov-iconbtn ov-input-trail" data-action="toggle-vis" data-target="${targetId}" title="Show password" aria-label="Show password">${icon('eye', 14)}</button>`;
}

function renderAuth() {
  document.getElementById('app').innerHTML = authCardHTML();
  const el = document.getElementById('ov-unlock-password') || document.getElementById('ov-setup-password');
  if (el) setTimeout(() => el.focus(), 40);
  updateSetupStrength();
}

function setAuthError(msg) {
  const el = document.getElementById('ov-auth-error');
  if (!el) return;
  el.textContent = msg || '';
  el.style.display = msg ? 'block' : 'none';
}

function updateSetupStrength() {
  const input = document.getElementById('ov-setup-password');
  const confirm = document.getElementById('ov-setup-confirm');
  const btnEl = document.getElementById('ov-setup-btn');
  const box = document.getElementById('ov-setup-strength');
  if (!input) return;
  const pw = input.value || '';
  const info = strengthInfo(pw);
  if (box) box.innerHTML = strengthBars(info.level, info.hex, info.label);
  if (btnEl) btnEl.disabled = !(pw.length >= 10 && info.level >= 2 && pw === (confirm ? confirm.value : ''));
}
function updateAuthInputs() {
  updateSetupStrength();
  setAuthError('');
}

async function doSetup() {
  const pw = document.getElementById('ov-setup-password').value;
  const confirm = document.getElementById('ov-setup-confirm').value;
  const info = strengthInfo(pw);
  if (pw.length < 10) { setAuthError('Use at least 10 characters for the master password.'); return; }
  if (info.level < 2) { setAuthError('Use a mix of letters, numbers, or symbols so the password is at least Fair.'); return; }
  if (pw !== confirm) { setAuthError('The two passwords do not match.'); return; }
  const button = document.getElementById('ov-setup-btn');
  if (button) { button.disabled = true; const s = button.querySelector('[data-slot="button-content"] span'); if (s) s.textContent = 'Deriving keys…'; }
  const res = await call('createVault', { password: pw, demo: !!S.setupDemo });
  if (!res.ok) {
    setAuthError(res.error || 'Could not create the vault.');
    if (button) { button.disabled = false; const s = button.querySelector('[data-slot="button-content"] span'); if (s) s.textContent = 'Create encrypted vault'; }
    return;
  }
  S.snap = res.snapshot;
  S.page = 'home';
  S.setupSecretKey = res.secretKey || '';
  S.recovery = { secretKey: res.secretKey || '', vaultId: res.vaultId || '', firstRun: true, biometric: false, error: '' };
  S.modal = { type: 'recovery' };
  render();
  toast('Encrypted vault created', 'check');
}
async function doUnlock() {
  const input = document.getElementById('ov-unlock-password');
  const pw = input ? input.value : '';
  const secretEl = document.getElementById('ov-unlock-secret');
  const secretKey = secretEl ? secretEl.value.trim() : '';
  if (!pw) { setAuthError('Enter your master password.'); return; }
  if (S.snap && S.snap.needsSecretKey && !secretKey) { setAuthError('Enter your Secret Key from the Emergency Kit.'); return; }
  const button = document.getElementById('ov-unlock-btn');
  if (button) { button.disabled = true; const s = button.querySelector('[data-slot="button-content"] span'); if (s) s.textContent = 'Decrypting…'; }
  const payload = { password: pw };
  if (secretKey) payload.secretKey = secretKey;
  const res = await call('unlock', payload);
  if (!res.ok) {
    const msg = res.error || 'Wrong master password. Try again.';
    const needsNow = res.snapshot && res.snapshot.needsSecretKey;
    if (needsNow && !(S.snap && S.snap.needsSecretKey)) {
      S.snap = res.snapshot;
      render();
      setTimeout(() => setAuthError(msg), 20);
      return;
    }
    setAuthError(msg);
    if (button) { button.disabled = false; const s = button.querySelector('[data-slot="button-content"] span'); if (s) s.textContent = 'Unlock vault'; }
    if (input) { input.focus(); input.select(); }
    return;
  }
  S.snap = res.snapshot;
  S.page = 'home';
  render();
}
async function doUnlockBiometric() {
  const res = await call('unlockBiometric');
  if (!res.ok) {
    if (res.snapshot) S.snap = res.snapshot;
    render();
    setTimeout(() => setAuthError(res.error || 'Touch ID failed.'), 20);
    return;
  }
  S.snap = res.snapshot;
  S.page = 'home';
  render();
}

/* ---------- Shell: sidebar, top bar ---------- */

const NAV_ROW_BASE = 'group/row relative flex min-w-0 pointer-coarse:h-10 shrink-0 items-center gap-2 rounded-md px-2 text-13 font-medium leading-5 outline-none [transition:color_85ms_ease] focus-visible:outline-solid focus-visible:outline-2 focus-visible:outline-[var(--v2-border-border-focus)] h-8 w-full';
const ROW_FILL_ACTIVE = '<span aria-hidden="true" class="pointer-events-none absolute inset-0 -z-1 rounded-md bg-[var(--console-sidebar-hover)]" data-row-fill=""></span>';
const ROW_FILL_HOVER = '<span aria-hidden="true" class="pointer-events-none absolute inset-0 -z-1 rounded-md bg-[var(--console-sidebar-hover)] opacity-0 [transition:opacity_100ms_ease-out] group-hover/row:opacity-100 group-hover/row:[transition:none]" data-row-fill=""></span>';

function sidebarNavRow({ label, iconName, active, action, data, indent, tag, key }) {
  const cls = `${NAV_ROW_BASE} ${active ? 'text-foreground' : 'text-secondary hover:text-foreground'}`;
  const attrs = Object.entries(data || {}).map(([k, v]) => ` data-${esc(k)}="${esc(v)}"`).join('');
  const ic = indent ? '' : `<span class="shrink-0 [transition:color_85ms_ease] [&_svg]:text-current ${active ? 'text-[var(--v2-icon-icon-base)]' : 'text-[var(--v2-icon-icon-muted)] group-hover/row:text-[var(--v2-icon-icon-base)]'}">${icon(iconName, 16)}</span>`;
  return `<div class="min-w-0 shrink-0"${indent ? '' : ''}><a href="#" class="${cls}" data-action="${action}"${attrs}>${active ? ROW_FILL_ACTIVE : ROW_FILL_HOVER}${ic}<span class="min-w-0 flex-1 truncate [transition:opacity_100ms_ease-out]">${esc(label)}</span>${tag ? `<span class="ov-nav-tag">${esc(tag)}</span>` : ''}${key ? `<kbd class="ov-nav-kbd" aria-hidden="true">⌘${esc(key)}</kbd>` : ''}</a></div>`;
}
function sidebarGroup({ id, label, iconName, expanded, activeChild, children, key }) {
  return `<div class="flex flex-col">
    <button type="button" aria-expanded="${expanded ? 'true' : 'false'}" class="${NAV_ROW_BASE} ${activeChild ? 'text-foreground' : 'text-secondary hover:text-foreground'} text-start" data-action="toggle-group" data-group="${id}">
      ${ROW_FILL_HOVER}
      <span class="shrink-0 [transition:color_85ms_ease] [&_svg]:text-current ${activeChild ? 'text-[var(--v2-icon-icon-base)]' : 'text-[var(--v2-icon-icon-muted)] group-hover/row:text-[var(--v2-icon-icon-base)]'}">${icon(iconName, 16)}</span>
      <span class="min-w-0 flex-1 truncate [transition:opacity_100ms_ease-out]">${esc(label)}</span>${key ? `<kbd class="ov-nav-kbd" aria-hidden="true">⌘${esc(key)}</kbd>` : ''}
      <span class="ov-ic ${expanded ? '' : 'ov-caret-collapsed'} text-[var(--v2-icon-icon-faint)] group-hover/row:text-[var(--v2-icon-icon-base)] [transition:color_85ms_ease,transform_150ms_ease]">${icon('fill-triangle-down', 16)}</span>
    </button>
    ${expanded ? `<div class="ov-subitems">${children}</div>` : ''}
  </div>`;
}

function sidebarHTML() {
  const user = curUser();
  const initial = initialOf(user ? user.name : 'P');
  const page = S.page;
  const itemsAll = page === 'items' && S.mode === 'all';
  const itemsFav = page === 'items' && S.mode === 'favorites';
  const watchActive = page === 'watchtower';
  const apiActive = page === 'tokens' || page === 'mcp' || page === 'audit' || page === 'rules' || page === 'activity';
  const settingsActive = page === 'settings';
  const auto = settings().autoLockMinutes;

  const watchChildren = Object.keys(WATCH).map(key => sidebarNavRow({
    label: WATCH[key].sidebar, indent: true, active: page === 'watchtower' && S.watchFilter === key,
    action: 'nav', data: { page: 'watchtower', filter: key }
  })).join('');
  const apiChildren = [
    sidebarNavRow({ label: 'Agent tokens', indent: true, active: page === 'tokens', action: 'nav', data: { page: 'tokens' } }),
    sidebarNavRow({ label: 'Agent activity', indent: true, active: page === 'activity', action: 'nav', data: { page: 'activity' } }),
    sidebarNavRow({ label: 'Rules', indent: true, active: page === 'rules', action: 'nav', data: { page: 'rules' } }),
    sidebarNavRow({ label: 'MCP server', indent: true, active: page === 'mcp', action: 'nav', data: { page: 'mcp' } }),
    sidebarNavRow({ label: 'Audit', indent: true, active: page === 'audit', action: 'nav', data: { page: 'audit' } })
  ].join('');
  const settingsChildren = [
    ['workspace', 'Workspace'], ['security', 'Security'], ['privacy', 'Privacy'], ['browser', 'Browser'], ['account', 'Account']
  ].map(([tab, label]) => sidebarNavRow({ label, indent: true, active: page === 'settings' && S.settingsTab === tab, action: 'nav', data: { page: 'settings', tab } })).join('');

  const nav = [
    sidebarNavRow({ label: 'Home', key: '1', iconName: 'ov-icon-home', active: page === 'home', action: 'nav', data: { page: 'home' } }),
    sidebarNavRow({ label: 'All Items', key: '2', iconName: 'bullet-list', active: itemsAll, action: 'nav', data: { page: 'items', mode: 'all' } }),
    sidebarNavRow({ label: 'Favorites', key: '3', iconName: 'ov-icon-star', active: itemsFav, action: 'nav', data: { page: 'items', mode: 'favorites' } }),
    sidebarNavRow({ label: 'Generator', key: '4', iconName: 'ov-icon-wand', active: page === 'generator', action: 'nav', data: { page: 'generator' } }),
    sidebarGroup({ id: 'watch', key: '5', label: 'Watchtower', iconName: 'ov-icon-shield', expanded: S.expanded.watch || watchActive, activeChild: watchActive, children: watchChildren }),
    sidebarNavRow({ label: 'Agents', key: '6', iconName: 'brain', active: page === 'agents', action: 'nav', data: { page: 'agents' } }),
    sidebarGroup({ id: 'api', key: '7', label: 'API', iconName: 'ov-icon-api', expanded: S.expanded.api || apiActive, activeChild: apiActive, children: apiChildren }),
    sidebarNavRow({ label: 'Trash', key: '8', iconName: 'trash', active: page === 'items' && S.mode === 'trash', action: 'nav', data: { page: 'items', mode: 'trash' } }),
    sidebarGroup({ id: 'settings', key: ',', label: 'Settings', iconName: 'ov-icon-gear', expanded: S.expanded.settings || settingsActive, activeChild: settingsActive, children: settingsChildren })
  ].join('');

  return `<aside class="flex shrink-0 flex-col max-md:min-h-0 max-md:w-full max-md:flex-1 max-md:hidden md:w-[208px] ov-sidebar">
    <div class="flex h-12 shrink-0 items-center px-1">
      <div class="min-w-0 flex-1 text-13">
        <button type="button" aria-haspopup="true" aria-expanded="${S.menus.account ? 'true' : 'false'}" title="${esc(user && user.email ? user.email : 'Account')}" class="group/trigger min-w-0 !w-full cursor-pointer select-none !gap-2 !px-2 rounded-[6px] font-inherit text-muted hover:!bg-[var(--console-sidebar-hover)] h-7 flex items-center" data-action="account-menu">
          <span class="flex shrink-0 items-center"><span class="ov-avatar" style="--size:18px;--color:${esc(cssHex(user ? user.colorHex : '6bd586'))}" aria-hidden="true">${esc(initialsOf(user ? user.name : '?'))}</span></span>
          <div class="min-w-0 flex-1 truncate text-start" dir="auto"><span class="!text-foreground">${esc(user ? user.name : 'Account')}</span></div>
          <span aria-hidden="true" class="text-[var(--v2-icon-icon-muted)] group-hover/trigger:!text-[var(--v2-icon-icon-base)]">${icon('chevron-down', 16)}</span>
        </button>
      </div>
    </div>
    <div class="shrink-0 px-1 py-2">
      <div class="flex w-full min-w-0">
        <button type="button" aria-label="Search vault" class="group flex w-full min-w-0 items-center gap-2 overflow-hidden rounded-md bg-background px-2 shadow-[var(--v2-elevation-raised)] text-13 font-medium leading-5 text-secondary outline-none [transition:background-color_85ms_ease-out] hover:bg-[color-mix(in_srgb,var(--v2-text-text-base)_4%,var(--v2-background-bg-base))] h-7" data-action="open-palette">
          ${icon('magnifying-glass', 16, 'text-[var(--v2-icon-icon-muted)] group-hover:text-[var(--v2-icon-icon-base)]')}
          <span class="min-w-0 flex-1 truncate text-start [transition:color_85ms_ease-out,opacity_100ms_ease-out] group-hover:text-foreground">Search</span>
          <kbd class="pointer-coarse:hidden shrink-0 px-[3px] [font:inherit] text-muted px-0" dir="ltr">⌘K</kbd>
        </button>
      </div>
    </div>
    <nav class="ov-side-nav relative z-[1] flex min-h-0 flex-1 flex-col gap-px overflow-y-auto px-1 py-2" aria-label="Vault navigation">${nav}</nav>
    <section aria-label="Vault state" class="relative mx-1 mb-2 flex shrink-0 flex-col gap-2.5 md:w-[200px]" data-plan-ending="">
      <p class="px-1 whitespace-nowrap text-13 font-medium leading-5 tracking-[-0.04px] text-foreground [:root[data-color-scheme=dark]_&]:text-[var(--v2-alpha-light-60)]">${auto > 0 ? 'Locks after ' + (auto >= 60 ? (auto / 60) + 'h' : auto + 'm') + ' idle' : 'Auto-lock off'}</p>
      <button type="button" class="w-full justify-center inactive" data-component="button-v2" data-size="normal" data-variant="neutral" data-action="lock"><span class="pointer-events-none select-none inline-grid items-center justify-items-center"><span class="pointer-events-none select-none col-start-1 row-start-1 inline-flex items-center justify-center gap-1.5" data-slot="button-content"><span>Lock vault</span></span></span></button>
    </section>
  </aside>`;
}

function topbarHTML(title) {
  const user = curUser();
  const h = health();
  const running = S.snap && S.snap.server ? S.snap.server.running : false;
  const enabled = settings().agentEnabled;
  const locked = phase() !== 'unlocked';
  const apiTone = running ? 'ok' : (enabled ? 'wait' : 'off');
  const pill = (label, short, tone, page, aria) => `<button type="button" aria-label="${esc(aria)}" class="ov-status-pill" data-tone="${tone}" data-action="nav" data-page="${page}"><span class="ov-status-dot" aria-hidden="true"></span><span class="billing-pill-wide">${esc(label)}</span><span class="billing-pill-narrow">${esc(short)}</span></button>`;
  return `<header class="flex min-h-12 shrink-0 items-center gap-2 border-b-[0.5px] border-[color-mix(in_srgb,var(--v2-border-border-strong)_75%,transparent)] ps-2.5 pe-2">
    <div class="max-md:hidden">
      <button type="button" aria-label="Minimize sidebar" class="flex size-7 shrink-0 items-center justify-center rounded-md text-[var(--v2-icon-icon-muted)] outline-none [transition:background-color_85ms_ease,color_85ms_ease] hover:bg-[var(--v2-overlay-simple-overlay-hover)] hover:text-[var(--v2-icon-icon-base)]" data-action="toggle-sidebar">
        <svg aria-hidden="true" class="size-4" fill="none" viewBox="0 0 16 16"><path d="M4.75 11V5M14.25 13.5H1.75V2.5H14.25L14.25 13.5Z" stroke="currentColor"></path></svg>
      </button>
    </div>
    <div class="flex min-w-0 flex-1 items-center gap-3">
      <nav aria-label="Breadcrumb" class="flex min-w-0 shrink items-center gap-1 overflow-hidden whitespace-nowrap text-13 font-medium leading-5 text-secondary">
        <span aria-current="page" class="min-w-0 truncate">${esc(title)}</span>
      </nav>
    </div>
    <div class="flex min-w-0 shrink items-center justify-end gap-2">
      <div class="flex min-w-0 items-center gap-1.5" data-top-nav="">
        ${updateBadgeHTML()}
        ${pill(locked ? 'Vault locked' : 'Vault unlocked', locked ? 'Locked' : 'Unlocked', locked ? 'off' : 'ok', 'watchtower', 'Vault status')}
        ${pill(running ? 'Agent API on' : (enabled ? 'Agent API starting' : 'Agent API off'), running ? 'API on' : 'API off', apiTone, 'mcp', 'Agent API status')}
      </div>
    </div>
  </header>`;
}

function accountMenuHTML() {
  if (!S.menus.account) return '';
  const user = curUser();
  return `<div class="ov-pop-menu" data-account-menu style="top:56px;left:12px;min-width:236px;position:fixed;z-index:80">
    <div class="ov-pop-head"><span class="ov-avatar" style="--size:28px;--color:${esc(cssHex(user ? user.colorHex : '6bd586'))}">${esc(initialsOf(user ? user.name : '?'))}</span><div><strong>${esc(user ? user.name : 'You')}</strong><span>${esc(user ? user.email : '')}</span></div></div>
    <div class="ov-dd-sep"></div>
    <button type="button" class="ov-dd-option" data-action="nav" data-page="settings" data-tab="workspace">${icon('ov-icon-gear', 14)}<span>Workspace settings</span></button>
    <button type="button" class="ov-dd-option" data-action="nav" data-page="settings" data-tab="security">${icon('lock', 14)}<span>Security</span></button>
    <div class="ov-dd-sep"></div>
    <button type="button" class="ov-dd-option ov-dd-danger" data-action="lock">${icon('lock', 14)}<span>Lock vault</span></button>
  </div>`;
}

/* ---------- Home dashboard (OpenCode activity layout) ---------- */

/* Real activity chart: cumulative vault events over the last 30 days, all actors vs agents.
   Every number comes from the local audit log. Nothing is projected or invented. */
const CHART_DAYS = 30;
function chartSeries() {
  const events = auditEvents();
  const dayMs = 86400000;
  const now = new Date();
  const todayStart = new Date(now.getFullYear(), now.getMonth(), now.getDate()).getTime();
  const firstDay = todayStart - (CHART_DAYS - 1) * dayMs;
  const all = new Array(CHART_DAYS).fill(0);
  const agents = new Array(CHART_DAYS).fill(0);
  for (const ev of events) {
    const idx = Math.floor((ev.date - firstDay) / dayMs);
    if (idx < 0 || idx >= CHART_DAYS) continue;
    all[idx] += 1;
    if (ev.actorKind === 'agent') agents[idx] += 1;
  }
  let runAll = 0, runAgents = 0;
  const cumAll = all.map(n => (runAll += n));
  const cumAgents = agents.map(n => (runAgents += n));
  const max = Math.max(4, runAll);
  const step = Math.pow(10, Math.floor(Math.log10(max)));
  const top = Math.ceil(max / step) * step;
  const yFor = v => 240 - (v / top) * 230;
  const xFor = i => 35 + (954 - 35) * (i / (CHART_DAYS - 1));
  const points = cumAll.map((v, i) => {
    const date = new Date(firstDay + i * dayMs);
    return { i, x: xFor(i), y: yFor(v), yAgent: yFor(cumAgents[i]), value: v, agents: cumAgents[i], day: all[i], dayAgents: agents[i],
      dateLabel: date.toLocaleDateString('en-US', { weekday: 'short', month: 'short', day: 'numeric' }) };
  });
  return { points, yFor, top, total: runAll, agentTotal: runAgents, firstDay };
}

function chartSVG() {
  const series = chartSeries();
  const pts = series.points;
  const f = n => (Math.round(n * 100) / 100);
  const line = key => pts.map((p, i) => (i ? 'L' : 'M') + f(p.x) + ',' + f(p[key])).join(' ');
  const area = key => `M35,240 ` + pts.map(p => `L${f(p.x)},${f(p[key])}`).join(' ') + ` L${f(pts[pts.length - 1].x)},240 Z`;
  const last = pts[pts.length - 1];
  const grid = [series.top, series.top / 2, 0].map(v => {
    const y = f(series.yFor(v));
    return `<g><line stroke="var(--v2-border-border-muted)" stroke-width=".5" x1="35" x2="960" y1="${y}" y2="${y}"></line><text x="0" y="${f(y + 4)}">${Math.round(v)}</text></g>`;
  }).join('');
  const label = i => new Date(series.firstDay + i * 86400000).toLocaleDateString('en-US', { month: 'short', day: 'numeric' }).toUpperCase();
  const avg = (series.total / CHART_DAYS);
  const avgText = avg >= 10 ? Math.round(avg).toString() : avg.toFixed(1);
  return `<div aria-label="Vault activity in the last ${CHART_DAYS} days" class="activity-chart" dir="ltr" data-ov-chart="1">
    <svg aria-label="${series.total} events in the last ${CHART_DAYS} days, ${series.agentTotal} by agents." role="img" viewBox="0 0 960 245">
      <defs>
        <linearGradient id="ov-usage" x1="0" x2="0" y1="0" y2="1"><stop stop-color="var(--v2-state-fg-success)" stop-opacity=".06"></stop><stop offset="1" stop-color="var(--v2-state-fg-success)" stop-opacity="0"></stop></linearGradient>
        <pattern height="6" id="ov-hatch" patternTransform="rotate(45)" patternUnits="userSpaceOnUse" width="6"><rect fill="var(--v2-state-fg-warning)" height="6" opacity=".06" width="4" x="2"></rect></pattern>
      </defs>
      ${grid}
      <path d="${area('y')}" fill="url(#ov-usage)"></path>
      <path d="${area('yAgent')}" fill="url(#ov-hatch)"></path>
      <path class="activity-usage-line" d="${line('y')}"></path>
      <path class="activity-forecast-line" d="${line('yAgent')}"></path>
      <circle class="activity-usage-dot" cx="${f(last.x)}" cy="${f(last.y)}" r="3.5"></circle>
      <circle class="activity-forecast-dot" cx="${f(last.x)}" cy="${f(last.yAgent)}" r="3.5"></circle>
      <g class="activity-hover-marks"><line class="activity-hover-guide" x1="0" x2="0" y1="10" y2="240"></line><circle class="activity-hover-dot activity-usage-dot" r="3.5"></circle></g>
    </svg>
    <div class="activity-chart-axis rounded-md border-[0.5px] border-border-muted bg-surface-2 text-11 font-medium text-muted">
      <span>${label(0)}</span><span>${label(10)}</span><span>${label(20)}</span><span>${label(CHART_DAYS - 1)}</span><span class="activity-hover-date" style="transform: translateX(0px);"></span>
    </div>
    <div aria-hidden="true" class="activity-tooltip" dir="ltr">
      <div class="activity-tooltip-date"></div>
      <div class="activity-tooltip-row activity-tooltip-total"><span><i class="activity-key-usage"></i><span>All activity</span></span><span data-ov-tip-value></span></div>
      <div class="activity-tooltip-row"><span><i class="activity-key-forecast"></i><span>Agents</span></span><span data-ov-tip-agents></span></div>
    </div>
    <div class="activity-hover-area"></div>
    <div class="activity-chart-footer">
      <div class="activity-model-insight"><span>Averaging <strong>${avgText}</strong> ${avgText === '1' ? 'event' : 'events'} a day</span></div>
      <div class="activity-chart-legend">
        <span><i class="activity-key-usage"></i>All activity</span>
        <div><span class="flex items-center gap-2"><i class="activity-key-forecast"></i>Agents</span></div>
      </div>
    </div>
  </div>`;
}

let chartHoverRaf = null;
function handleChartHover(chart, clientX) {
  if (!chart) return;
  const pts = chartSeries().points;
  const svg = chart.querySelector('svg');
  const area = chart.querySelector('.activity-hover-area');
  if (!svg || !area) return;
  const svgRect = svg.getBoundingClientRect();
  const areaRect = area.getBoundingClientRect();
  const svgX = ((clientX - svgRect.left) / svgRect.width) * 960;
  let best = pts[0], bestDiff = Infinity;
  for (const p of pts) {
    const diff = Math.abs(p.x - svgX);
    if (diff < bestDiff) { bestDiff = diff; best = p; }
  }
  chart.classList.add('activity-chart-hovering');
  const marks = chart.querySelector('.activity-hover-marks');
  if (marks) {
    const guide = marks.querySelector('.activity-hover-guide');
    const dot = marks.querySelector('.activity-hover-dot');
    if (guide) guide.style.transform = `translate(${best.x}px, 0px)`;
    if (dot) dot.style.transform = `translate(${best.x}px, ${best.y}px)`;
  }
  const tooltip = chart.querySelector('.activity-tooltip');
  if (tooltip) {
    const dateEl = tooltip.querySelector('.activity-tooltip-date');
    if (dateEl) dateEl.innerHTML = `${esc(best.dateLabel)}<span class="console-dot"><span class="console-dot-space"> </span>·<span class="console-dot-space"> </span></span>${best.day} that day`;
    const valueEl = tooltip.querySelector('[data-ov-tip-value]');
    if (valueEl) valueEl.textContent = String(best.value);
    const agentsEl = tooltip.querySelector('[data-ov-tip-agents]');
    if (agentsEl) agentsEl.textContent = String(best.agents);
    const ttWidth = tooltip.offsetWidth || 184;
    const pointPx = (best.x / 960) * svgRect.width + (svgRect.left - areaRect.left);
    const left = Math.max(8, Math.min(areaRect.width - ttWidth - 8, pointPx - ttWidth / 2));
    const top = Math.max(4, Math.min(areaRect.height - 90, (best.y / 245) * svgRect.height - 18));
    tooltip.style.transform = `translate(${left}px, ${top}px)`;
    tooltip.classList.add('activity-tooltip-open');
  }
  const axis = chart.querySelector('.activity-chart-axis');
  const hoverDate = chart.querySelector('.activity-hover-date');
  if (hoverDate && axis) {
    const axisRect = axis.getBoundingClientRect();
    const pointPx = (best.x / 960) * axisRect.width;
    const dw = hoverDate.offsetWidth || 56;
    hoverDate.textContent = best.dateLabel.split(', ')[1].toUpperCase();
    hoverDate.style.transform = `translateX(${Math.max(4, Math.min(axisRect.width - dw - 4, pointPx - dw / 2))}px)`;
  }
}
function clearChartHover() {
  document.querySelectorAll('.activity-chart-hovering').forEach(chart => {
    chart.classList.remove('activity-chart-hovering');
    const tooltip = chart.querySelector('.activity-tooltip');
    if (tooltip) tooltip.classList.remove('activity-tooltip-open');
    const crossing = chart.querySelector('.activity-crossing');
    if (crossing) crossing.style.opacity = '';
  });
}
document.addEventListener('mousemove', e => {
  const target = e.target;
  if (target && target.closest) {
    const area = target.closest('.activity-hover-area');
    if (area) {
      const chart = area.closest('.activity-chart');
      if (chart) {
        if (chartHoverRaf) cancelAnimationFrame(chartHoverRaf);
        const x = e.clientX;
        chartHoverRaf = requestAnimationFrame(() => { handleChartHover(chart, x); chartHoverRaf = null; });
        return;
      }
    }
  }
  if (document.querySelector('.activity-chart-hovering')) clearChartHover();
});
document.addEventListener('mouseleave', clearChartHover, true);

function captionDots() { return '<span class="console-dot-wraps"> <span class="console-dot-glyph">·</span> </span>'; }

function homeProgressRow(label, valueText, pct, colorVar, resetLabel) {
  const p = Math.max(0, Math.min(100, Math.round(pct)));
  return `<div class="activity-go-limit">
    <div><strong>${esc(label)}</strong><span class="console-dot"><span class="console-dot-space"> </span>·<span class="console-dot-space"> </span></span><span>${esc(valueText)}</span>
      <div data-component="tooltip-v2-trigger" type="button"><button aria-label="${esc(label)}: ${esc(resetLabel || valueText)}" class="activity-go-reset" type="button"></button></div>
    </div>
    <div aria-label="${esc(label)}" aria-valuemax="100" aria-valuemin="0" aria-valuenow="${p}" aria-valuetext="${esc(valueText)}" class="relative flex w-full gap-[3px] h-2" role="progressbar">
      ${p > 0 ? `<div class="h-full overflow-clip rounded-xs shadow-[inset_0_0_0_0.5px_var(--v2-border-border-strong)] transition-[width,flex-grow,background-color] motion-reduce:transition-[background-color]" data-slot="progress-fill" style="background-image: linear-gradient(180deg, var(--v2-alpha-light-20) 0%, var(--v2-alpha-light-0) 100%); background-color: var(${colorVar}); flex: ${p} 1 0%;"></div>` : ''}
      <div class="h-full rounded-xs bg-[var(--v2-background-bg-layer-04)] transition-[flex-grow] motion-reduce:transition-none" data-slot="progress-remainder" style="flex: ${100 - p} 1 0%;"></div>
    </div>
  </div>`;
}

function homeHTML() {
  const s = st();
  const h = health();
  const items = activeItems();
  const total = items.length;
  const score = h.score;
  const issues = totalIssues();
  const uniqueWeak = h.weak.length;
  const twoFACovered = Math.max(0, h.totalLogins - h.missing2FA.length);
  const twoFAPct = h.totalLogins > 0 ? Math.round((twoFACovered / h.totalLogins) * 100) : 100;
  const weakPct = h.totalSecrets > 0 ? Math.round((uniqueWeak / h.totalSecrets) * 100) : 0;

  const events = auditEvents();
  const weekAgo = Date.now() - 7 * 86400000;
  const weekEvents = events.filter(e => e.date >= weekAgo);
  const weekChanges = weekEvents.filter(e => !['unlock', 'lock', 'secretCopied', 'agentAccess'].includes(e.kind)).length;

  const typeCounts = Object.keys(TYPES).map(t => ({ type: t, count: items.filter(i => i.type === t).length })).filter(x => x.count > 0).sort((a, b) => b.count - a.count);
  const topTypes = typeCounts.slice(0, 3);
  const typeTotal = Math.max(1, total);
  const rankingRows = topTypes.map(entry => {
    const meta = TYPES[entry.type];
    const pct = Math.round((entry.count / typeTotal) * 100);
    return `<a class="activity-ranking-row inactive" href="#" data-action="nav" data-page="items" data-mode="all">
      <span class="activity-ranking-avatar"><span class="ov-type-icon" style="--tint:${meta.tint};width:28px;height:28px;border-radius:6px;">${icon(meta.symbol, 14)}</span></span>
      <div class="truncated-text truncated-text-ltr activity-ranking-name" data-component="tooltip-v2-trigger" type="button"><span>${esc(meta.plural)}</span></div>
      <div data-component="tooltip-v2-trigger" type="button"><span>${pct}%</span></div>
    </a>`;
  }).join('');

  // 40 real buckets over the last 7 days; an empty bucket shows only the track.
  const bucketCount = 40;
  const bucketMs = (7 * 86400000) / bucketCount;
  const buckets = new Array(bucketCount).fill(0);
  for (const ev of weekEvents) {
    const idx = Math.min(bucketCount - 1, Math.floor((ev.date - weekAgo) / bucketMs));
    if (idx >= 0) buckets[idx] += 1;
  }
  const bucketMax = Math.max(1, ...buckets);
  const bars = buckets.map((n, i) => {
    const from = new Date(weekAgo + i * bucketMs);
    const labelText = `${n} ${n === 1 ? 'event' : 'events'} from ${from.toLocaleString('en-US', { weekday: 'short', hour: 'numeric' })}`;
    return `<a aria-label="${esc(labelText)}" title="${esc(labelText)}" class="inactive" href="#" data-action="nav" data-page="audit" tabindex="-1"><span></span><span style="height: ${n === 0 ? 0 : Math.max(3, (n / bucketMax) * 18).toFixed(1)}px;"></span></a>`;
  }).join('');

  const badgeFor = kind => {
    if (['agentAccess', 'secretCopied', 'unlock', 'lock'].includes(kind)) return 'OK';
    if (['memberAdded', 'memberUpdated', 'memberRemoved', 'shareChanged'].includes(kind)) return 'TEAM';
    if (kind === 'itemCreated') return 'NEW';
    if (['itemDeleted', 'itemPurged'].includes(kind)) return 'DEL';
    if (['agentTokenCreated', 'agentTokenRevoked'].includes(kind)) return 'API';
    return 'EDIT';
  };
  const recentRows = events.slice(0, 4).map(ev => `<a class="activity-request-row inactive" href="#" data-action="nav" data-page="audit"><span class="activity-status">${badgeFor(ev.kind)}</span><span class="activity-request-description"><div class="truncated-text truncated-text-overflow truncated-text-ltr activity-request-model" data-component="tooltip-v2-trigger" type="button"><span>${esc(ev.title)}</span></div><span class="console-dot activity-request-dot"><span class="console-dot-space"> </span>·<span class="console-dot-space"> </span></span><span class="activity-request-identity truncated-text-ltr"><span>${esc(ev.actor)}</span></span></span><time>${esc(rel(ev.date))}</time></a>`).join('');

  const liveTokens = tokens().filter(t => t.revokedAt == null && !(t.expiresAt && Number(t.expiresAt) <= Date.now())).length;
  const liveLeases = ((st() && st().agentLeases) || []).filter(l => l.revokedAt == null && Number(l.expiresAt) > Date.now()).length;
  const agentUses = auditEvents().filter(e => e.date >= weekAgo && (e.actorKind === 'agent')).length;

  const welcomeTile = (iconName, tint, title, text, action, data, keys) => `<button type="button" class="ov-welcome-tile inactive" data-action="${action}"${Object.entries(data || {}).map(([k, v]) => ` data-${esc(k)}="${esc(v)}"`).join('')}>
      <span class="ov-type-icon" style="--tint:${tint};width:34px;height:34px;border-radius:9px">${icon(iconName, 16)}</span>
      <span class="ov-welcome-copy"><strong>${esc(title)}</strong><span>${esc(text)}</span></span>
      ${keys ? kbdHTML(keys) : icon('chevron-right', 16, 'ov-faint')}
    </button>`;
  // First run: an empty vault gets a start path, not a perfect score over an empty chart.
  const welcome = `<section aria-label="Get started" class="activity-workspace ov-welcome">
    <div class="activity-section-heading"><div>
      <h1>Your vault is ready</h1>
      <div class="activity-caption"><span>Encrypted on this Mac</span>${captionDots()}<span>Master password + Secret Key</span>${captionDots()}<span>Your score starts with your first item</span></div>
    </div></div>
    <div class="ov-welcome-grid">
      ${welcomeTile('download', '#a2bcff', 'Import passwords', 'From 1Password, Bitwarden, Chrome, or a CSV file. Nothing is saved before you review it.', 'import-choose', {}, '')}
      ${welcomeTile('plus', '#6bd586', 'Add your first item', 'A login, API key, card, or note. Logins start with a strong password.', 'open-item-picker', {}, '⌘N')}
      ${welcomeTile('brain', '#c4a7ff', 'Connect an agent', 'Let Claude Code or Codex use secrets without seeing them.', 'nav', { page: 'agents' }, '⌘6')}
    </div>
  </section>`;
  const workspace = total === 0 ? welcome : `<section aria-label="Security score" class="activity-workspace">
    <div class="activity-section-heading">
      <div>
        <h1>Security score ${score} <span class="text-secondary">· ${esc(h.band || '')}</span></h1>
        <div class="activity-caption"><div class="inline-flex"><span>${plural(total, 'item')} in ${plural(vaults().length, 'vault')}</span></div>${captionDots()}<span>Encrypted locally</span>${captionDots()}<strong class="${issues > 0 ? 'text-warning' : 'text-success'}">${issues} need attention</strong></div>
      </div>
      <div class="activity-heading-actions">${detailBtn('My vault', { page: 'items', mode: 'all' }, { action: 'nav' })}</div>
    </div>
    ${chartSVG()}
  </section>`;

  const cards = `<div class="activity-cards">
    <section aria-label="Vault" class="activity-card activity-card-linked" data-action="nav" data-page="watchtower">
      <div class="activity-card-heading"><div><h2><a class="activity-title-link inactive" href="#" data-action="nav" data-page="watchtower">Vault</a></h2><p>Health and protection</p></div>${icon('chevron-right', 20, 'activity-card-chevron')}</div>
      <div class="activity-go-limits">
        ${total === 0 ? homeProgressRow('Security score', 'after your first item', 0, '--v2-state-fg-success', 'How the score works') : homeProgressRow('Security score', score + ' of 100', score, score >= 60 ? '--v2-state-fg-success' : '--v2-state-fg-warning', 'How the score works')}
        ${homeProgressRow('Weak passwords', uniqueWeak + ' found', weakPct, '--v2-state-fg-warning', 'Review weak passwords')}
        ${homeProgressRow('2FA coverage', twoFACovered + ' of ' + h.totalLogins, h.totalLogins ? twoFAPct : 0, '--v2-state-fg-success', 'Review 2FA coverage')}
      </div>
    </section>
    <section aria-label="Top categories" class="activity-card activity-card-linked" data-action="nav" data-page="items" data-mode="all">
      <div class="activity-card-heading"><div><h2><a class="activity-title-link inactive" href="#" data-action="nav" data-page="items" data-mode="all">Top categories</a></h2><p>Items by type</p></div>${icon('chevron-right', 20, 'activity-card-chevron')}</div>
      <div class="activity-ranking activity-ranking-centred">${rankingRows || `<p class="ov-faint" style="font-size:12.5px;margin:auto 0;text-align:center">Your top item types show here.</p>`}</div>
      <dl class="activity-card-inset activity-facts activity-go-totals">
        <div><dt>Items</dt><dd>${total}</dd></div>
        <div><dt>With 2FA</dt><dd>${twoFACovered}</dd></div>
      </dl>
    </section>
    <section aria-label="Agents" class="activity-card activity-card-linked" data-action="nav" data-page="activity">
      <div class="activity-card-heading"><div><h2><a class="activity-title-link inactive" href="#" data-action="nav" data-page="activity">Agents</a></h2><p>Who used your secrets</p></div>${icon('chevron-right', 20, 'activity-card-chevron')}</div>
      <div class="activity-go-extra">
        <div class="activity-credit"><span>Agent uses, 7 days</span><strong>${agentUses}</strong></div>
        <dl class="activity-card-inset activity-facts activity-go-totals">
          <div><dt>Active tokens</dt><dd>${liveTokens}</dd></div>
          <div><dt>Open leases</dt><dd>${liveLeases}</dd></div>
        </dl>
      </div>
    </section>
  </div>`;

  const right = `<aside class="flex flex-col gap-6 lg:px-[var(--detail-sidebar-padding,1.5rem)] activity-sidebar" style="--detail-sidebar-padding:0px">
    <section aria-label="Activity">
      <div class="activity-section-heading"><div><h2><a class="activity-title-link inactive" href="#" data-action="nav" data-page="audit">Activity</a></h2><p>${plural(weekEvents.length, 'event')} in the last 7 days</p></div>${detailBtn('Details', { page: 'audit' }, { action: 'nav' })}</div>
      <div aria-label="Recent vault activity" class="activity-request-bars" role="group">${bars}</div>
      <div class="activity-recent-requests">${recentRows}</div>
    </section>
    <section aria-label="Audit" class="activity-audit">
      <div class="activity-section-heading"><div><h2><a class="activity-title-link inactive" href="#" data-action="nav" data-page="audit">Audit</a></h2><p>${weekChanges} ${weekChanges === 1 ? 'change' : 'changes'} this week</p></div>${detailBtn('Details', { page: 'audit' }, { action: 'nav' })}</div>
      <div class="activity-audit-events"><p class="activity-empty">${weekChanges === 0 ? 'No changes this week.' : `${plural(weekChanges, 'local change')} ${weekChanges === 1 ? 'is' : 'are'} recorded in the audit log.`}</p></div>
    </section>
  </aside>`;

  return `<div class="ov-home activity-dashboard">
    <div class="ov-home-left"><div class="activity-main">${workspace}${cards}</div></div>
    <div class="ov-home-right">${right}</div>
  </div>`;
}

/* ---------- Command palette ---------- */

function paletteItems() {
  const q = S.commandQuery.trim().toLowerCase();
  const items = activeItems().filter(i => !q || (i.title + ' ' + (i.username || '') + ' ' + (i.tags || []).join(' ') + ' ' + TYPES[i.type].title).toLowerCase().includes(q));
  const recent = (st() && st().recentItemIDs) || [];
  const recentRank = id => { const i = recent.indexOf(id); return i < 0 ? 999 : i; };
  items.sort((a, b) => (Number(b.isPinned) - Number(a.isPinned)) || (Number(b.isFavorite) - Number(a.isFavorite)) || (recentRank(a.id) - recentRank(b.id)) || ((b.updatedAt || 0) - (a.updatedAt || 0)));
  return items.slice(0, q ? 9 : 6);
}
function paletteActions() {
  const q = S.commandQuery.trim().toLowerCase();
  const all = [
    { id: 'new', title: 'New item', sub: 'Add a login, API key or secure note', symbol: 'plus', tint: '#6bd586' },
    { id: 'generator', title: 'Open Generator', sub: 'Create a strong password or passphrase', symbol: 'ov-icon-wand', tint: '#f2cf76' },
    { id: 'watchtower', title: 'Open Watchtower', sub: 'Review password health', symbol: 'ov-icon-shield', tint: '#a2bcff' },
    { id: 'agents', title: 'Open Agents', sub: 'AI apps on this Mac and their access', symbol: 'brain', tint: '#a2bcff' },
    { id: 'tokens', title: 'Open Agent tokens', sub: 'Manage MCP access for agents', symbol: 'lock', tint: '#6bd586' },
    { id: 'rules', title: 'Open Rules', sub: 'Decide what agents may do', symbol: 'ov-icon-shield', tint: '#c4a7ff' },
    { id: 'activity', title: 'Open Agent activity', sub: 'See who used each credential and why', symbol: 'clock', tint: '#a2bcff' },
    { id: 'lock', title: 'Lock vault', sub: 'Require your master password again', symbol: 'lock', tint: '#f17471' }
  ];
  return q ? all.filter(a => (a.title + ' ' + a.sub).toLowerCase().includes(q)) : all;
}
function paletteResults() {
  const out = [];
  paletteItems().forEach(i => out.push({ kind: 'item', id: i.id, title: i.title, sub: TYPES[i.type].title + ' · ' + vaultName(i.vaultID), logo: TYPES[i.type], logoHTML: (typeof itemLogoHTML === 'function' ? itemLogoHTML(i, 'ov-type-icon-sm') : ''), favorite: i.isFavorite }));
  paletteActions().forEach(a => out.push({ kind: 'action', id: a.id, title: a.title, sub: a.sub, symbol: a.symbol, tint: a.tint }));
  return out;
}
function paletteRowHTML(r, index) {
  const active = index === S.commandActive ? ' active' : '';
  const lead = r.kind === 'item'
    ? (r.logoHTML || `<span class="ov-type-icon ov-type-icon-sm" style="--tint:${r.logo.tint}">${icon(r.logo.symbol, 12)}</span>`)
    : `<span class="ov-type-icon ov-type-icon-sm" style="--tint:${r.tint}">${icon(r.symbol, 12)}</span>`;
  const star = r.kind === 'item' && r.favorite ? icon('ov-icon-star-fill', 11, 'ov-accent-yellow') : '';
  return `<button type="button" class="ov-palette-row${active}" data-action="palette-pick" data-index="${index}">${lead}<span class="ov-palette-row-main"><div class="ov-palette-row-title">${esc(r.title)}</div><div class="ov-palette-row-sub">${esc(r.sub)}</div></span>${star}</button>`;
}
function paletteHTML() {
  if (!S.commandOpen) return '';
  const results = paletteResults();
  const items = results.filter(r => r.kind === 'item');
  const actions = results.filter(r => r.kind === 'action');
  let body = '';
  if (items.length) body += '<div class="ov-palette-label">Items</div>' + items.map(r => paletteRowHTML(r, results.indexOf(r))).join('');
  if (actions.length) body += `<div class="ov-palette-label"${items.length ? ' style="margin-top:4px"' : ''}>Actions</div>` + actions.map(r => paletteRowHTML(r, results.indexOf(r))).join('');
  if (!results.length) body = `<div class="ov-palette-empty">No results for “${esc(S.commandQuery)}”<br><span class="ov-faint">Try an item title, a tag, or an action name.</span></div>`;
  return `<div class="ov-palette-overlay" data-action="close-palette"><div class="ov-palette" data-stop="1">
    <div class="ov-palette-input">${icon('magnifying-glass', 16, 'ov-faint')}<input id="ov-palette-input" type="text" placeholder="Search items and actions…" value="${esc(S.commandQuery)}" autocomplete="off" spellcheck="false"><span class="ov-badge">ESC</span></div>
    <div class="ov-palette-results ov-scroll" id="ov-palette-results">${body}</div>
    <div class="ov-palette-foot"><span>${kbdHTML('↑')}${kbdHTML('↓')} Move</span><span>${kbdHTML('⏎')} Open</span><span class="ov-spacer"></span><span>${kbdHTML('?')} All shortcuts</span></div>
  </div></div>`;
}
function updatePaletteResults() {
  const box = document.getElementById('ov-palette-results');
  if (!box) return;
  renderCache.over = null;
  const results = paletteResults();
  if (S.commandActive >= results.length) S.commandActive = Math.max(0, results.length - 1);
  const items = results.filter(r => r.kind === 'item');
  const actions = results.filter(r => r.kind === 'action');
  let body = '';
  if (items.length) body += '<div class="ov-palette-label">Items</div>' + items.map(r => paletteRowHTML(r, results.indexOf(r))).join('');
  if (actions.length) body += `<div class="ov-palette-label"${items.length ? ' style="margin-top:4px"' : ''}>Actions</div>` + actions.map(r => paletteRowHTML(r, results.indexOf(r))).join('');
  if (!results.length) body = `<div class="ov-palette-empty">No results for “${esc(S.commandQuery)}”<br><span class="ov-faint">Try an item title, a tag, or an action name.</span></div>`;
  box.innerHTML = body;
}
function pickPalette(index) {
  const results = paletteResults();
  const r = results[index];
  if (!r) return;
  S.commandOpen = false;
  S.commandQuery = '';
  if (r.kind === 'item') {
    openItemInList(r.id);
  } else {
    switch (r.id) {
      case 'new': openNewEditor(); break;
      case 'generator': go('generator'); break;
      case 'watchtower': go('watchtower'); break;
      case 'agents': go('agents'); break;
      case 'tokens': go('tokens'); break;
      case 'rules': go('rules'); break;
      case 'activity': go('activity'); break;
      case 'lock': lockVault(); break;
    }
  }
}

/* ---------- Navigation / render ---------- */

function pageTitle() {
  switch (S.page) {
    case 'home': return 'Home';
    case 'items': return S.mode === 'favorites' ? 'Favorites' : S.mode === 'trash' ? 'Trash' : 'All Items';
    case 'generator': return 'Generator';
    case 'watchtower': return S.watchFilter ? WATCH[S.watchFilter].title : 'Watchtower';
    case 'team': return 'Team';
    case 'agents': return 'Agents';
    case 'tokens': return 'Agent tokens';
    case 'activity': return 'Agent activity';
    case 'rules': return 'Rules';
    case 'mcp': return 'MCP server';
    case 'audit': return 'Audit';
    case 'settings': return ({ workspace: 'Workspace', security: 'Security', privacy: 'Privacy', browser: 'Browser', account: 'Account', about: 'Account' })[S.settingsTab] || 'Workspace';
    default: return 'Home';
  }
}

function go(page, opts = {}) {
  S.page = page;
  if (page === 'settings') S.settingsTab = opts.tab === 'about' ? 'account' : (opts.tab || 'workspace');
  if (page === 'settings') S.changePasswordOpen = false;
  if (page === 'settings' && S.settingsTab === 'privacy' && typeof loadUsageSummary === 'function') setTimeout(loadUsageSummary, 0);
  if (page === 'settings' && S.settingsTab === 'browser' && typeof loadBrowserStatus === 'function') { setTimeout(loadBrowserStatus, 0); setTimeout(loadAutofillStatus, 0); }
  track('view:' + pageKey());
  S.modal = null; S.editor = null; S.editorError = null; S.genRevealed = {};
  S.menus.account = false;
  if (page === 'items') {
    S.mode = opts.mode || 'all';
    if (opts.mode === 'all' && opts.keepFilter !== true) {
      // keep filters when clicking around? reset on explicit nav
      S.vaultFilter = null; S.folderFilter = null;
    }
    S.itemQuery = '';
  }
  if (page === 'watchtower') S.watchFilter = opts.filter || null;
  render({ resetScroll: true });
  if (opts.open === 'new' && typeof openRuleModal === 'function') openRuleModal(null);
}
function openItemInList(id) {
  S.page = 'items'; S.mode = 'all'; S.itemQuery = ''; S.vaultFilter = null; S.folderFilter = null; S.selectedItemId = id; S.modal = null;
  render({ resetScroll: true });
}

let lastPageForScroll = null;
/* Last HTML of each shell part. Code that edits one of these parts in place must clear its entry. */
const renderCache = { side: null, top: null, over: null };
/* Any change to the sidebar, top bar, or overlays that render() did not make (a dropdown
   opening, an in-place update of a field) clears that part's cache, so the next render
   rebuilds it from state. render() drops its own records with takeRecords(). */
let shellObserver = null, observedShell = null;
/* Patches an element to match new HTML: same tags keep their nodes and only attributes and
   text change; a different shape replaces that subtree. On navigation only the active
   sidebar row changes, so this avoids a full window layout. */
const morphTemplate = document.createElement('template');
function morphTo(el, html) {
  morphTemplate.innerHTML = html.trim();
  const next = morphTemplate.content.firstElementChild;
  if (!next) return;
  morphNode(el, next);
}
const MORPH_STATE_ATTRS = new Set(['data-settled', 'data-page-enter']);
function dataIdentity(el) {
  let key = '';
  const at = el.attributes;
  for (let i = 0; i < at.length; i++) {
    const n = at[i].name;
    if (n.startsWith('data-') && !MORPH_STATE_ATTRS.has(n)) key += n + '=' + at[i].value + ';';
  }
  return key;
}
function morphChildren(el, html) {
  morphTemplate.innerHTML = html;
  const next = morphTemplate.content;
  const ac = el.childNodes, bc = next.childNodes;
  if (ac.length !== bc.length) { el.replaceChildren(...Array.from(bc)); return; }
  const pairs = [];
  for (let i = 0; i < ac.length; i++) pairs.push([ac[i], bc[i]]);
  for (const [x, y] of pairs) morphNode(x, y);
}
function morphNode(a, b) {
  if (a.nodeType !== b.nodeType || a.nodeName !== b.nodeName) { a.replaceWith(b); return; }
  if (a.nodeType === 3 || a.nodeType === 8) { if (a.nodeValue !== b.nodeValue) a.nodeValue = b.nodeValue; return; }
  // A node is patched only while it stands for the same thing. When an identity attribute
  // (data-id, data-key, data-action, ...) differs, it is replaced, so a handler that still
  // holds the old node can never act on a different item.
  if (a.nodeType === 1 && dataIdentity(a) !== dataIdentity(b)) { a.replaceWith(b); return; }
  // Decorations other code adds (the ink dust canvas and its class) survive a patch.
  const inked = a.classList && a.classList.contains('ov-inked');
  if (inked) b.classList.add('ov-inked');
  const ba = b.attributes;
  for (let i = 0; i < ba.length; i++) { const at = ba[i]; if (a.getAttribute(at.name) !== at.value) a.setAttribute(at.name, at.value); }
  const aa = a.attributes;
  for (let i = aa.length - 1; i >= 0; i--) { const n = aa[i].name; if (!b.hasAttribute(n)) a.removeAttribute(n); }
  if (a.nodeName === 'INPUT') {
    const v = b.getAttribute('value') || '';
    if (a.type === 'checkbox' || a.type === 'radio') { if (a.checked !== b.hasAttribute('checked')) a.checked = b.hasAttribute('checked'); }
    else if (a.value !== v) a.value = v;
  } else if (a.nodeName === 'TEXTAREA') {
    if (a.value !== b.textContent) a.value = b.textContent;
    return;
  }
  const ac = inked ? Array.from(a.childNodes).filter(n => !(n.classList && n.classList.contains('ov-ink'))) : a.childNodes;
  const bc = b.childNodes;
  if (ac.length !== bc.length) {
    if (inked) { a.replaceChildren(...Array.from(bc)); a.classList.remove('ov-inked'); return; }
    a.replaceChildren(...Array.from(bc)); return;
  }
  const pairs = [];
  for (let i = 0; i < ac.length; i++) pairs.push([ac[i], bc[i]]);
  for (const [x, y] of pairs) morphNode(x, y);
}
function shellRegion(node) {
  const el = node && (node.nodeType === 1 ? node : node.parentElement);
  if (!el) return null;
  if (el.closest('[data-overlays]')) return 'over';
  if (el.closest('aside')) return 'side';
  if (el.closest('[data-panel] > header')) return 'top';
  return null;
}
const observedParts = [null, null, null];
function watchShell(shell) {
  if (!shell) return;
  if (!shellObserver) shellObserver = new MutationObserver(records => {
    for (const r of records) { const k = shellRegion(r.target); if (k) renderCache[k] = null; }
  });
  // Only the three cached parts are watched. The page is rebuilt on every render, and its
  // live updates (one-time codes, list growth) must not cost observer work.
  const parts = [shell.querySelector(':scope > aside'), shell.querySelector(':scope > [data-panel] > header'), shell.querySelector(':scope > [data-overlays]')];
  if (parts.every((p, i) => p === observedParts[i])) return;
  shellObserver.disconnect();
  for (let i = 0; i < 3; i++) { observedParts[i] = parts[i]; if (parts[i]) shellObserver.observe(parts[i], { subtree: true, childList: true, attributes: true, characterData: true }); }
  observedShell = shell;
}
function settleShellRecords() { if (shellObserver) shellObserver.takeRecords(); }
/* Entrance animations play once. render() rebuilds the DOM, so an element that was
   already on screen is marked settled and skips its entrance animation. */
const ANIMATED = '.ov-modal, .ov-modal-overlay, .ov-dd-menu, .ov-pop-menu, .ov-palette, .ov-palette-overlay, .ov-score-hero';
function animatedKey(el, index) { return (el.className.split(' ').find(c => c.startsWith('ov-')) || 'x') + ':' + (el.id || index); }
function animatedKeys(root) {
  const keys = new Set();
  root.querySelectorAll(ANIMATED).forEach((el, i) => keys.add(animatedKey(el, i)));
  return keys;
}
function settleAnimated(root, before) {
  root.querySelectorAll(ANIMATED).forEach((el, i) => { if (before.has(animatedKey(el, i))) el.setAttribute('data-settled', ''); });
}

function render(opts = {}) {
  if (!S.snap) return;
  // First run: the onboarding owns the window until it is finished.
  if (S.snap.phase === 'setup' && !S.onboarding && typeof obStart === 'function') obStart();
  if (S.onboarding && S.snap.phase === 'locked') { S.onboarding = null; obRendered = null; }
  if (S.onboarding) { renderOnboarding(); return; }
  if (S.snap.phase !== 'unlocked') {
    S.lastRenderPage = null;
    renderAuth();
    return;
  }
  const app = document.getElementById('app');
  const active = document.activeElement;
  const focusId = active && active.id && app.contains(active) ? active.id : null;
  let selStart = null, selEnd = null;
  if (focusId) { try { selStart = active.selectionStart; selEnd = active.selectionEnd; } catch (e) {} }
  const oldMain = document.querySelector('main[data-page-shell]');
  const oldScroll = oldMain && !opts.resetScroll && lastPageForScroll === S.page ? oldMain.scrollTop : 0;
  lastPageForScroll = S.page;

  const settledBefore = animatedKeys(app);
  // The entrance key includes the Settings tab and the item view, so those switches animate too.
  const enterKey = pageKey() + (S.page === 'items' ? ':' + (S.mode || 'all') : '');
  const pageChanged = S.lastRenderPage !== enterKey;
  S.lastRenderPage = enterKey;
  if (pageChanged) S.pageEnterAt = performance.now();
  const enterElapsed = performance.now() - (S.pageEnterAt || 0);
  const modal = modalHTML ? modalHTML() : '';
  const pageBody = pageHTML ? pageHTML() : '';
  const shellClass = `relative flex h-dvh gap-2 overflow-hidden bg-[var(--v2-background-bg-deep)] p-2 max-md:flex-col max-md:gap-0 max-md:p-1 ${S.sidebarHidden ? 'ov-sidebar-collapsed' : ''}`;
  const sideStr = sidebarHTML();
  const topStr = topbarHTML(pageTitle());
  const overStr = accountMenuHTML() + paletteHTML() + modal + (typeof agentPromptHTML === 'function' ? agentPromptHTML() : '');
  const shell = app.querySelector(':scope > [data-shell]');
  if (!shell) {
    app.innerHTML = `
    <div data-shell class="${shellClass}">
      <div aria-hidden="true" class="ov-shell-glow pointer-events-none absolute bottom-0 start-0 h-[240px] w-[560px] rtl:-scale-x-100 bg-[radial-gradient(ellipse_300px_240px_at_112px_100%,color-mix(in_srgb,var(--v2-blue-600)_38%,transparent)_0%,color-mix(in_srgb,var(--v2-blue-600)_10%,transparent)_55%,transparent_100%)]"></div>
      ${sideStr}
      <div data-panel class="relative flex min-h-0 min-w-0 w-full flex-1 flex-col overflow-hidden rounded-t-[10px] rounded-b-[14px] supports-[font:-apple-system-body]:rounded-b-[18px] bg-background shadow-[var(--v2-elevation-raised)] max-md:peer-aria-expanded:hidden">
        ${topStr}
        <div class="flex min-h-0 min-w-0 w-full flex-1 flex-col">
          <main class="console-scroll-gutter relative m-0 min-h-0 min-w-0 w-full max-w-none flex-1 self-stretch overflow-y-auto outline-none [scrollbar-width:none] [&::-webkit-scrollbar]:hidden" data-page-shell>${pageBody}</main>
        </div>
      </div>
      <div data-overlays style="display:contents">${overStr}</div>
    </div>`;
  } else {
    // Only the parts that changed are rebuilt. Style and layout of the new DOM is most of the
    // cost of a render, so an unchanged sidebar or top bar is kept as it is.
    if (shell.className !== shellClass) shell.className = shellClass;
    if (sideStr !== renderCache.side) { const el = shell.querySelector(':scope > aside'); if (el) morphTo(el, sideStr); }
    if (topStr !== renderCache.top) { const el = shell.querySelector(':scope > [data-panel] > header'); if (el) morphTo(el, topStr); }
    const mainEl = shell.querySelector('main[data-page-shell]');
    // A new page is built fresh, so its entrance animation runs. The same page is patched in place.
    if (pageChanged || opts.resetScroll) mainEl.innerHTML = pageBody;
    else morphChildren(mainEl, pageBody);
    if (overStr !== renderCache.over) shell.querySelector(':scope > [data-overlays]').innerHTML = overStr;
  }
  renderCache.side = sideStr; renderCache.top = topStr; renderCache.over = overStr;
  watchShell(app.querySelector(':scope > [data-shell]'));
  settleAnimated(app, settledBefore);
  placeAccountMenu();
  const newMain = document.querySelector('main[data-page-shell]');
  if (newMain) {
    newMain.scrollTop = oldScroll;
    // A re-render during the entrance (data arriving, a scan finishing) continues the animation
    // from where it is, so the page does not jump back or snap.
    // Patched elements keep their running animation; only a rebuilt page needs the offset.
    if (pageChanged) {
      newMain.setAttribute('data-page-enter', '');
      newMain.style.removeProperty('--ov-enter-delay');
    } else if (enterElapsed < 320) {
      newMain.setAttribute('data-page-enter', '');
      if (opts.resetScroll) newMain.style.setProperty('--ov-enter-delay', `-${Math.round(enterElapsed)}ms`);
    } else {
      newMain.removeAttribute('data-page-enter');
      newMain.style.removeProperty('--ov-enter-delay');
    }
  }
  if (focusId) {
    const el = document.getElementById(focusId);
    if (el) {
      try {
        el.focus({ preventScroll: true });
        if (selStart != null && typeof el.setSelectionRange === 'function') el.setSelectionRange(selStart, selEnd == null ? selStart : selEnd);
      } catch (e) {}
    }
  }
  if (copiedKey) applyCopied(false);
  settleShellRecords();
  if (afterRender) afterRender();
}

/* ---------- Action handlers registry (pages.js adds to it) ---------- */
const ACTIONS = {};
function onAction(name, fn) { ACTIONS[name] = fn; }

/* Core actions */
onAction('toggle-sidebar', () => { S.sidebarHidden = !S.sidebarHidden; render(); });
onAction('toggle-group', el => {
  const group = el.dataset.group;
  if (group === 'watch' && S.page !== 'watchtower') { S.expanded.watch = true; S.page = 'watchtower'; S.watchFilter = null; S.modal = null; render({ resetScroll: true }); return; }
  if (group === 'api' && !['tokens', 'activity', 'rules', 'mcp', 'audit'].includes(S.page)) { S.expanded.api = true; S.page = 'tokens'; S.modal = null; render({ resetScroll: true }); return; }
  if (group === 'settings' && S.page !== 'settings') { S.expanded.settings = true; S.page = 'settings'; S.settingsTab = 'workspace'; S.modal = null; render({ resetScroll: true }); return; }
  S.expanded[group] = !S.expanded[group];
  render();
});
onAction('account-menu', () => { S.menus.account = !S.menus.account; render(); });
/* The account menu opens just below the sidebar account button. */
function placeAccountMenu() {
  const menu = document.querySelector('[data-account-menu]');
  const trigger = document.querySelector('aside [data-action="account-menu"]');
  if (!menu || !trigger) return;
  const r = trigger.getBoundingClientRect();
  menu.style.top = Math.round(r.bottom + 6) + 'px';
  menu.style.left = Math.round(r.left) + 'px';
}
onAction('open-palette', () => { S.commandOpen = true; S.commandQuery = ''; S.commandActive = 0; render(); setTimeout(() => { const i = document.getElementById('ov-palette-input'); if (i) i.focus(); }, 20); });
onAction('close-palette', () => { S.commandOpen = false; S.commandQuery = ''; render(); });
onAction('palette-pick', el => pickPalette(Number(el.dataset.index)));
onAction('nav', el => {
  const page = el.dataset.page;
  const opts = {};
  if (el.dataset.mode) opts.mode = el.dataset.mode;
  if (el.dataset.filter) opts.filter = el.dataset.filter;
  if (el.dataset.tab) opts.tab = el.dataset.tab;
  go(page, opts);
});
onAction('lock', () => lockVault());
onAction('toggle-vis', el => {
  const input = document.getElementById(el.dataset.target);
  if (!input) return;
  const show = input.type === 'password';
  input.type = show ? 'text' : 'password';
  el.innerHTML = icon(show ? 'outline-eye-slash' : 'eye', 14);
  el.title = show ? 'Hide password' : 'Show password';
});
onAction('do-setup', () => doSetup());
onAction('do-unlock', () => doUnlock());

async function lockVault() {
  const res = await call('lock');
  if (res.snapshot) S.snap = res.snapshot;
  S.modal = null; S.editor = null; S.commandOpen = false; S.menus.account = false;
  S.revealed = new Set(); S.revealedValues = {}; S.genRevealed = {}; S.agentPrompt = null; S.recovery = null; S.recoveryCode = null; S.recoveryFormOpen = null; S.share = null; S.shareImport = null; S.travel = null; S.ruleDraft = null; S.importPreview = null;
  render();
}
async function panicLock() {
  const res = await call('panicLock');
  if (res.snapshot) S.snap = res.snapshot;
  S.modal = null; S.editor = null; S.commandOpen = false; S.menus.account = false;
  S.revealed = new Set(); S.revealedValues = {}; S.genRevealed = {}; S.agentPrompt = null; S.recovery = null; S.recoveryCode = null; S.recoveryFormOpen = null; S.share = null; S.shareImport = null; S.travel = null; S.ruleDraft = null; S.importPreview = null;
  render();
  toast('Vault locked and all agent sessions ended', 'lock');
}
async function copyViaBridge(value, label, itemId) {
  if (!value) return;
  const res = await call('copySecret', { value, label, itemId: itemId || '' });
  if (res.snapshot) S.snap = res.snapshot;
  if (res.ok === false) { toast(res.error || 'Could not copy', 'circle-exclamation'); return; }
  render();
  if (lastCopyEl) { markCopied(lastCopyEl); lastCopyEl = null; }
  toast('Copied ' + label.toLowerCase(), 'copy');
}
async function copyStoredField(itemId, key, label) {
  const res = await call('copySecret', { itemId, key, label: label || 'value' });
  if (res.snapshot) S.snap = res.snapshot;
  if (res.ok === false) { toast(res.error || 'Could not copy', 'circle-exclamation'); return; }
  render();
  if (lastCopyEl) { markCopied(lastCopyEl); lastCopyEl = null; }
  toast('Copied ' + (label || 'value').toLowerCase(), 'copy');
}

/* ---------- Global events ---------- */

let lastTouchSent = 0;
function reportActivity() {
  const now = Date.now();
  if (now - lastTouchSent < 15000) return;
  lastTouchSent = now;
  if (S.snap && S.snap.phase === 'unlocked') call('touch');
}

document.addEventListener('click', async (e) => {
  reportActivity();
  const actionEl = e.target.closest('[data-action]');
  if (actionEl) {
    const action = actionEl.dataset.action;
    // Backdrops close only when the click lands on the backdrop itself.
    if ((action === 'close-palette' || action === 'overlay-close') && e.target !== actionEl) {
      return;
    }
    if (actionEl.tagName === 'A') e.preventDefault();
    trackAction(actionEl, action);
    if (action === 'toggle-dd') {
      e.preventDefault();
      const dd = actionEl.closest('.ov-dd');
      const wasOpen = dd.classList.contains('open');
      document.querySelectorAll('.ov-dd.open').forEach(x => x.classList.remove('open'));
      if (!wasOpen) dd.classList.add('open');
      return;
    }
    if (ACTIONS[action]) {
      e.preventDefault();
      if (action.startsWith('copy')) lastCopyEl = actionEl;
      ACTIONS[action](actionEl, e);
      return;
    }
  }
  // Close open dropdowns if click lands outside.
  const insideDD = e.target.closest('.ov-dd');
  if (!insideDD) document.querySelectorAll('.ov-dd.open').forEach(x => x.classList.remove('open'));
  if (S.menus.account && !e.target.closest('.ov-pop-menu') && !e.target.closest('[data-action="account-menu"]')) {
    S.menus.account = false;
    render();
  }
});

document.addEventListener('input', (e) => {
  const t = e.target;
  if (t.id === 'ov-setup-password' || t.id === 'ov-setup-confirm') {
    updateAuthInputs();
  } else if (t.id === 'ov-unlock-password') {
    setAuthError('');
  } else if (t.id === 'ov-palette-input') {
    S.commandQuery = t.value;
    S.commandActive = 0;
    updatePaletteResults();
  } else if (t.id === 'ov-item-filter') {
    S.itemQuery = t.value;
    if (typeof updateItemsFilter === 'function') updateItemsFilter();
  } else if (t.id === 'ov-gen-length' || t.id === 'ov-gen-words' || t.id === 'ov-gen-pin' || t.id === 'ov-gen-rules-length') {
    if (typeof handleGeneratorSlider === 'function') handleGeneratorSlider(t.id, Number(t.value));
  }
});

document.addEventListener('keydown', (e) => {
  reportActivity();
  const active = document.activeElement;
  const typing = active && (active.tagName === 'INPUT' || active.tagName === 'TEXTAREA');

  if ((e.metaKey || e.ctrlKey) && e.key.toLowerCase() === 'k') {
    if (S.snap && S.snap.phase === 'unlocked' && !S.modal) {
      e.preventDefault();
      S.commandOpen = !S.commandOpen;
      if (S.commandOpen) track('shortcut:command-palette');
      S.commandQuery = ''; S.commandActive = 0;
      render();
      if (S.commandOpen) setTimeout(() => { const i = document.getElementById('ov-palette-input'); if (i) i.focus(); }, 20);
    }
    return;
  }
  if (e.key === 'Escape') {
    if (S.commandOpen) { S.commandOpen = false; S.commandQuery = ''; render(); return; }
    if (S.menus.account) { S.menus.account = false; render(); return; }
    if (S.modal) { closeModal(); return; }
    document.querySelectorAll('.ov-dd.open').forEach(x => x.classList.remove('open'));
    return;
  }
  if (S.commandOpen && ['ArrowDown', 'ArrowUp', 'Enter'].includes(e.key)) {
    const results = paletteResults();
    if (e.key === 'ArrowDown') { e.preventDefault(); S.commandActive = Math.min(results.length - 1, S.commandActive + 1); updatePaletteResults(); }
    else if (e.key === 'ArrowUp') { e.preventDefault(); S.commandActive = Math.max(0, S.commandActive - 1); updatePaletteResults(); }
    else if (e.key === 'Enter') { e.preventDefault(); track('palette:pick'); pickPalette(S.commandActive); }
    return;
  }
  if (e.key === 'Enter' && typing) {
    if (active.id === 'ov-setup-password' || active.id === 'ov-setup-confirm') { e.preventDefault(); if (active.id === 'ov-setup-password') { const c = document.getElementById('ov-setup-confirm'); if (c) c.focus(); } else doSetup(); }
    else if (active.id === 'ov-unlock-password' || active.id === 'ov-unlock-secret') { e.preventDefault(); doUnlock(); }
  }
  if ((e.metaKey || e.ctrlKey) && e.shiftKey && e.key.toLowerCase() === 'l' && S.snap && S.snap.phase === 'unlocked') {
    e.preventDefault();
    track('shortcut:lock');
    lockVault();
  }
});

/* ---------- TOTP live update ---------- */
let totpBusy = false;
async function updateTOTPElements() {
  if (totpBusy || !S.snap || S.snap.phase !== 'unlocked') return;
  const els = Array.from(document.querySelectorAll('[data-totp-item]'));
  if (!els.length) return;
  totpBusy = true;
  for (const el of els) {
    const res = await call('totp', { itemId: el.dataset.totpItem });
    if (!res || !res.ok) continue;
    const code = res.code || '';
    const text = code.length === 6 ? code.slice(0, 3) + ' ' + code.slice(3) : code.length === 8 ? code.slice(0, 4) + ' ' + code.slice(4) : code;
    const codeEl = el.querySelector('.ov-totp-code');
    const secsEl = el.querySelector('.ov-totp-secs');
    const ring = el.querySelector('.ov-totp-ring .fg');
    const period = Math.max(1, Number(res.period) || 30);
    if (codeEl) codeEl.textContent = text || '—';
    if (secsEl) secsEl.textContent = res.remaining + 's';
    if (ring) {
      const C = 2 * Math.PI * 8;
      ring.style.strokeDasharray = `${C * Math.max(0, Math.min(period, res.remaining)) / period} ${C}`;
    }
  }
  totpBusy = false;
}
setInterval(updateTOTPElements, 1000);

// Debug-only page jump. Waits for the first snapshot instead of rendering without data.
window.__ovDevNavigate = function (page, opts, tries) {
  if (!S.snap || S.snap.phase !== 'unlocked') {
    if ((tries || 0) < 50) setTimeout(() => window.__ovDevNavigate(page, opts, (tries || 0) + 1), 100);
    return;
  }
  go(page, opts || {});
};

/* ---------- Boot ---------- */
async function boot() {
  try {
    const res = await call('bootstrap');
    if (!res.ok) throw new Error(res.error || 'Could not load the vault.');
    S.snap = res.snapshot;
    render();
    if (S.snap.phase === 'setup') {
      const el = document.getElementById('ov-setup-password');
      if (el) setTimeout(() => el.focus(), 50);
    }
  } catch (err) {
    const app = document.getElementById('app');
    if (app) app.innerHTML = `<div class="ov-auth"><div class="ov-auth-card"><h1>OpenPassword</h1><p class="ov-auth-sub">${esc(err && err.message ? err.message : 'Could not start OpenPassword.')}</p></div></div>`;
  }
}
if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', boot); else boot();
