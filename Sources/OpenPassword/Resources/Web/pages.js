'use strict';

/* =========================================================================
   OpenPassword pages, modals and interactions
   ========================================================================= */

/* ---------- Shared markup helpers ---------- */

function pageHeadHTML(title, subtitle, actions = '') {
  return `<div class="ov-page-head"><div><h1 class="ov-h1">${esc(title)}</h1><p class="ov-sub">${subtitle}</p></div>${actions ? `<div class="ov-head-actions">${actions}</div>` : ''}</div>`;
}
function emptyStateHTML(symbol, title, text, actionHTML = '') {
  return `<div class="ov-empty"><div class="ov-empty-icon"><span class="ov-empty-halo" aria-hidden="true"></span>${icon(symbol, 22)}</div><strong>${esc(title)}</strong><p>${esc(text)}</p>${actionHTML ? `<div class="ov-empty-actions">${actionHTML}</div>` : ''}</div>`;
}
/* Empty table body: a plain string stays a one-line row, an object becomes a full empty state. */
function dtEmptyHTML(empty) {
  if (empty && typeof empty === 'object') return emptyStateHTML(empty.icon || 'info', empty.title || '', empty.text || '', empty.action || '');
  return empty || 'Nothing here yet.';
}
function segHTML(options, current, action, opts = {}) {
  return `<div class="ov-seg" role="tablist">${options.map(([value, label]) => {
    const sel = String(value) === String(current);
    return `<button type="button" role="tab" aria-selected="${sel}" class="${sel ? 'selected' : ''}" data-action="${action}" data-value="${esc(value)}">${esc(label)}</button>`;
  }).join('')}</div>`;
}
function ddOptionHTML(label, action, data = {}, opts = {}) {
  const attrs = Object.entries(data).map(([k, v]) => ` data-${esc(k)}="${esc(v)}"`).join('');
  const copy = opts.sub ? `<strong>${esc(label)}</strong><span>${esc(opts.sub)}</span>` : esc(label);
  return `<button type="button" class="ov-dd-option ${opts.selected ? 'selected' : ''} ${opts.danger ? 'ov-dd-danger' : ''} ${opts.sub ? 'ov-dd-with-sub' : ''}" data-action="${action}"${attrs}>${icon('check', 12, 'ov-dd-check')}<span class="ov-dd-copy">${copy}</span></button>`;
}
function dropdownHTML(id, label, iconName, optionsHTML, opts = {}) {
  return `<div class="ov-dd ${opts.block === false ? '' : 'ov-dd-block'}" data-dd="${esc(id)}">
    <button type="button" class="ov-dd-trigger ${opts.sm ? 'ov-dd-sm' : ''}" data-action="toggle-dd" aria-haspopup="listbox">
      ${iconName ? `<span class="ov-dd-leading">${icon(iconName, 14)}</span>` : ''}<span class="ov-dd-value">${esc(label)}</span>${icon('chevron-down', 13, 'ov-dd-caret')}
    </button>
    <div class="ov-dd-menu ${opts.menuClass || ''}" role="listbox">${optionsHTML}</div>
  </div>`;
}
/* OpenCode Console switch (data-component="switch", compact): markup from the live console. */
function switchHTML(action, data, on, label = '') {
  const attrs = Object.entries(data || {}).map(([k, v]) => ` data-${esc(k)}="${esc(v)}"`).join('');
  const c = on ? ' data-checked=""' : '';
  return `<button type="button" role="switch" aria-checked="${on ? 'true' : 'false'}" aria-label="${esc(label)}" data-component="switch" data-appearance="compact" data-console-toggle-label="hidden"${c} data-action="${action}"${attrs}><span data-slot="switch-label" class="sr-only"${c}>${esc(label)}</span><div data-slot="switch-control"${c}><div data-slot="switch-thumb"${c}></div></div></button>`;
}
function switchRowHTML({ title, subtitle, action, data, on }) {
  return `<div class="ov-switch-row"><div class="ov-switch-copy"><strong>${esc(title)}</strong><span>${esc(subtitle)}</span></div>${switchHTML(action, data, on, title)}</div>`;
}
function masked(value) { return '•'.repeat(Math.min(Math.max((value || '').length, 8), 16)); }
function progressBarsHTML(level) {
  let s = '';
  for (let i = 0; i < 4; i++) s += `<i class="${i < level ? 'on' : ''}"></i>`;
  return s;
}

/* ---------- Console data table (OpenCode Console logs/requests recipe) ---------- */

function dtHTML(columns, rows, opts = {}) {
  const head = columns.map(c => `<th class="${c.end ? 'ov-dt-end' : ''}" style="${c.min ? 'min-width:' + c.min : ''}">${esc(c.label)}</th>`).join('');
  const body = rows.length
    ? rows.map(r => `<tr${r.action ? ` data-action="${esc(r.action)}"` + Object.entries(r.data || {}).map(([k, v]) => ` data-${esc(k)}="${esc(v)}"`).join('') : ''}>${r.cells.map((cell, i) => `<td class="${columns[i] && columns[i].end ? 'ov-dt-end' : ''} ${columns[i] && columns[i].strong ? 'ov-dt-strong' : ''}">${cell}</td>`).join('')}</tr>`).join('')
    : `<tr class="ov-dt-empty${opts.empty && typeof opts.empty === 'object' ? ' ov-dt-empty-rich' : ''}"><td colspan="${columns.length}">${dtEmptyHTML(opts.empty)}</td></tr>`;
  return `<div class="ov-dt-wrap"><div class="ov-dt-scroll"><table class="ov-dt"><thead><tr>${head}</tr></thead><tbody>${body}</tbody></table></div></div>`;
}
function dtStatus(kind, label) {
  return `<span class="ov-dt-status" data-kind="${esc(kind)}"><i></i>${esc(label)}</span>`;
}
function dtTime(ms) {
  const d = new Date(Number(ms));
  const t = d.toLocaleString('en-US', { month: 'short', day: 'numeric', hour: '2-digit', minute: '2-digit', second: '2-digit', hour12: false });
  return `<time title="${esc(absTime(ms))}">${esc(t)}</time>`;
}
function dtTwoLine(main, sub) {
  return `<div class="ov-dt-two"><span class="ov-dt-main">${main}</span>${sub ? `<span class="ov-dt-sub" title="${String(sub).replace(/<[^>]*>/g, '')}">${sub}</span>` : ''}</div>`;
}
function consoleHeadHTML(title, subtitle, actions = '') {
  return `<div class="ov-chead"><div class="ov-chead-copy"><h1>${esc(title)}</h1><p>${subtitle}</p></div>${actions ? `<div class="ov-chead-actions">${actions}</div>` : ''}</div>`;
}
function selectChipsHTML(options, current, action) {
  return `<div class="ov-seg" role="tablist">${options.map(([value, label]) => `<button type="button" role="tab" aria-selected="${String(value) === String(current)}" class="${String(value) === String(current) ? 'selected' : ''}" data-action="${action}" data-filter="${esc(value)}">${esc(label)}</button>`).join('')}</div>`;
}
function outcomeStatus(outcome) {
  const o = String(outcome || 'allowed');
  const label = o.charAt(0).toUpperCase() + o.slice(1);
  if (o === 'allowed') return dtStatus('success', 'Allowed');
  if (['denied', 'blocked', 'failed', 'warning'].includes(o)) return dtStatus('danger', label);
  // Unknown or new outcomes never show as success.
  return dtStatus('warning', label);
}
function actorCell(ev) {
  const agent = ev.actorKind === 'agent';
  const name = String(ev.actor || '').replace(/^Agent · /, '');
  const initial = (name.trim().charAt(0) || '?').toUpperCase();
  return `<span class="ov-dt-actor"><span class="ov-dt-avatar" data-agent="${agent}">${agent ? icon('ov-icon-api', 12) : esc(initial)}</span><span>${esc(name)}</span>${agent ? '<span class="ov-dt-kind">Agent</span>' : ''}</span>`;
}

/* ---------- Site icons (monogram tiles, no bundled brand logos) ---------- */

const HOST_ALIASES = {
  'console.hetzner.cloud': 'hetzner.com',
  'console.aws.amazon.com': 'aws.amazon.com',
  'appleid.apple.com': 'apple.com',
  'accounts.google.com': 'google.com',
  'www.google.com': 'google.com',
  'www.notion.so': 'notion.so',
  'api.openai.com': 'openai.com',
  'api.stripe.com': 'stripe.com',
  'api.cloudflare.com': 'cloudflare.com',
  'api.datadoghq.eu': 'datadoghq.com',
  'api.datadoghq.com': 'datadoghq.com',
  'twitter.com': 'x.com',
  'www.github.com': 'github.com',
  'github.com': 'github.com'
};
function hostOf(value) {
  try {
    let s = String(value || '').trim();
    if (!s) return '';
    if (!/^[a-z][a-z0-9+.-]*:\/\//i.test(s)) s = 'https://' + s;
    const u = new URL(s);
    return (u.hostname || '').replace(/^www\./i, '').toLowerCase();
  } catch (e) { return ''; }
}
function itemHost(item) {
  const candidates = (item.urls || []).concat(item.apiBaseURL ? [item.apiBaseURL] : []);
  for (const candidate of candidates) {
    const h = hostOf(candidate);
    if (h) return HOST_ALIASES[h] || h;
  }
  return '';
}
function siteMonogram(host) {
  const parts = host.split('.').filter(Boolean);
  const name = parts.length > 1 ? parts[parts.length - 2] : (parts[0] || '');
  const ch = (name.match(/[a-z0-9]/i) || ['•'])[0].toUpperCase();
  let h = 0;
  for (let i = 0; i < host.length; i++) h = (h * 31 + host.charCodeAt(i)) >>> 0;
  return { ch, hue: 195 + (h % 40) };
}
function itemLogoHTML(item, sizeClass = '') {
  const host = itemHost(item);
  if (!host) return typeIcon(item.type, sizeClass);
  // Icons are local only. No domain or item metadata leaves this Mac to look up a favicon.
  const m = siteMonogram(host);
  return `<span class="ov-type-icon ov-mono ${sizeClass}" style="--mono-h:${m.hue}" aria-hidden="true">${esc(m.ch)}</span>`;
}

/* ---------- Vault / item helpers ---------- */

function vaultSymbolIcon(symbol) {
  if (!symbol) return 'folder';
  if (symbol.indexOf('server') >= 0) return 'server';
  if (symbol.indexOf('person') >= 0) return 'ov-icon-users';
  if (symbol.indexOf('vault') >= 0 || symbol.indexOf('lock') >= 0) return 'lock';
  return 'folder';
}
function vaultIcon(vault, sizeClass = '') {
  const px = sizeClass === 'ov-type-icon-lg' ? 20 : sizeClass === 'ov-type-icon-sm' ? 12 : 14;
  return `<span class="ov-type-icon ${sizeClass}" style="--tint:#${esc(vault ? vault.tintHex : 'aeaeae')}">${icon(vaultSymbolIcon(vault ? vault.symbol : ''), px)}</span>`;
}
function memberRoleDescription(role) {
  return { owner: 'Full control of the workspace', admin: 'Manage members, vaults and sharing', member: 'Create and edit items in shared vaults', viewer: 'View and copy items only' }[role] || '';
}
function vRoleLabel(role) { return VAULT_ROLE[role] || role || 'No access'; }
function vaultShares(vault) {
  return (vault && vault.shares ? vault.shares : []).map(sh => ({ share: sh, member: memberById(sh.memberID) })).filter(x => x.member);
}
function sharesForMember(memberId) {
  return vaults().filter(v => v.shares && v.shares.some(s => s.memberID === memberId));
}
function tokenScopeText(token) {
  if (!token.vaultIDs || token.vaultIDs.length === 0) return 'All vaults';
  const names = token.vaultIDs.map(id => vaultById(id)).filter(Boolean).map(v => v.name);
  if (!names.length) return 'No vaults';
  return names.length === 1 ? names[0] : names.join(', ');
}
function sharingText(share, member) {
  return `<span class="ov-share-chip">${avatar(initialsOf(member ? member.name : '?'), member ? member.colorHex : 'aeaeae', 18)}<span>${esc(member ? member.name : 'Unknown')}</span><span class="ov-faint">·</span><span class="ov-role" style="color:#${esc(vaultTint(share.vaultID))}">${esc(vRoleLabel(share.role))}</span></span>`;
}

function itemPassword(item) { return PASSWORD_TYPES.includes(item.type) ? (item.password || '') : item.type === 'apiKey' ? (item.apiKeySecret || '') : item.type === 'sshKey' ? (item.sshPrivateKey || '') : ''; }
function itemSecretLabel(item) { return item.type === 'apiKey' ? 'API key' : item.type === 'sshKey' ? 'private key' : item.type === 'softwareLicense' ? 'license key' : 'password'; }
function extraRows(item, row) {
  (TYPE_EXTRA[item.type] || []).forEach(f => {
    const key = 'extra:' + f.key;
    if (f.secret) {
      const len = (item.extraSecret || {})[f.key];
      if (len) row(key, f.label, { secret: true, mono: !!f.mono, copyLabel: f.label.toLowerCase(), displayLength: len });
    } else {
      const v = (item.extra || {})[f.key];
      if (v) row(key, f.label, { value: v, mono: !!f.mono, copyLabel: f.label.toLowerCase() });
    }
  });
}

function itemRows(item) {
  const rows = [];
  const row = (key, label, opts = {}) => rows.push(Object.assign({ kind: 'field', key, label, value: '', secret: false, mono: false, copyLabel: label.toLowerCase(), displayLength: 12 }, opts));
  switch (item.type) {
    case 'login':
      if (item.username) row('username', 'Username', { value: item.username });
      if (item.hasPassword) row('password', 'Password', { secret: true, displayLength: item.passwordLength || 12 });
      if (item.hasTOTP) rows.push({ kind: 'totp', key: 'totp', label: 'One-time code' });
      (item.urls || []).forEach((u, i) => { if (u) row('url:' + i, 'Website', { value: u, link: u, copyLabel: 'website' }); });
      if (item.hasNotes) row('notes', 'Notes', { secret: true, displayLength: item.notesLength || 12 });
      break;
    case 'password':
      if (item.hasPassword) row('password', 'Password', { secret: true, displayLength: item.passwordLength || 12 });
      if (item.hasNotes) row('notes', 'Notes', { secret: true, displayLength: item.notesLength || 12 });
      break;
    case 'apiKey':
      if (item.hasApiKeySecret) row('apiKeySecret', 'API key', { secret: true, mono: true, copyLabel: 'API key', displayLength: item.apiKeySecretLength || 12 });
      if (item.apiKeyID) row('apiKeyID', 'Key ID', { value: item.apiKeyID, mono: true, copyLabel: 'key ID' });
      if (item.apiBaseURL) row('apiBaseURL', 'Endpoint', { value: item.apiBaseURL, mono: true, copyLabel: 'endpoint', link: item.apiBaseURL });
      if (item.environment) row('environment', 'Environment', { value: item.environment });
      if (item.hasNotes) row('notes', 'Notes', { secret: true, displayLength: item.notesLength || 12 });
      break;
    case 'secureNote':
      if (item.hasNotes) row('notes', 'Note', { secret: true, displayLength: item.notesLength || 12, copyLabel: 'note' });
      else row('notes', 'Note', { value: '', copyLabel: 'note' });
      break;
    case 'creditCard':
      if (item.cardholder) row('cardholder', 'Cardholder', { value: item.cardholder });
      if (item.hasCardNumber) row('cardNumber', 'Card number', { secret: true, mono: true, copyLabel: 'card number', displayLength: item.cardNumberLength || 16 });
      if (item.cardExpiry) row('cardExpiry', 'Expiry', { value: item.cardExpiry });
      if (item.hasCardCVV) row('cardCVV', 'Security code', { secret: true, copyLabel: 'security code', displayLength: 3 });
      if (item.hasNotes) row('notes', 'Notes', { secret: true, displayLength: item.notesLength || 12 });
      break;
    case 'identity':
      if (item.fullName) row('fullName', 'Full name', { value: item.fullName });
      if (item.email) row('email', 'Email', { value: item.email });
      if (item.phone) row('phone', 'Phone', { value: item.phone });
      if (item.address) row('address', 'Address', { value: item.address });
      if (item.hasNotes) row('notes', 'Notes', { secret: true, displayLength: item.notesLength || 12 });
      break;
    case 'sshKey':
      if (item.username) row('username', 'Username', { value: item.username });
      if (item.sshPublicKey) row('sshPublicKey', 'Public key', { value: item.sshPublicKey, mono: true, copyLabel: 'public key' });
      if (item.hasSshPrivateKey) row('sshPrivateKey', 'Private key', { secret: true, mono: true, copyLabel: 'private key', displayLength: 48 });
      if (item.hasNotes) row('notes', 'Notes', { secret: true, displayLength: item.notesLength || 12 });
      break;
    case 'wifi':
    case 'server':
    case 'database':
      extraRows(item, row);
      if (item.username) row('username', 'Username', { value: item.username });
      if (item.hasPassword) row('password', 'Password', { secret: true, displayLength: item.passwordLength || 12 });
      (item.urls || []).forEach((u, i) => { if (u) row('url:' + i, 'Website', { value: u, link: u, copyLabel: 'website' }); });
      if (item.hasNotes) row('notes', 'Notes', { secret: true, displayLength: item.notesLength || 12 });
      break;
    case 'bankAccount':
    case 'softwareLicense':
      extraRows(item, row);
      (item.urls || []).forEach((u, i) => { if (u) row('url:' + i, 'Website', { value: u, link: u, copyLabel: 'website' }); });
      if (item.hasNotes) row('notes', 'Notes', { secret: true, displayLength: item.notesLength || 12 });
      break;
    case 'document':
      if (item.hasNotes) row('notes', 'Notes', { secret: true, displayLength: item.notesLength || 12 });
      break;
  }
  (item.customFields || []).forEach(cf => {
    if (!cf.label && !cf.hasValue && !cf.value) return;
    if (cf.isSecret) row('custom:' + cf.id, cf.label || 'Field', { secret: true, mono: true, copyLabel: (cf.label || 'Field').toLowerCase(), displayLength: 12 });
    else if (cf.value) row('custom:' + cf.id, cf.label || 'Field', { value: cf.value, copyLabel: (cf.label || 'Field').toLowerCase() });
  });
  return rows;
}
function itemFieldValue(item, key) {
  if (key.indexOf('url:') === 0) return (item.urls || [])[Number(key.slice(4))] || '';
  if (key.indexOf('custom:') === 0) { const cf = (item.customFields || []).find(c => c.id === key.slice(7)); return cf ? cf.value : ''; }
  if (key.indexOf('history:') === 0) { const h = (item.passwordHistory || []).find(x => x.id === key.slice(8)); return h ? h.password : ''; }
  if (key.indexOf('extra:') === 0) return (item.extra || {})[key.slice(6)] || '';
  return item[key] != null ? String(item[key]) : '';
}

/* =========================================================================
   Pages
   ========================================================================= */

function pageHTML() {
  switch (S.page) {
    case 'home': return homeHTML();
    case 'items': return itemsPageHTML();
    case 'generator': return generatorPageHTML();
    case 'watchtower': return watchtowerPageHTML();
    case 'agents': return agentsPageHTML();
    case 'tokens': return tokensPageHTML();
    case 'activity': return activityPageHTML();
    case 'rules': return rulesPageHTML();
    case 'mcp': return mcpPageHTML();
    case 'audit': return auditPageHTML();
    case 'settings': return settingsPageHTML();
    default: return homeHTML();
  }
}

/* ---------- Items page ---------- */

function filteredItems() {
  const key = ['filtered', S.mode, S.itemQuery || '', S.vaultFilter || '', S.folderFilter || ''].join('|');
  return memo(key, computeFilteredItems);
}
function computeFilteredItems() {
  let base;
  if (S.mode === 'favorites') base = activeItems().filter(i => i.isFavorite);
  else if (S.mode === 'trash') base = trashedItems();
  else base = activeItems();
  const q = (S.itemQuery || '').trim().toLowerCase();
  let list = base.filter(i => {
    if (!q) return true;
    const hay = [i.title, i.username, (i.urls || []).join(' '), (i.tags || []).join(' '), TYPES[i.type].title, i.email, i.apiKeyID, i.fullName, folderName(i.folderID) || ''].join(' ').toLowerCase();
    return hay.includes(q);
  });
  if (S.mode === 'all') {
    if (S.vaultFilter) list = list.filter(i => i.vaultID === S.vaultFilter);
    if (S.folderFilter) list = list.filter(i => i.folderID === S.folderFilter);
  }
  return list.sort((a, b) => (searchScore(b, q) - searchScore(a, q)) || (Number(b.isPinned) - Number(a.isPinned)) || (Number(b.isFavorite) - Number(a.isFavorite)) || NAME_COLLATOR.compare(a.title, b.title));
}
function searchScore(item, q) {
  if (!q) return 0;
  const title = (item.title || '').toLowerCase();
  if (title === q) return 120;
  if (title.startsWith(q)) return 100;
  if (title.includes(q)) return 60;
  if ((item.username || '').toLowerCase().includes(q)) return 35;
  if ((item.urls || []).join(' ').toLowerCase().includes(q)) return 25;
  if ((item.tags || []).join(' ').toLowerCase().includes(q)) return 20;
  return 10;
}
function itemsSubtitle() {
  const list = filteredItems();
  if (S.mode === 'favorites') return `${plural(list.length, 'favorite item')} · Quick access to what you use most`;
  if (S.mode === 'trash') return `${plural(trashedItems().length, 'item')} · Restore them or delete them permanently`;
  const total = activeItems().length;
  const hasFilter = S.vaultFilter || S.folderFilter || (S.itemQuery || '').trim();
  if (!hasFilter) return `${plural(total, 'item')} · ${plural(vaults().length, 'vault')} · Encrypted locally`;
  return `${list.length} of ${total} items · Encrypted locally`;
}
function itemSubtitle(item) {
  if (S.mode === 'trash' && item.deletedAt) return `Deleted ${rel(item.deletedAt)} · ${vaultName(item.vaultID)}`;
  if (item.type === 'login' && item.username) return `${item.username} · ${vaultName(item.vaultID)}`;
  if (item.type === 'apiKey' && item.apiKeyID) return `${item.apiKeyID} · ${vaultName(item.vaultID)}`;
  return `${TYPES[item.type].title} · ${vaultName(item.vaultID)}`;
}
function itemListHTML(list) {
  return list.map(item => `<button type="button" class="ov-item-row ${S.selectedItemId === item.id ? 'selected' : ''}" data-action="select-item" data-id="${esc(item.id)}">
    ${itemLogoHTML(item)}
    <span class="ov-item-main"><div class="ov-item-title">${esc(item.title)}</div><div class="ov-item-sub">${esc(itemSubtitle(item))}</div></span>
    ${item.isFavorite && S.mode !== 'trash' ? icon('ov-icon-star-fill', 11, 'ov-accent-yellow') : ''}
  </button>`).join('');
}
function detailFieldRowHTML(item, row) {
  if (row.kind === 'totp') {
    return `<div class="ov-fieldrow" data-totp-item="${esc(item.id)}">
      <div class="ov-fieldrow-top"><span class="ov-fieldrow-label">${esc(row.label)}</span>${iconBtn('copy', 'copy-totp', { id: item.id }, { title: 'Copy one-time code' })}</div>
      <div class="ov-totp"><span class="ov-totp-code">• • •</span><svg class="ov-totp-ring" width="20" height="20" viewBox="0 0 20 20"><circle class="bg" cx="10" cy="10" r="8"></circle><circle class="fg" cx="10" cy="10" r="8"></circle></svg><span class="ov-totp-secs">–</span></div>
    </div>`;
  }
  const revealKey = item.id + ':' + row.key;
  const isRevealed = S.revealed.has(revealKey);
  const stored = S.revealedValues[revealKey];
  let valueHTML;
  if (row.secret && !isRevealed) {
    valueHTML = `<div class="ov-fieldrow-value ov-secret">${maskedLen(row.displayLength)}</div>`;
  } else if (row.secret) {
    valueHTML = `<div class="ov-fieldrow-value ${row.mono ? 'ov-mono' : ''} selectable ov-selectable">${stored == null ? skelHTML(150, 14) : esc(stored)}</div>`;
  } else {
    valueHTML = `<div class="ov-fieldrow-value ${row.mono ? 'ov-mono' : ''} selectable ov-selectable">${esc(row.value)}</div>`;
  }
  return `<div class="ov-fieldrow">
    <div class="ov-fieldrow-top"><span class="ov-fieldrow-label">${esc(row.label)}</span>
      ${row.link ? iconBtn('arrow-up-right', 'open-url', { url: row.link }, { title: 'Open website' }) : ''}
      ${row.secret ? iconBtn(isRevealed ? 'outline-eye-slash' : 'eye', 'reveal-field', { id: item.id, key: row.key }, { title: isRevealed ? 'Hide value' : 'Reveal value' }) : ''}
      ${row.copyLabel ? iconBtn('copy', 'copy-item', { id: item.id, key: row.key, label: row.copyLabel }, { title: 'Copy ' + row.copyLabel }) : ''}
    </div>${valueHTML}
  </div>`;
}
function detailHistoryHTML(item) {
  if (S.mode === 'trash' || !item.passwordHistory || !item.passwordHistory.length) return '';
  const entries = item.passwordHistory.slice().reverse();
  return `<div class="ov-detail-section"><span class="ov-eyebrow">Password history</span><div class="ov-inset">
    ${entries.map((entry, index) => {
      const key = 'history:' + entry.id;
      const revealKey = item.id + ':' + key;
      const isRevealed = S.revealed.has(revealKey);
      const stored = S.revealedValues[revealKey];
      const hidden = maskedLen(entry.length || 12);
      return `${index ? '<div class="ov-divider"></div>' : ''}<div class="ov-history-row">
        <div class="ov-history-main"><div class="ov-fieldrow-value ${isRevealed ? 'ov-mono' : 'ov-secret'}" style="margin-top:0">${isRevealed ? (stored == null ? skelHTML(150, 14) : esc(stored)) : hidden}</div><div class="ov-item-sub">Changed ${esc(shortDate(entry.changedAt))}</div></div>
        <div class="ov-inline">${iconBtn(isRevealed ? 'outline-eye-slash' : 'eye', 'reveal-field', { id: item.id, key }, { title: isRevealed ? 'Hide old password' : 'Reveal old password' })}${iconBtn('copy', 'copy-item', { id: item.id, key, label: 'old password' }, { title: 'Copy old password' })}</div>
      </div>`;
    }).join('')}
  </div></div>`;
}
/* Watchtower alerts for one item, with Ignore / Restore (1Password: "Ignore this alert"). */
function detailWatchtowerHTML(item) {
  if (S.mode === 'trash') return '';
  const h = health();
  const ignored = item.watchtowerIgnored || [];
  const active = Object.keys(WATCH).filter(key => (h[key] || []).includes(item.id));
  if (!active.length && !ignored.length) return '';
  const row = (key, isIgnored) => `<div class="ov-activity-row">
      <span class="ov-type-icon" style="--tint:${WATCH[key].tint}">${icon(WATCH[key].symbol, 13)}</span>
      <div class="ov-activity-main">
        <div class="ov-activity-title">${esc(WATCH[key].title)}${isIgnored ? ' ' + badge('IGNORED', 'yellow') : ''}</div>
        <div class="ov-activity-sub">${esc(isIgnored ? 'Hidden from Watchtower and the score' : watchDetail(key, item))}</div>
      </div>
      ${btn(isIgnored ? 'Restore' : 'Ignore', { action: 'watch-ignore', size: 'small', variant: 'ghost', data: { id: item.id, key, ignored: isIgnored ? '0' : '1' } })}
    </div>`;
  const rows = active.map(key => row(key, false)).concat(ignored.filter(key => WATCH[key]).map(key => row(key, true))).join('');
  return `<div class="ov-detail-section"><span class="ov-eyebrow">Watchtower</span><div class="ov-inset">${rows}</div></div>`;
}
onAction('watch-ignore', async el => {
  const res = await call('setWatchtowerIgnored', { itemId: el.dataset.id, key: el.dataset.key, ignored: el.dataset.ignored === '1' });
  if (res.snapshot) S.snap = res.snapshot;
  if (res.ok === false) { toast(res.error || 'Could not change this alert', 'circle-exclamation'); return; }
  render();
  toast(el.dataset.ignored === '1' ? 'Alert ignored' : 'Alert restored', 'check');
});
function detailActivityHTML(item) {
  const events = auditEvents().filter(ev => ev.itemID === item.id || (ev.relatedItemIDs || []).includes(item.id)).slice(0, 8);
  if (!events.length) return '';
  const rows = events.map(ev => {
    const meta = AUDIT[ev.kind] || { symbol: 'info', tint: '#aeaeae' };
    const bad = ev.outcome === 'denied' || ev.outcome === 'blocked' || ev.outcome === 'failed';
    const outcome = ev.outcome && ev.outcome !== 'allowed' ? badge(String(ev.outcome).toUpperCase(), bad ? 'red' : 'yellow') : '';
    return `<div class="ov-activity-row">
      <span class="ov-type-icon" style="--tint:${meta.tint}">${icon(meta.symbol, 13)}</span>
      <div class="ov-activity-main">
        <div class="ov-activity-title">${esc(ev.title)} ${outcome}</div>
        <div class="ov-activity-sub">${esc(ev.actor)}${ev.clientName ? ' · ' + esc(ev.clientName) : ''}${ev.reason ? ' · “' + esc(ev.reason) + '”' : ''} · ${esc(rel(ev.date))}</div>
      </div>
    </div>`;
  }).join('');
  return `<div class="ov-detail-section"><span class="ov-eyebrow">Activity</span><div class="ov-inset">${rows}</div></div>`;
}
function fileSize(n) {
  if (n < 1024) return n + ' B';
  if (n < 1024 * 1024) return (n / 1024).toFixed(n < 10240 ? 1 : 0) + ' KB';
  return (n / 1048576).toFixed(1) + ' MB';
}
function detailFilesHTML(item) {
  const files = item.attachments || [];
  if (S.mode === 'trash' && !files.length) return '';
  const rows = files.map((f, i) => `${i ? '<div class="ov-divider"></div>' : ''}<div class="ov-activity-row">
      <span class="ov-type-icon" style="--tint:#a2bcff">${icon('file-document', 13)}</span>
      <div class="ov-activity-main"><div class="ov-activity-title">${esc(f.name)}</div><div class="ov-activity-sub">${esc(fileSize(f.size))} · Added ${esc(rel(f.addedAt))} · Encrypted</div></div>
      <div class="ov-inline">${iconBtn('download', 'file-save', { id: item.id, file: f.id }, { title: 'Save a copy' })}${S.mode === 'trash' ? '' : iconBtn('trash', 'file-remove', { id: item.id, file: f.id, name: f.name }, { title: 'Remove file' })}</div>
    </div>`).join('');
  const add = S.mode === 'trash' ? '' : `<div class="ov-files-add">${btn(files.length ? 'Attach another file' : 'Attach a file', { icon: 'plus', action: 'file-add', size: 'small', variant: 'ghost', data: { id: item.id } })}<span class="ov-item-sub">Up to 25 MB. Encrypted with its own key.</span></div>`;
  if (!files.length && item.type !== 'document') return `<div class="ov-detail-section"><span class="ov-eyebrow">Files</span>${add}</div>`;
  return `<div class="ov-detail-section"><span class="ov-eyebrow">Files</span><div class="ov-inset">${rows || '<div class="ov-activity-row"><div class="ov-activity-sub">No files yet.</div></div>'}</div>${add}</div>`;
}
function detailPasskeysHTML(item) {
  const keys = item.passkeys || [];
  if (!keys.length) return '';
  const rows = keys.map((k, i) => `${i ? '<div class="ov-divider"></div>' : ''}<div class="ov-activity-row">
      <span class="ov-type-icon" style="--tint:#6bd586">${icon('lock', 13)}</span>
      <div class="ov-activity-main"><div class="ov-activity-title">Passkey for ${esc(k.rpID)}</div><div class="ov-activity-sub">${esc(k.userName || 'No user name')} · Created ${esc(shortDate(k.createdAt))}${k.lastUsedAt ? ' · Last used ' + esc(rel(k.lastUsedAt)) : ' · Never used'}</div></div>
      ${S.mode === 'trash' ? '' : iconBtn('trash', 'passkey-remove', { id: item.id, key: k.id, rp: k.rpID }, { title: 'Delete passkey' })}
    </div>`).join('');
  return `<div class="ov-detail-section"><span class="ov-eyebrow">Passkeys</span><div class="ov-inset">${rows}</div></div>`;
}
onAction('file-add', async el => {
  const res = await call('addAttachment', { itemId: el.dataset.id });
  if (res.snapshot) S.snap = res.snapshot;
  if (res.ok === false) toast(res.error || 'Could not attach the file', 'circle-exclamation');
  render();
});
onAction('file-save', async el => {
  const res = await call('saveAttachment', { itemId: el.dataset.id, attachmentId: el.dataset.file });
  if (res.ok === false) toast(res.error || 'Could not save the file', 'circle-exclamation');
});
onAction('file-remove', el => {
  const { id, file, name } = el.dataset;
  openConfirm({ title: 'Remove ' + name + '?', message: 'The encrypted file is deleted, also from the sync folder. This cannot be undone.', confirmLabel: 'Remove file', danger: true, onConfirm: async () => {
    const res = await call('removeAttachment', { itemId: id, attachmentId: file });
    if (res.snapshot) S.snap = res.snapshot;
    render();
    toast('File removed', 'trash');
  } });
});
onAction('passkey-remove', el => {
  const { id, key, rp } = el.dataset;
  openConfirm({ title: 'Delete the passkey for ' + rp + '?', message: 'You can no longer sign in to this website with this passkey. Add another sign-in method on the website first.', confirmLabel: 'Delete passkey', danger: true, onConfirm: async () => {
    const res = await call('removePasskey', { itemId: id, passkeyId: key });
    if (res.snapshot) S.snap = res.snapshot;
    render();
    toast('Passkey deleted', 'trash');
  } });
});
function detailMetadataHTML(item) {
  const folder = folderName(item.folderID);
  const tags = (item.tags || []).length ? `<div class="ov-kv" style="align-items:flex-start"><span>Tags</span><div class="ov-tags-row">${item.tags.map(tag).join('')}</div></div>` : '';
  return `<div class="ov-detail-section ov-metadata"><span class="ov-eyebrow">Details</span><div class="ov-inset">
    <div class="ov-kv"><span>Vault</span><span>${esc(vaultName(item.vaultID))}</span></div>
    ${folder ? `<div class="ov-kv"><span>Folder</span><span>${esc(folder)}</span></div>` : ''}
    ${tags}
    <div class="ov-kv"><span>Created</span><span>${esc(longDate(item.createdAt))}</span></div>
    <div class="ov-kv"><span>Updated</span><span>${esc(rel(item.updatedAt))}</span></div>
    ${item.deletedAt ? `<div class="ov-kv"><span>Deleted</span><span>${esc(rel(item.deletedAt))}</span></div>` : ''}
    <div class="ov-kv"><span>Item ID</span><span>${esc(String(item.id).slice(0, 8).toLowerCase())}…</span></div>
  </div></div>`;
}
function itemDetailHTML(item) {
  const rows = itemRows(item);
  const subtitle = [TYPES[item.type].title, vaultName(item.vaultID), folderName(item.folderID)].filter(Boolean).join(' · ');
  const agentBy = item.createdBy && String(item.createdBy).indexOf('agent:') === 0 ? String(item.createdBy).slice(6) : '';
  let actions;
  if (S.mode === 'trash') {
    actions = `${btn('Restore', { icon: 'reset', action: 'restore-item', data: { id: item.id } })}${btn('Delete', { icon: 'trash', variant: 'danger', action: 'purge-item', data: { id: item.id } })}`;
  } else {
    actions = `${iconBtn('pin', 'toggle-pinned', { id: item.id }, { title: item.isPinned ? 'Unpin item' : 'Pin item', cls: item.isPinned ? 'ov-gold' : '', size: 15 })}${iconBtn(item.isFavorite ? 'ov-icon-star-fill' : 'ov-icon-star', 'toggle-favorite', { id: item.id }, { title: item.isFavorite ? 'Remove from favorites' : 'Add to favorites', cls: item.isFavorite ? 'ov-gold' : '', size: 15 })}${iconBtn('share', 'share-item', { id: item.id }, { title: 'Share', size: 14 })}${btn('Edit', { icon: 'edit', action: 'edit-item', data: { id: item.id }, kbd: '⌘E' })}${iconBtn('trash', 'delete-item', { id: item.id }, { title: 'Move to Trash', size: 14 })}`;
  }
  return `<div class="ov-detail-head">
    ${itemLogoHTML(item, 'ov-type-icon-lg')}
    <div class="ov-detail-head-main"><h2 class="ov-detail-title">${esc(item.title)} ${agentBy ? badge('CREATED BY AGENT', 'yellow') : ''}</h2><div class="ov-detail-sub">${esc(subtitle)}</div></div>
    <div class="ov-detail-actions">${actions}</div>
  </div>
  <div class="ov-detail-body ov-scroll">
    ${rows.length ? rows.map(r => detailFieldRowHTML(item, r)).join('') : '<div class="ov-fieldrow"><div class="ov-fieldrow-value" style="color:var(--oc-text-muted)">This item has no fields yet.</div></div>'}
    ${detailPasskeysHTML(item)}
    ${detailFilesHTML(item)}
    ${detailWatchtowerHTML(item)}
    ${detailActivityHTML(item)}
    ${detailHistoryHTML(item)}
    ${detailMetadataHTML(item)}
  </div>`;
}
function itemsBodyHTML() {
  const list = filteredItems();
  if (S.selectedItemId && !list.some(i => i.id === S.selectedItemId)) S.selectedItemId = null;
  if (!S.selectedItemId && list.length) S.selectedItemId = list[0].id;
  const selected = list.find(i => i.id === S.selectedItemId) || null;
  let listInner;
  if (!list.length) {
    if (S.mode === 'trash') listInner = emptyStateHTML('trash', 'Trash is empty', 'Deleted items wait here first, so a slip is easy to undo.', btn('Back to all items', { action: 'nav', data: { page: 'items', mode: 'all' } }));
    else if ((S.itemQuery || '').trim()) listInner = emptyStateHTML('magnifying-glass', `No match for “${S.itemQuery.trim().slice(0, 40)}”`, 'Search looks at titles, usernames, websites, and tags.', btn('Clear search', { action: 'clear-item-filter', kbd: 'esc' }));
    else if (S.mode === 'favorites') listInner = emptyStateHTML('ov-icon-star', 'No favorites yet', 'Star the items you open every day, and they stay one click away here.', btn('Browse all items', { action: 'nav', data: { page: 'items', mode: 'all' } }));
    else listInner = emptyStateHTML('lock', 'No items in this view', 'Change the vault, folder, or filter to see more items.', btn('New Item', { icon: 'plus', action: 'new-item' }));
  } else {
    const selectedIndex = list.findIndex(i => i.id === S.selectedItemId);
    S.listLimit = Math.max(S.listLimit || LIST_PAGE, selectedIndex + 1);
    const shown = list.slice(0, S.listLimit);
    const more = list.length - shown.length;
    listInner = `<div class="ov-listcard-scroll ov-scroll" data-list-more="${more}">${itemListHTML(shown)}${more > 0 ? `<div class="ov-list-more">${more.toLocaleString()} more items</div>` : ''}</div>`;
  }
  const detailInner = selected ? itemDetailHTML(selected) : emptyStateHTML(S.mode === 'trash' ? 'trash' : 'lock', S.mode === 'trash' ? 'Trash is empty' : 'Select an item', S.mode === 'trash' ? 'Items you delete appear here until you remove them permanently.' : 'Use ↑ and ↓ to move through the list, or start a new one.', S.mode === 'trash' ? '' : btn('New Item', { icon: 'plus', action: 'open-item-picker', kbd: '⌘N' }));
  // An empty view needs one message, not the same one twice.
  if (!list.length) return `<div class="ov-card ov-detailcard">${listInner}</div>`;
  return `<div class="ov-split"><div class="ov-card ov-listcard">${listInner}</div><div class="ov-card ov-detailcard">${detailInner}</div></div>`;
}
function itemsFilterBarHTML() {
  const parts = [];
  if (S.mode === 'all') {
    const chips = [`<button type="button" class="ov-chip ${!S.vaultFilter ? 'selected' : ''}" data-action="set-vault-filter" data-vault="">All Vaults</button>`].concat(vaults().map(v => `<button type="button" class="ov-chip ${S.vaultFilter === v.id ? 'selected' : ''}" data-action="set-vault-filter" data-vault="${esc(v.id)}">${icon(vaultSymbolIcon(v.symbol), 13)}${esc(v.name)}</button>`));
    parts.push(`<div class="ov-filter-scroll">${chips.join('')}</div>`);
    const fl = folders().filter(f => !S.vaultFilter || f.vaultID === S.vaultFilter);
    const folderOpts = [ddOptionHTML('All folders', 'set-folder-filter', { folder: '' }, { selected: !S.folderFilter })].concat(fl.length ? ['<div class="ov-dd-sep"></div>'] : []).concat(fl.map(f => ddOptionHTML(f.name, 'set-folder-filter', { folder: f.id }, { selected: S.folderFilter === f.id, sub: !S.vaultFilter ? vaultName(f.vaultID) : null }))).join('');
    parts.push(dropdownHTML('folder-filter', S.folderFilter ? (folderName(S.folderFilter) || 'All folders') : 'All folders', 'folder', folderOpts, { block: false, sm: true, menuClass: 'ov-dd-right' }));
  }
  parts.push('<span class="ov-spacer"></span>');
  parts.push(`<span class="ov-input-wrap ov-search-sm">${icon('magnifying-glass', 13)}<input id="ov-item-filter" class="ov-input ov-input-sm" type="text" placeholder="Filter items" value="${esc(S.itemQuery)}" autocomplete="off" spellcheck="false" aria-keyshortcuts="/">${S.itemQuery ? '' : kbdHTML('/')}</span>`);
  return `<div class="ov-filterbar">${parts.join('')}</div>`;
}
function newItemButtonHTML() {
  return btn('New Item', { icon: 'plus', action: 'open-item-picker', kbd: '⌘N' });
}
function itemsPageHTML() {
  const title = S.mode === 'favorites' ? 'Favorites' : S.mode === 'trash' ? 'Trash' : 'All Items';
  let actions = '';
  if (S.mode === 'trash') {
    if (trashedItems().length) actions = btn('Empty Trash', { icon: 'trash', variant: 'danger', action: 'empty-trash' });
  } else {
    actions = newItemButtonHTML();
  }
  return `<div class="ov-page ov-page-wide ov-page-fill">
    ${pageHeadHTML(title, `<span id="ov-items-sub">${esc(itemsSubtitle())}</span>`, actions)}
    ${itemsFilterBarHTML()}
    <div id="ov-items-body" style="display:flex;flex-direction:column;flex:1;min-height:0">${itemsBodyHTML()}</div>
  </div>`;
}
const LIST_PAGE = 200;
/* Grows the drawn part of the item list when the user scrolls close to its end. */
document.addEventListener('scroll', e => {
  const el = e.target;
  if (!(el instanceof HTMLElement) || !el.classList.contains('ov-listcard-scroll')) return;
  if (Number(el.dataset.listMore || 0) <= 0) return;
  if (el.scrollTop + el.clientHeight < el.scrollHeight - 600) return;
  const top = el.scrollTop;
  S.listLimit = (S.listLimit || LIST_PAGE) + LIST_PAGE;
  refreshItemsBody();
  const next = document.querySelector('.ov-listcard-scroll');
  if (next) next.scrollTop = top;
}, true);
function updateItemsFilter() {
  S.listLimit = LIST_PAGE;
  const body = document.getElementById('ov-items-body');
  if (body) body.innerHTML = itemsBodyHTML();
  const sub = document.getElementById('ov-items-sub');
  if (sub) sub.textContent = itemsSubtitle();
  if (typeof updateTOTPElements === 'function') updateTOTPElements();
}
function refreshItemsBody() {
  const body = document.getElementById('ov-items-body');
  if (body) body.innerHTML = itemsBodyHTML();
  if (typeof updateTOTPElements === 'function') updateTOTPElements();
}

/* ---------- Watchtower ---------- */

function watchIds(key) { return memo('watchids|' + key, () => new Set(health()[key] || [])); }
function watchItems(key) {
  const ids = watchIds(key);
  return memo('watch|' + key, () => activeItems().filter(i => ids.has(i.id)).sort((a, b) => NAME_COLLATOR.compare(a.title, b.title)));
}
function watchDetail(key, item) {
  if (key === 'weak') return 'Password looks weak';
  if (key === 'reused') return 'Shared with another item';
  if (key === 'old') {
    const days = Math.max(1, Math.floor((Date.now() - (item.updatedAt || Date.now())) / 86400000));
    if (days > 730) return `Unchanged for ${Math.floor(days / 365)} years`;
    if (days > 365) return 'Unchanged for 1 year';
    return `Unchanged for ${days} days`;
  }
  if (key === 'breached') {
    const count = ((st() && st().breachMatches) || {})[item.id] || 0;
    return count ? `Found in ${Number(count).toLocaleString()} breaches` : 'Found in a breach';
  }
  if (key === 'unsecured') return 'Uses http://';
  return 'Site offers one-time codes';
}
function twoFactorGuide(id) { const url = (health().twoFactorGuides || {})[id] || ''; return /^https:\/\//.test(url) ? url : ''; }
const ISSUE_PAGE = 100;
function issueRowsHTML(key) {
  const all = watchItems(key);
  const expanded = S.watchExpanded && S.watchExpanded[key];
  const list = expanded ? all : all.slice(0, ISSUE_PAGE);
  const more = all.length - list.length;
  return list.map(item => `<button type="button" class="ov-issue-row" data-action="open-item" data-id="${esc(item.id)}">
    ${itemLogoHTML(item)}
    <span class="ov-item-main"><div class="ov-item-title">${esc(item.title)}</div><div class="ov-item-sub">${esc(TYPES[item.type].title)} · ${esc(vaultName(item.vaultID))}</div></span>
    <span class="ov-issue-detail"><span style="color:${WATCH[key].tint};display:inline-flex">${icon(WATCH[key].symbol, 12)}</span>${esc(watchDetail(key, item))}${icon('chevron-right', 12)}</span>
  </button>${key === 'missing2FA' && twoFactorGuide(item.id) ? `<div class="ov-issue-guide"><a class="ov-linkbtn" href="${esc(twoFactorGuide(item.id))}">How to turn on 2FA for ${esc(item.title)}</a></div>` : ''}`).join('') + (more > 0 ? `<button type="button" class="ov-issue-row ov-issue-more" data-action="watch-show-all" data-key="${esc(key)}"><span class="ov-item-main"><div class="ov-item-title">Show ${more.toLocaleString()} more</div></span></button>` : '');
}
onAction('watch-show-all', el => { S.watchExpanded = Object.assign({}, S.watchExpanded, { [el.dataset.key]: true }); render(); });
function issueCardHTML(key) {
  if (!watchItems(key).length) {
    return `<div class="ov-card">${emptyStateHTML('circle-check', 'All clear', `No item fails the ${WATCH[key].title.toLowerCase()} check. Nice work.`, btn('Back to overview', { action: 'nav', data: { page: 'watchtower' } }))}</div>`;
  }
  return `<div class="ov-card ov-card-list">${issueRowsHTML(key)}</div>`;
}
/* Open security score: same formula as SecurityScore in Models.swift (docs/SECURITY_SCORE.md). */
function scoreHeroHTML(h) {
  if (!activeItems().length) {
    return `<section class="ov-score-hero" aria-label="Security score">
    <svg class="ov-score-gauge" viewBox="0 0 200 112" aria-hidden="true"><path d="M20 100 A80 80 0 0 1 180 100" class="ov-score-track"/></svg>
    <div class="ov-score-copy">
      <div class="ov-score-num"><span>–</span><small>/100</small></div>
      <div class="ov-score-band ov-muted">Waiting for your first item</div>
      <p>Watchtower scores every password, key and login you save: strength, reuse, age, breaches and 2FA. Add or import items and the score appears here.</p>
      <div class="ov-empty-actions" style="justify-content:flex-start;margin-top:10px">${btn('Import', { icon: 'download', action: 'import-choose' })}${btn('New Item', { icon: 'plus', action: 'open-item-picker', kbd: '⌘N' })}</div>
    </div>
  </section>`;
  }
  const score = Math.max(0, Math.min(100, Number(h.score) || 0));
  const arc = 251.3; // half circle, r = 80
  const tone = score >= 80 ? 'var(--v2-state-fg-success)' : score >= 60 ? 'var(--v2-blue-600)' : 'var(--v2-state-fg-warning)';
  return `<section class="ov-score-hero" aria-label="Security score">
    <svg class="ov-score-gauge" viewBox="0 0 200 112" aria-hidden="true">
      <path d="M20 100 A80 80 0 0 1 180 100" class="ov-score-track"/>
      <path d="M20 100 A80 80 0 0 1 180 100" class="ov-score-value" style="stroke:${tone};stroke-dasharray:${(arc * score / 100).toFixed(1)} ${arc}"/>
    </svg>
    <div class="ov-score-copy">
      <div class="ov-score-num"><span>${score}</span><small>/100</small></div>
      <div class="ov-score-band" style="color:${tone}">${esc(h.band || '')}</div>
      <p>Each stored secret earns up to 100 points: strong 100, good 80, fair 55, weak 20. A breached secret scores 0, reuse halves it, plain http costs 20 and a password older than a year costs 10. Missing 2FA on a site that offers one-time codes costs 10. The score is the average.</p>
    </div>
  </section>`;
}

function watchtowerPageHTML() {
  const h = health();
  const filter = S.watchFilter;
  const total = activeItems().length;
  const issues = totalIssues();
  const s = st() || {};
  const breachNote = s.breachCheckedAt ? `Breach check ran ${rel(s.breachCheckedAt)}.` : 'Run a private breach check to look for compromised passwords.';
  let title = 'Watchtower';
  let subtitle = total === 0 ? 'Nothing to check yet. Your vault is empty.' : issues === 0 ? `All checks pass for ${plural(total, 'item')} across ${plural(vaults().length, 'vault')}.` : `${plural(total, 'item')} checked · ${plural(issues, 'issue')} found across ${plural(vaults().length, 'vault')}.`;
  if (h.ignoredCount) subtitle += ` ${h.ignoredCount} ignored alert${h.ignoredCount === 1 ? '' : 's'} (restore them on the item).`;
  let actions = '';
  if (filter) {
    title = WATCH[filter].title;
    subtitle = WATCH[filter].desc;
    actions = btn('All checks', { icon: 'dot-grid', action: 'watch-clear', kbd: 'esc' });
  } else {
    actions = btn(S.breachBusy ? 'Checking…' : 'Check breaches', { icon: 'ov-icon-shield', action: 'check-breaches', kbd: '⌘R' });
  }
  const cards = Object.keys(WATCH).map(key => {
    const meta = WATCH[key];
    const count = (h[key] || []).length;
    const selected = filter === key;
    return `<button type="button" class="ov-card ov-stat ${selected ? 'selected' : ''}" style="--tint:${meta.tint}" data-action="watch-filter" data-filter="${key}">
      <div class="ov-stat-top"><span class="ov-type-icon" style="--tint:${meta.tint};width:30px;height:30px;">${icon(meta.symbol, 15)}</span>${selected ? icon('circle-check', 16) : icon('chevron-right', 16, 'ov-faint')}</div>
      <div class="ov-stat-num" style="${count === 0 ? 'color:var(--oc-text-secondary)' : ''}">${count}</div>
      <div class="ov-stat-label">${esc(meta.title)}</div>
      <div class="ov-stat-desc">${esc(meta.desc)}</div>
    </button>`;
  }).join('');
  let body;
  if (filter) {
    body = `<div class="ov-stack"><div class="ov-inline"><span class="ov-muted" style="font-size:13px;font-weight:530">${watchItems(filter).length} item${watchItems(filter).length === 1 ? '' : 's'}</span></div>${issueCardHTML(filter)}</div>`;
  } else {
    const active = Object.keys(WATCH).filter(k => (h[k] || []).length > 0);
    if (!active.length) {
      body = total === 0 ? '' : `<div class="ov-card">${emptyStateHTML('circle-check', 'All clear', `${total} item${total === 1 ? '' : 's'} checked. No weak, reused, old or breached passwords.`)}</div>`;
    } else {
      body = active.map(key => `<div class="ov-stack-sm"><div class="ov-inline" style="margin-top:4px"><h2 class="ov-section-title">${esc(WATCH[key].title)}</h2>${badge(String(watchItems(key).length), 'red')}<span class="ov-spacer"></span>${detailBtn('View all', { filter: key }, { action: 'watch-filter' })}</div>${issueCardHTML(key)}</div>`).join('');
    }
  }
  return `<div class="ov-page ov-page-wide">
    ${pageHeadHTML(title, subtitle, actions)}
    <div class="ov-stack">
      ${!filter ? scoreHeroHTML(h) : ''}
      <div class="ov-stat-grid">${cards}</div>
      ${!filter ? `<div class="ov-inset" style="padding:10px 12px"><div class="ov-inline" style="align-items:flex-start;gap:8px">${icon('ov-icon-shield', 14, 'ov-faint')}<span class="ov-muted" style="font-size:12px;line-height:18px">${esc(breachNote)} Data breach checks use Have I Been Pwned k-anonymity: only the first 5 characters of each password hash leave this Mac. The full password is never sent. <button type="button" class="ov-linkbtn" data-action="check-breaches">${S.breachBusy ? 'Checking…' : 'Run check'}</button></span></div></div>` : ''}
      <div class="ov-stack">${body}</div>
    </div>
  </div>`;
}

/* ---------- Generator (Random / Memorable / PIN / Rules, native backend) ---------- */

const GEN_SEPARATORS = [
  ['hyphen', 'Hyphens', '-'],
  ['space', 'Spaces', ' '],
  ['period', 'Periods', '.'],
  ['comma', 'Commas', ','],
  ['underscore', 'Underscores', '_'],
  ['digits', 'Digits', '12'],
  ['digitsSymbols', 'Digits & Symbols', '1!']
];

function genOptions() {
  const g = S.gen;
  if (g.mode === 'rules') {
    return { mode: 'rules', rulesLength: g.rulesLength, upper: g.upper, lower: g.lower, digits: g.digits, symbols: g.rulesSymbols, avoidAmbiguous: g.avoidAmbiguous };
  }
  return {
    mode: g.mode, length: g.length, numbers: g.numbers, symbols: g.symbols, avoidAmbiguous: g.avoidAmbiguous,
    words: g.words, separator: g.separator, capitalize: g.capitalize, fullWords: g.fullWords, pinLength: g.pinLength
  };
}
function genConfigKey() { return JSON.stringify(genOptions()); }
function genSepLabel(key) {
  const found = GEN_SEPARATORS.find(x => x[0] === key);
  return found ? found[1] : 'Hyphens';
}
let genTimer = null;
let genSeq = 0;

function queueGenerate(delay = 0) {
  clearTimeout(genTimer);
  genTimer = setTimeout(() => { requestGenerate(); }, delay);
}

async function requestGenerate() {
  const seq = ++genSeq;
  const res = await call('generate', { options: genOptions() });
  if (seq !== genSeq || !res || !res.ok) return;
  S.gen.result = res;
  S.gen.value = res.value;
  if (S.page === 'generator') applyGeneratorResult(res);
}

function applyGeneratorResult(res) {
  const out = document.getElementById('ov-gen-output');
  const fill = document.getElementById('ov-gen-strength-fill');
  const label = document.getElementById('ov-gen-strength-label');
  const meta = document.getElementById('ov-gen-entropy');
  const badge = document.getElementById('ov-gen-strength-badge');
  if (out) { out.innerHTML = genCharsHTML(res.value); out.style.color = ''; }
  if (fill) { fill.style.width = res.strengthPercent + '%'; fill.style.background = res.strengthColor; }
  if (label) { label.textContent = res.strengthLabel; label.style.color = res.strengthColor; }
  if (meta) meta.textContent = `${res.bits} bits of entropy · ${res.units}`;
  if (badge) {
    badge.textContent = res.strengthLabel.toUpperCase();
    badge.style.color = res.strengthColor;
    badge.style.background = `color-mix(in srgb, ${res.strengthColor} 14%, transparent)`;
  }
}

function genCharsHTML(value) {
  return Array.from(String(value || '')).map(ch => {
    if (/[0-9]/.test(ch)) return `<span class="ov-gen-d">${esc(ch)}</span>`;
    if (/[^A-Za-z0-9\s]/.test(ch)) return `<span class="ov-gen-s">${esc(ch)}</span>`;
    return esc(ch);
  }).join('');
}
function generatorHistoryHTML() {
  const history = (st() && st().generatorHistory) || [];
  if (!history.length) return '';
  const rows = history.map(entry => {
    const shown = S.genRevealed && S.genRevealed[entry.id];
    return `<div class="ov-gen-hist-row">
      <span class="ov-gen-hist-value ${shown ? 'ov-mono' : 'ov-secret'}">${shown ? genCharsHTML(shown) : maskedLen(entry.length)}</span>
      <span class="ov-faint ov-gen-hist-meta">${esc(entry.kind)} · ${esc(rel(entry.createdAt))}</span>
      ${iconBtn(shown ? 'outline-eye-slash' : 'eye', 'gen-hist-reveal', { id: entry.id }, { title: shown ? 'Hide' : 'Show' })}
      ${iconBtn('copy', 'gen-hist-copy', { id: entry.id }, { title: 'Copy' })}
    </div>`;
  }).join('');
  return `<div class="ov-card" style="padding:20px;margin-top:16px">
    <div class="ov-card-head" style="margin-bottom:8px;align-items:center">
      <span class="ov-eyebrow">Recently generated</span><span class="ov-spacer"></span>
      ${btn('Clear history', { action: 'gen-hist-clear', size: 'small', variant: 'ghost' })}
    </div>
    <div class="ov-gen-hist">${rows}</div>
    <div class="ov-faint" style="font-size:12px;margin-top:8px">Passwords you copy or use are kept here, encrypted in your vault, so you can find one that you did not save.</div>
  </div>`;
}
function generatorPreviewHTML() {
  const g = S.gen;
  const res = g.result;
  const value = res ? res.value : 'Generating…';
  const hex = res ? res.strengthColor : '#5c5c5c';
  const percent = res ? res.strengthPercent : 0;
  const label = res ? res.strengthLabel : '';
  return `<div class="ov-gen-output" id="ov-gen-output" style="${res ? '' : 'color:var(--oc-text-muted)'}">${res ? genCharsHTML(value) : esc(value)}</div>
    <div class="ov-gen-strength-wrap">
      <div class="ov-gen-strength-track"><div class="ov-gen-strength-fill" id="ov-gen-strength-fill" style="width:${percent}%;background:${hex}"></div></div>
      <div class="ov-gen-strength-meta"><span id="ov-gen-strength-label" style="color:${hex}">${esc(label)}</span><span class="ov-faint" id="ov-gen-entropy">${res ? res.bits + ' bits of entropy · ' + esc(res.units) : ''}</span></div>
    </div>`;
}

function handleGeneratorSlider(id) {
  const g = S.gen;
  if (id === 'ov-gen-length') {
    g.length = Number(document.getElementById('ov-gen-length').value);
    const label = document.getElementById('ov-gen-length-label'); if (label) label.textContent = g.length + ' characters';
    const el = document.getElementById('ov-gen-length'); if (el) el.style.setProperty('--fill', ((g.length - 8) / 92 * 100) + '%');
  } else if (id === 'ov-gen-words') {
    g.words = Number(document.getElementById('ov-gen-words').value);
    const label = document.getElementById('ov-gen-words-label'); if (label) label.textContent = g.words + ' words';
    const el = document.getElementById('ov-gen-words'); if (el) el.style.setProperty('--fill', ((g.words - 3) / 9 * 100) + '%');
  } else if (id === 'ov-gen-pin') {
    g.pinLength = Number(document.getElementById('ov-gen-pin').value);
    const label = document.getElementById('ov-gen-pin-label'); if (label) label.textContent = g.pinLength + ' digits';
    const el = document.getElementById('ov-gen-pin'); if (el) el.style.setProperty('--fill', ((g.pinLength - 3) / 9 * 100) + '%');
  } else if (id === 'ov-gen-rules-length') {
    g.rulesLength = Number(document.getElementById('ov-gen-rules-length').value);
    const label = document.getElementById('ov-gen-rules-label'); if (label) label.textContent = g.rulesLength + ' characters';
    const el = document.getElementById('ov-gen-rules-length'); if (el) el.style.setProperty('--fill', ((g.rulesLength - 8) / 56 * 100) + '%');
  }
  queueGenerate(110);
}

function generatorPageHTML() {
  const g = S.gen;
  const res = g.result;
  const hex = res ? res.strengthColor : '#5c5c5c';
  const modeOpts = [['random', 'Random'], ['memorable', 'Memorable'], ['pin', 'PIN'], ['rules', 'Rules']];
  let section = '';
  if (g.mode === 'random') {
    section = `<div class="ov-gen-section">
      <div class="ov-line-label"><span>Characters</span><span id="ov-gen-length-label">${g.length} characters</span></div>
      <input type="range" id="ov-gen-length" class="ov-range" min="8" max="100" step="1" value="${g.length}" style="--fill:${(g.length - 8) / 92 * 100}%">
    </div>
    <div class="ov-gen-section"><div class="ov-options-grid" style="margin-top:0">
      ${switchRowHTML({ title: 'Numbers', subtitle: 'Include digits 0 to 9', action: 'gen-toggle', data: { key: 'numbers' }, on: g.numbers })}
      ${switchRowHTML({ title: 'Symbols', subtitle: 'Include special characters', action: 'gen-toggle', data: { key: 'symbols' }, on: g.symbols })}
      ${switchRowHTML({ title: 'Avoid ambiguous characters', subtitle: 'Skip O, 0, I, l, 1 and similar', action: 'gen-toggle', data: { key: 'avoidAmbiguous' }, on: g.avoidAmbiguous })}
    </div></div>`;
  } else if (g.mode === 'rules') {
    section = `<div class="ov-gen-section">
      <div class="ov-line-label"><span>Length</span><span id="ov-gen-rules-label">${g.rulesLength} characters</span></div>
      <input type="range" id="ov-gen-rules-length" class="ov-range" min="8" max="64" step="1" value="${g.rulesLength}" style="--fill:${(g.rulesLength - 8) / 56 * 100}%">
    </div>
    <div class="ov-gen-section"><div class="ov-options-grid" style="margin-top:0">
      ${switchRowHTML({ title: 'Uppercase letters', subtitle: 'A to Z', action: 'gen-toggle-rule', data: { key: 'upper' }, on: g.upper })}
      ${switchRowHTML({ title: 'Lowercase letters', subtitle: 'a to z', action: 'gen-toggle-rule', data: { key: 'lower' }, on: g.lower })}
      ${switchRowHTML({ title: 'Digits', subtitle: 'Include 0 to 9', action: 'gen-toggle-rule', data: { key: 'digits' }, on: g.digits })}
      ${switchRowHTML({ title: 'Symbols', subtitle: 'Include special characters', action: 'gen-toggle-rule', data: { key: 'rulesSymbols' }, on: g.rulesSymbols })}
      ${switchRowHTML({ title: 'Avoid ambiguous characters', subtitle: 'Skip O, 0, I, l, 1 and similar', action: 'gen-toggle-rule', data: { key: 'avoidAmbiguous' }, on: g.avoidAmbiguous })}
    </div></div>`;
  } else if (g.mode === 'memorable') {
    const sepOpts = GEN_SEPARATORS.map(([key, label]) => ddOptionHTML(label, 'gen-sep', { value: key }, { selected: key === g.separator })).join('');
    section = `<div class="ov-gen-section">
      <div class="ov-line-label"><span>Words</span><span id="ov-gen-words-label">${g.words} words</span></div>
      <input type="range" id="ov-gen-words" class="ov-range" min="3" max="12" step="1" value="${g.words}" style="--fill:${(g.words - 3) / 9 * 100}%">
    </div>
    <div class="ov-gen-section">
      <div class="ov-gen-two">
        <div>
          <div class="ov-line-label"><span>Separator</span></div>
          ${dropdownHTML('gen-sep', genSepLabel(g.separator), null, sepOpts, { block: true })}
        </div>
        <div class="ov-options-grid" style="margin-top:0;grid-template-columns:minmax(0,1fr);gap:14px">
          ${switchRowHTML({ title: 'Capitalize the first letter', subtitle: 'Start each word with a capital letter', action: 'gen-toggle', data: { key: 'capitalize' }, on: g.capitalize })}
          ${switchRowHTML({ title: 'Use full words', subtitle: 'Turn off for three-letter syllables', action: 'gen-toggle', data: { key: 'fullWords' }, on: g.fullWords })}
        </div>
      </div>
    </div>`;
  } else {
    section = `<div class="ov-gen-section">
      <div class="ov-line-label"><span>Digits</span><span id="ov-gen-pin-label">${g.pinLength} digits</span></div>
      <input type="range" id="ov-gen-pin" class="ov-range" min="3" max="12" step="1" value="${g.pinLength}" style="--fill:${(g.pinLength - 3) / 9 * 100}%">
    </div>
    <div class="ov-gen-section"><div class="ov-inset"><div class="ov-inline" style="align-items:flex-start;gap:8px">${icon('info', 13, 'ov-faint')}<span class="ov-muted" style="font-size:12px;line-height:18px">PINs use digits only. They are weaker than passwords and passphrases, so use them only with devices that require a numeric code.</span></div></div></div>`;
  }
  return `<div class="ov-page ov-page-wide">
    <div style="max-width:980px">
      ${pageHeadHTML('Generator', 'Create strong passwords, memorable passphrases, PINs and passwords for site rules.')}
      <div class="ov-card" style="padding:20px">
        <div class="ov-card-head" style="margin-bottom:0;align-items:center">
          <span class="ov-eyebrow">Generated ${g.mode === 'memorable' ? 'passphrase' : g.mode === 'pin' ? 'PIN' : 'password'}</span>
          <span class="ov-badge" id="ov-gen-strength-badge" style="color:${hex};background:color-mix(in srgb, ${hex} 14%, transparent)">${res ? esc(res.strengthLabel.toUpperCase()) : ''}</span>
        </div>
        <div id="ov-gen-preview">${generatorPreviewHTML()}</div>
        <div class="ov-gen-actions">
          ${btn('Copy password', { icon: 'copy', action: 'gen-copy', cls: 'ov-btn-icongap' })}
          ${btn('Use for new item', { icon: 'plus', action: 'gen-use', cls: 'ov-btn-icongap' })}
          <span class="ov-spacer"></span>
          ${btn('Refresh password', { icon: 'refresh', action: 'gen-regen', cls: 'ov-btn-icongap' })}
        </div>
      </div>
      <div class="ov-card" style="padding:20px;margin-top:16px">
        <div class="ov-card-head" style="margin-bottom:0;align-items:center">
          <span class="ov-eyebrow">Choose password type</span>
          ${segHTML(modeOpts, g.mode, 'gen-mode')}
        </div>
        ${section}
      </div>
      ${generatorHistoryHTML()}
    </div>
  </div>`;
}

/* ---------- Team ---------- */

function teamPageHTML() {
  const list = members();
  const me = curUser();
  const rows = list.map(m => {
    const isMe = me && m.id === me.id;
    const vcount = isMe ? vaults().length : sharesForMember(m.id).length;
    const canEdit = !isMe && m.role !== 'owner';
    let roleControl;
    const roleTint = m.role === 'owner' ? '#6bd586' : m.role === 'admin' ? '#f2cf76' : m.role === 'member' ? '#a2bcff' : '#aeaeae';
    if (canEdit) {
      const opts = ['admin', 'member', 'viewer'].map(r => ddOptionHTML(MEMBER_ROLE[r], 'pick-member-role', { id: m.id, role: r }, { selected: r === m.role, sub: memberRoleDescription(r) })).join('') + '<div class="ov-dd-sep"></div>' + ddOptionHTML('Remove from team', 'remove-member', { id: m.id }, { danger: true });
      roleControl = `<div class="ov-dd ov-dd-right" data-dd="role-${esc(m.id)}" style="width:100px"><button type="button" class="ov-dd-trigger" style="height:26px;padding:0 9px;font-size:12px;justify-content:center;gap:5px" data-action="toggle-dd"><span class="ov-dd-value" style="flex:none;color:${roleTint}">${esc(MEMBER_ROLE[m.role])}</span>${icon('chevron-down', 11, 'ov-dd-caret')}</button><div class="ov-dd-menu">${opts}</div></div>`;
    } else {
      roleControl = `<span class="ov-dd-trigger" style="height:26px;width:100px;padding:0 9px;font-size:12px;justify-content:center;cursor:default;color:${roleTint}">${esc(MEMBER_ROLE[m.role])}</span>`;
    }
    return `<div class="ov-member-row">
      ${avatar(initialsOf(m.name), m.colorHex, 34)}
      <div class="ov-member-main"><div class="ov-member-name">${esc(m.name)} ${isMe ? badge('YOU', 'green') : ''}</div><div class="ov-member-email">${esc(m.email)}</div></div>
      <span class="ov-member-meta">${vcount} vault${vcount === 1 ? '' : 's'}</span>
      <span class="ov-member-date">${m.lastActiveAt ? esc(rel(m.lastActiveAt)) : 'Not yet'}</span>
      <div style="flex:none">${roleControl}</div>
    </div>`;
  }).join('');
  const vaultCards = vaults().map(v => {
    const sh = vaultShares(v);
    const people = [me].filter(Boolean).concat(sh.map(x => x.member)).slice(0, 4);
    const stack = `<div class="ov-avatar-stack">${people.map(m => avatar(initialsOf(m.name), m.colorHex, 22)).join('')}</div>`;
    const chips = sh.length ? `<div class="ov-share-chips">${sh.map(x => sharingText({ vaultID: v.id, role: x.share.role }, x.member)).join('')}</div>` : '';
    return `<div class="ov-card ov-vault-card">
      <div class="ov-vault-head">
        ${vaultIcon(v, 'ov-type-icon-lg')}
        <div class="ov-vault-main"><div class="ov-vault-name">${esc(v.name)}</div><div class="ov-vault-meta">${activeItems().filter(i => i.vaultID === v.id).length} items · ${sh.length ? 'Shared with ' + sh.length : 'Only you'}</div></div>
        ${stack}
        ${btn('Manage access', { icon: 'ov-icon-users', action: 'open-share', data: { vault: v.id } })}
      </div>
      ${chips}
    </div>`;
  }).join('');
  return `<div class="ov-page ov-page-wide">
    ${pageHeadHTML('Team', `Preview · local demo data. Roles and sharing are not enforced yet. Real cryptographic sharing arrives with OpenPassword Cloud.`, btn('Add member', { icon: 'plus', action: 'open-add-member' }))}
    <div class="ov-stack">
      <div class="ov-inset" style="padding:10px 12px"><div class="ov-inline" style="align-items:flex-start;gap:8px">${icon('info', 14, 'ov-faint')}<span class="ov-muted" style="font-size:12px;line-height:18px">This page shows sample members, roles, and vault access stored in your local vault. It does not protect or share anything yet. Do not use it with real team secrets. Agents are governed on the <button type="button" class="ov-linkbtn" data-action="nav" data-page="rules">Rules</button> and <button type="button" class="ov-linkbtn" data-action="nav" data-page="tokens">Agent tokens</button> pages.</span></div></div>
      <div class="ov-card">
        <div class="ov-inline" style="margin-bottom:8px"><h2 class="ov-section-title">Members</h2>${badge(String(members().length))}<span class="ov-spacer"></span><span class="ov-faint" style="font-size:12px">Seats used: ${members().length} of ${Math.max(5, members().length)}</span></div>
        <div>${rows}</div>
      </div>
      <div class="ov-stack-sm">
        <div class="ov-inline"><h2 class="ov-section-title">Vault access</h2><span class="ov-spacer"></span><span class="ov-faint" style="font-size:12px">Sharing changes are recorded in the audit log.</span></div>
        ${vaultCards}
      </div>
    </div>
  </div>`;
}

/* ---------- Agent tokens ---------- */

function tokenTemplateMeta(token) { return TOKEN_TEMPLATES[token.template] || TOKEN_TEMPLATES.useOnly; }
function tokenExpiryText(token) {
  if (!token.expiresAt) return 'No expiry';
  const ms = Number(token.expiresAt);
  if (ms <= Date.now()) return 'Expired ' + rel(ms);
  return 'Expires ' + longDate(ms);
}
function tokensPageHTML() {
  const running = S.snap.server && S.snap.server.running;
  const enabled = settings().agentEnabled;
  const ruleCount = (st() && st().agentRules ? st().agentRules.length : 0);
  const rows = tokens().map(token => {
    const meta = tokenTemplateMeta(token);
    const expired = token.expiresAt && Number(token.expiresAt) <= Date.now();
    const state = token.enabled === false ? dtStatus('danger', 'Disabled') : expired ? dtStatus('danger', 'Expired') : dtStatus('success', 'Active');
    return { cells: [
      dtTwoLine(esc(token.name), `<span class="ov-mono">${esc(token.prefix)}…</span>`),
      state,
      `<span data-component="tag" ${token.template === 'full' ? 'data-variant="danger"' : ''}>${esc(meta.label)}</span>`,
      dtTwoLine(esc(tokenScopeText(token)), esc(token.allowWhileLocked ? 'Leases can outlive lock' : 'Leases end at lock')),
      esc(tokenExpiryText(token)),
      esc(token.lastUsedAt ? rel(token.lastUsedAt) : 'Never'),
      btn('Revoke', { variant: 'ghost-danger', size: 'small', action: 'revoke-token', data: { id: token.id } })
    ] };
  });
  const server = `<div class="ov-cpanel">
      <div class="ov-cpanel-row">
        <span class="ov-cpanel-icon" data-on="${!!running}">${icon('server', 16)}</span>
        <div class="ov-cpanel-copy"><strong>Local MCP server ${running ? dtStatus('success', 'Running') : enabled ? dtStatus('warning', 'Starting') : dtStatus('neutral', 'Off')}</strong>
          <span class="ov-mono">${running ? `http://127.0.0.1:${settings().agentPort}/mcp` : (enabled ? `Starting on port ${settings().agentPort}…` : 'Agent access is off. Your vault stays local.')}</span></div>
        ${switchHTML('toggle-agent', {}, enabled)}
      </div>
      ${S.snap.server && S.snap.server.error ? `<div class="ov-input-error">Server error: ${esc(S.snap.server.error)}</div>` : ''}
      <dl class="activity-facts ov-cpanel-facts">
        <div><dt>Network</dt><dd>127.0.0.1 only</dd></div>
        <div><dt>Tokens</dt><dd>Hashed, shown once</dd></div>
        <div><dt>Sensitive actions</dt><dd>Approval with Touch ID or master password</dd></div>
        <div><dt>Rules</dt><dd>${ruleCount} active · ${detailBtn('Manage', { page: 'rules' }, { action: 'nav' })}</dd></div>
      </dl>
    </div>`;
  return `<div class="ov-page ov-page-console">
    ${consoleHeadHTML('Agent tokens', 'Let local agents use and manage items through MCP. Secret values stay in OpenPassword unless a token has reveal enabled.', `${detailBtn('Agent activity', { page: 'activity' }, { action: 'nav' })}${btn('New token', { icon: 'plus', action: 'open-new-token', kbd: '⌘N' })}`)}
    <div class="ov-csplit">
      <div class="ov-csplit-main">${dtHTML([{ label: 'Name' }, { label: 'Status', min: '6rem' }, { label: 'Access' }, { label: 'Scope' }, { label: 'Expires' }, { label: 'Last used' }, { label: '', end: true }], rows, { empty: { icon: 'lock', title: 'No agent has a key yet', text: 'Give Claude Code, Codex, or a CI job its own token. It uses your secrets without seeing them.', action: btn('New token', { icon: 'plus', action: 'open-new-token' }) } })}</div>
      <aside class="ov-csplit-side">${server}</aside>
    </div>
  </div>`;
}

/* ---------- MCP server ---------- */

const MCP_TOOLS = [
  ['list_vaults', 'no arguments', 'List the vaults this token can access, with item counts.'],
  ['search_items', 'query?, vault?, type?, limit?', 'Search titles, usernames, URLs, tags and folders. Secrets are never returned.'],
  ['get_item', 'id? or title?, vault?', 'Metadata for one item. Secrets are never returned.'],
  ['get_api_key', 'id? or name?, vault?', 'Metadata for an API key: key ID, endpoint, environment. Never the secret.'],
  ['request_lease', 'items, duration_minutes?, allow_while_locked?, reason', 'Ask for a time-limited lease that injects secrets into a local process. The agent never sees values.'],
  ['release_lease', 'lease_id', 'End an active lease early.'],
  ['reveal_secret', 'item, fields?, reason', 'Reveal secret values. Needs a reveal-enabled token, a reason, and Touch ID or master password.'],
  ['generate_password', 'mode?, length?, numbers?, symbols?', 'Generate a strong password or passphrase. Does not store it.'],
  ['create_login', 'title, username?, url?, password?, vault?, generate_secret?, reason', 'Create a login with approval. OpenPassword can generate the password and never show it to the agent.'],
  ['create_password', 'title, password?, notes?, vault?, generate_secret?, reason', 'Create a password item with approval.'],
  ['create_api_key', 'title, secret?, endpoint?, environment?, vault?, generate_secret?, reason', 'Create an API key item with approval.'],
  ['update_item', 'id, title?, username?, urls?, notes?, tags?, endpoint?, environment?, key_id?, reason', 'Update metadata with approval. Secret changes use rotate_secret.'],
  ['rotate_secret', 'id, reason', 'Generate a new secret. The old value moves to history. The agent never sees the new value.'],
  ['trash_item', 'id, reason', 'Move an item to Trash with approval. Agents can never empty Trash.']
];
function mcpEndpoint() { return `http://127.0.0.1:${settings().agentPort || 47820}/mcp`; }
function mcpConfigText() {
  return JSON.stringify({ mcpServers: { openpassword: { command: 'openpassword-mcp', env: { OPENPASSWORD_TOKEN: 'op_your_token_here' } } } }, null, 2);
}
function mcpHttpConfigText() {
  return JSON.stringify({ mcpServers: { openpassword: { type: 'http', url: mcpEndpoint(), headers: { Authorization: 'Bearer op_your_token_here' } } } }, null, 2);
}
function mcpCurlText() {
  return `curl -s ${mcpEndpoint()} \\\n  -H "Authorization: Bearer op_your_token_here" \\\n  -H "Content-Type: application/json" \\\n  -d '{"jsonrpc":"2.0","id":1,"method":"tools/list","params":{}}'`;
}
function mcpPageHTML() {
  const running = S.snap.server && S.snap.server.running;
  const enabled = settings().agentEnabled;
  const statusLabel = running ? 'RUNNING' : (enabled ? 'STARTING' : 'OFF');
  const recent = auditEvents().filter(e => e.actorKind === 'agent').slice(0, 6);
  const recentHTML = recent.length ? recent.map((ev, i) => {
    const meta = AUDIT[ev.kind] || { symbol: 'info', tint: '#aeaeae' };
    return `<div class="ov-activity-row">
      <span class="ov-type-icon" style="--tint:${meta.tint}">${icon(meta.symbol, 13)}</span>
      <div class="ov-activity-main"><div class="ov-activity-title">${esc(ev.title)} ${ev.outcome && ev.outcome !== 'allowed' ? badge(String(ev.outcome).toUpperCase(), 'red') : ''}</div><div class="ov-activity-sub">${esc(ev.actor)}${ev.clientName ? ' · ' + esc(ev.clientName) : ''} · ${esc(rel(ev.date))}</div></div>
    </div>`;
  }).join('') : `<div class="ov-faint" style="font-size:12px">No agent requests yet. Connect a client and ask for an item.</div>`;
  return `<div class="ov-page ov-page-wide">
    ${pageHeadHTML('MCP server', 'Connect local agents to your unlocked vault with the Model Context Protocol.', btn('Agent tokens', { icon: 'lock', action: 'nav', data: { page: 'tokens' }, kbd: '⌘7' }))}
    <div class="ov-stack">
      <div class="ov-card">
        <div class="ov-inline">
          <span class="ov-type-icon" style="--tint:${running ? '#6bd586' : '#808080'};width:36px;height:36px">${icon('server', 17)}</span>
          <div style="flex:1;min-width:0"><div class="ov-inline" style="gap:8px"><span class="ov-section-title">OpenPassword MCP</span>${badge(statusLabel, running ? 'green' : '')}</div><div class="ov-mono ov-muted" style="font-size:11px;margin-top:4px">${esc(mcpEndpoint())}</div></div>
          ${btn('Copy endpoint', { icon: 'copy', action: 'copy-endpoint', cls: 'ov-btn-icongap' })}
        </div>
        ${S.snap.server && S.snap.server.error ? `<div class="ov-input-error">Server error: ${esc(S.snap.server.error)}</div>` : ''}
        <div class="ov-info-chips" style="margin-top:14px">
          <span class="ov-info-chip">Localhost only · 127.0.0.1:${settings().agentPort || 47820}</span>
          <span class="ov-info-chip">JSON-RPC 2.0</span>
          <span class="ov-info-chip">Hashed bearer tokens with expiry</span>
          <span class="ov-info-chip">Approval cards for secret use, reveal, and writes</span>
        </div>
      </div>
      <div class="ov-card">
        <div class="ov-card-head"><div><h2 class="ov-section-title">Recommended: stdio bridge</h2></div>${btn('Copy config', { icon: 'copy', action: 'copy-mcp-config', cls: 'ov-btn-icongap' })}</div>
        <p class="ov-muted" style="font-size:12px;margin:0 0 10px">Create a token, then paste the token secret from the creation dialog into <span class="ov-mono">OPENPASSWORD_TOKEN</span>. The bridge talks to the app over loopback. The token stays in your MCP client config, not in this window.</p>
        <pre class="ov-code-block">${esc(mcpConfigText())}</pre>
      </div>
      <div class="ov-card">
        <div class="ov-card-head"><div><h2 class="ov-section-title">HTTP connection</h2></div>${btn('Copy HTTP config', { icon: 'copy', action: 'copy-mcp-http-config', cls: 'ov-btn-icongap' })}</div>
        <p class="ov-muted" style="font-size:12px;margin:0 0 10px">Use this if your MCP client connects directly to HTTP servers instead of launching a command.</p>
        <pre class="ov-code-block">${esc(mcpHttpConfigText())}</pre>
      </div>
      <div class="ov-card">
        <div class="ov-card-head"><h2 class="ov-section-title">Available tools</h2><span class="ov-faint" style="font-size:12px">Each token only sees the tools its template allows.</span></div>
        ${MCP_TOOLS.map(([name, args, desc]) => `<div class="ov-tool-row"><div class="ov-inline" style="gap:8px"><span class="ov-tool-name">${esc(name)}</span><span class="ov-tool-args">${esc(args)}</span></div><p>${esc(desc)}</p></div>`).join('')}
      </div>
      <div class="ov-card">
        <div class="ov-card-head"><h2 class="ov-section-title">Test with curl</h2>${btn('Copy command', { icon: 'copy', action: 'copy-curl', cls: 'ov-btn-icongap' })}</div>
        <p class="ov-muted" style="font-size:12px;margin:0 0 10px">Replace the token placeholder with a token secret. Token secrets are shown only once, when you create the token.</p>
        <pre class="ov-code-block">${esc(mcpCurlText())}</pre>
      </div>
      <div class="ov-card">
        <div class="ov-card-head"><h2 class="ov-section-title">Recent agent activity</h2>${detailBtn('All activity', { page: 'activity' }, { action: 'nav' })}</div>
        ${recentHTML}
      </div>
    </div>
  </div>`;
}

/* ---------- Agent rules ---------- */

function ruleActionLabels(rule) {
  return (rule.actions || []).map(a => { const found = RULE_ACTIONS.find(x => x[0] === a); return found ? found[1] : a; });
}
function ruleTime(rule) {
  const fmt = m => String(Math.floor(m / 60)).padStart(2, '0') + ':' + String(m % 60).padStart(2, '0');
  return fmt(rule.windowStart) + ' to ' + fmt(rule.windowEnd);
}
function ruleSummaryJS(rule) {
  const parts = [];
  parts.push((rule.actions || []).length ? ruleActionLabels(rule).join(', ') : 'All actions');
  if ((rule.subjectTokenIDs || []).length) {
    const names = rule.subjectTokenIDs.map(id => { const tk = tokens().find(t => t.id === id); return tk ? tk.name : 'Unknown token'; });
    parts.push('Agents: ' + names.join(', '));
  } else parts.push('All agents');
  if ((rule.vaultIDs || []).length) parts.push('Vaults: ' + rule.vaultIDs.map(id => vaultName(id)).join(', '));
  if ((rule.itemTypes || []).length) parts.push('Types: ' + rule.itemTypes.join(', '));
  if (rule.windowStart != null && rule.windowEnd != null) parts.push('Window ' + ruleTime(rule));
  if (rule.dailyLimit) parts.push('After ' + rule.dailyLimit + ' actions today');
  return parts.join(' · ');
}
function ruleEffectBadge(effect) {
  const meta = RULE_EFFECTS[effect] || RULE_EFFECTS.deny;
  return badge(meta.label.toUpperCase(), effect === 'allow' ? 'green' : effect === 'ask' ? 'yellow' : 'red');
}
function rulesPageHTML() {
  const list = (st() && st().agentRules) || [];
  const rows = list.map(rule => ({ cells: [
    dtTwoLine(esc(rule.name), esc(ruleSummaryJS(rule))),
    rule.effect === 'deny' ? dtStatus('danger', 'Deny') : rule.effect === 'ask' ? dtStatus('warning', 'Ask') : dtStatus('success', 'Allow'),
    switchHTML('rule-toggle-enabled', { id: rule.id }, rule.enabled),
    `${iconBtn('edit', 'edit-rule', { id: rule.id }, { title: 'Edit rule' })}${iconBtn('trash', 'delete-rule', { id: rule.id }, { title: 'Delete rule' })}`
  ] }));
  const count = e => list.filter(r => r.enabled && r.effect === e).length;
  const side = `<div class="ov-cside">
      <h2>Default</h2>
      <p>What every agent gets, unless a rule here says otherwise.</p>
      <div class="ov-cside-hero"><span class="ov-cside-icon">${icon('ov-icon-shield', 14)}</span>
        <strong>Agents use only what their token allows. Reveals and every change need your approval.</strong></div>
      <h3>Rule effects</h3>
      <div class="ov-cside-grid">
        <div><span>Deny</span><b>${count('deny')}</b></div><div><span>Ask</span><b>${count('ask')}</b></div>
        <div><span>Allow</span><b>${count('allow')}</b></div><div><span>Tokens</span><b>${tokens().length}</b></div>
      </div>
      <p class="ov-cside-note">Deny beats Ask. Rules never grant more than the token template allows. Time windows use local time.</p>
    </div>`;
  return `<div class="ov-page ov-page-console">
    <div class="ov-csplit">
      <div class="ov-csplit-main">
        ${consoleHeadHTML('Rules', 'Who each rule applies to, and what it does.', btn('Add rule', { icon: 'plus', action: 'new-rule', kbd: '⌘N' }))}
        ${list.length ? dtHTML([{ label: 'Rule' }, { label: 'Effect', min: '6rem' }, { label: 'On' }, { label: '', end: true }], rows) : `<div class="ov-card">${emptyStateHTML('shield', 'No rules yet', 'Every agent gets the default. Add a rule to allow, ask, or block an action at set times.', btn('New rule', { icon: 'plus', action: 'new-rule' }))}</div>`}
      </div>
      <aside class="ov-csplit-side">${side}</aside>
    </div>
  </div>`;
}

/* ---------- Agent activity ---------- */

function activityPageHTML() {
  const s = st() || {};
  const leases = (s.agentLeases || []).filter(l => l.revokedAt == null && Number(l.expiresAt) > Date.now());
  const filter = S.activityFilter || 'all';
  const all = auditEvents();
  const filtered = all.filter(ev => {
    if (filter === 'agents') return ev.actorKind === 'agent';
    if (filter === 'humans') return ev.actorKind !== 'agent';
    if (filter === 'denied') return ['denied', 'blocked', 'expired', 'failed'].includes(ev.outcome);
    return true;
  });
  const rows = filtered.slice(0, 200).map(ev => ({
    cells: [
      dtTime(ev.date),
      outcomeStatus(ev.outcome),
      actorCell(ev),
      dtTwoLine(esc(ev.title), [
        ev.detail && esc(ev.detail),
        ev.ruleName && 'Rule: ' + esc(ev.ruleName),
        ev.actorKind === 'agent' && ev.clientName && 'Client (self-reported): ' + esc(ev.clientName),
        ev.reason && 'Agent reason: “' + esc(ev.reason) + '”'
      ].filter(Boolean).join(' · ')),
      ev.tool ? `<span class="ov-mono">${esc(ev.tool)}</span>` : '<span class="ov-faint">-</span>',
      ev.durationMs != null ? esc(ev.durationMs + ' ms') : '<span class="ov-faint">-</span>'
    ]
  }));
  const leaseRows = leases.map(l => ({
    cells: [
      dtTwoLine(esc(l.tokenName), esc((l.itemTitles || []).join(', '))),
      (l.envNames || []).length ? `<span class="ov-mono">${esc(l.envNames.join(', '))}</span>` : '<span class="ov-faint">-</span>',
      l.allowWhileLocked ? dtStatus('warning', 'Works while locked') : dtStatus('success', 'Ends at lock'),
      esc('Expires ' + rel(l.expiresAt)),
      esc(String(l.useCount || 0)),
      btn('End lease', { action: 'revoke-lease', data: { id: l.id }, variant: 'ghost', size: 'small' })
    ]
  }));
  const filters = [['all', 'All'], ['agents', 'Agents'], ['humans', 'People'], ['denied', 'Denied']];
  const actions = `${selectChipsHTML(filters, filter, 'activity-filter')}${kbdHTML('← →')}${btn('Export', { icon: 'download', action: 'export-activity', cls: 'ov-btn-icongap' })}${btn('End all agent sessions', { icon: 'lock', action: 'revoke-all-leases', variant: 'danger', cls: 'ov-btn-icongap' })}`;
  return `<div class="ov-page ov-page-console">
    ${consoleHeadHTML('Agent activity', `Every agent request, approval, denial, lease, and secret use. ${filtered.length > 200 ? 'Latest 200 of ' + filtered.length : filtered.length} event${filtered.length === 1 ? '' : 's'}. Secret values are never recorded.`, actions)}
    ${leases.length ? `<div class="ov-csection"><div class="ov-csection-head"><h2>Active agent sessions</h2><span class="ov-faint">${leases.length} lease${leases.length === 1 ? '' : 's'}${S.snap.retainedLeaseCount ? ' · ' + S.snap.retainedLeaseCount + ' keep working after lock' : ''}</span></div>
      ${dtHTML([{ label: 'Agent' }, { label: 'Env' }, { label: 'Lock' }, { label: 'Expires' }, { label: 'Uses', end: true }, { label: '', end: true }], leaseRows)}</div>` : ''}
    ${dtHTML([{ label: 'Time' }, { label: 'Status', min: '6.5rem' }, { label: 'Actor' }, { label: 'Action' }, { label: 'Tool' }, { label: 'Duration', end: true }], rows, { empty: { icon: 'brain', title: 'Quiet so far', text: 'When an agent asks for a secret, opens a lease, or saves a login, you see who, what, and why here.', action: btn('Connect an agent', { action: 'nav', data: { page: 'agents' } }) } })}
  </div>`;
}

/* ---------- Audit ---------- */

const AUDIT_FILTERS = {
  all: () => true,
  access: k => ['unlock', 'lock', 'secretCopied'].includes(k),
  items: k => ['itemCreated', 'itemUpdated', 'itemDeleted', 'itemRestored', 'itemPurged'].includes(k),
  team: k => ['memberAdded', 'memberUpdated', 'memberRemoved', 'shareChanged'].includes(k),
  agents: k => ['agentAccess', 'agentTokenCreated', 'agentTokenRevoked'].includes(k),
  settings: k => ['settingsChanged', 'masterPasswordChanged', 'export'].includes(k)
};
function auditPageHTML() {
  const all = auditEvents();
  const weekAgo = Date.now() - 7 * 86400000;
  const week = all.filter(e => e.date >= weekAgo).length;
  const filters = [['all', 'All'], ['access', 'Access'], ['items', 'Items'], ['agents', 'Agent'], ['settings', 'Settings']];
  const pred = AUDIT_FILTERS[S.auditFilter] || AUDIT_FILTERS.all;
  const list = all.filter(e => pred(e.kind));
  const rows = list.map(ev => {
    const meta = AUDIT[ev.kind] || { symbol: 'info', tint: '#aeaeae' };
    return { cells: [
      dtTime(ev.date),
      `<span class="ov-dt-event"><span class="ov-dt-event-icon" style="--tint:${meta.tint}">${icon(meta.symbol, 12)}</span>${esc(ev.title)}</span>`,
      actorCell(ev),
      ev.detail ? esc(ev.detail) : '<span class="ov-faint">-</span>'
    ] };
  });
  return `<div class="ov-page ov-page-console">
    ${consoleHeadHTML('Audit', `${plural(all.length, 'event')} recorded locally · ${week} in the last 7 days. The log is hash-chained, so changes to it are detected.`, selectChipsHTML(filters, S.auditFilter || 'all', 'audit-filter') + kbdHTML('← →'))}
    ${dtHTML([{ label: 'Time' }, { label: 'Event' }, { label: 'Actor' }, { label: 'Detail' }], rows, { empty: { icon: 'shield', title: 'Nothing in this view', text: 'Every change to your vault is logged here and chained, so an edit to the log is detected.', action: (S.auditFilter || 'all') !== 'all' ? btn('Show all events', { action: 'audit-filter', data: { filter: 'all' } }) : btn('Open activity', { action: 'nav', data: { page: 'activity' } }) } })}
  </div>`;
}

/* ---------- Settings ---------- */

function fmtBytes(n) {
  if (n == null) return 'Not saved yet';
  if (n < 1024) return n + ' B';
  if (n < 1048576) return (n / 1024).toFixed(1) + ' KB';
  return (n / 1048576).toFixed(1) + ' MB';
}
/* ---------- OpenCode Console settings recipe ----------
   Markup and utility classes taken from the live console settings pages
   (/settings/workspace, /security, /account): page head, sections with a
   data-dashboard-card, data-setting rows with a data-row-control slot. */
function ocPageHead(title, subtitle, action = '') {
  return `<div class="flex flex-wrap items-center justify-between gap-x-4 gap-y-2 mb-8"><div class="flex-1 min-w-[min(100%,12rem)]"><div class="flex items-center min-h-7"><h1 class="text-15 font-medium leading-5 select-none tracking-normal text-foreground">${esc(title)}</h1></div><div><p class="select-none text-pretty text-13 font-regular leading-5 tracking-[-0.04px] text-secondary">${esc(subtitle)}</p></div></div>${action ? `<div class="flex items-center gap-2">${action}</div>` : ''}</div>`;
}
function ocSection(id, title, rows, opts = {}) {
  return `<section class="mb-8" id="setting-${esc(id)}"><div class="flex flex-wrap items-center justify-between gap-x-4 gap-y-2 mb-3"><div class="flex-1 min-w-fit"><div class="flex items-center min-h-7"><h2 class="text-13 font-medium leading-5 select-none tracking-normal text-foreground">${esc(title)}</h2></div></div>${opts.action ? `<div class="flex items-center gap-2">${opts.action}</div>` : ''}</div><div data-dashboard-card class="rounded-md border-[0.5px] border-border-muted bg-surface p-5 divide-y-[0.5px] divide-border">${rows}</div></section>`;
}
function ocRow(title, description, control = '', opts = {}) {
  const desc = description ? `<p class="text-13 font-regular leading-5 tracking-[-0.04px] text-secondary max-w-[40rem] whitespace-normal text-pretty">${opts.rawDescription ? description : esc(description)}</p>` : '';
  return `<div data-setting${opts.id ? ` id="setting-${esc(opts.id)}"` : ''} class="flex justify-between py-5 first:pt-0 last:pb-0 items-center gap-6 max-sm:flex-col max-sm:items-start"><div class="min-w-0"><p class="text-13 font-medium leading-5 tracking-[-0.04px] ${opts.danger ? 'oc-text-danger' : 'text-foreground'}">${esc(title)}</p>${desc}</div><div data-row-control class="flex min-w-0 items-center empty:hidden shrink-0 gap-2">${control}</div></div>`;
}
/* A full-width row (forms, lists) inside a card. */
function ocBlockRow(inner) {
  return `<div data-setting class="py-5 first:pt-0 last:pb-0">${inner}</div>`;
}
function ocValue(text, opts = {}) {
  return `<span class="text-13 leading-5 tracking-[-0.04px] ${opts.mono ? 'ov-mono oc-value-mono' : ''} ${opts.muted ? 'text-secondary' : 'text-foreground'} ov-selectable">${esc(text)}</span>`;
}
/* Console select: a ghost button-v2 with the current value and a chevron. */
function ocSelect(id, options, current, action) {
  const sel = options.find(([v]) => String(v) === String(current)) || options[0];
  const opts = options.map(([value, label]) => ddOptionHTML(label, action, { value }, { selected: String(value) === String(current) })).join('');
  return `<div class="ov-dd ov-dd-right" data-dd="${esc(id)}"><button type="button" data-component="button-v2" data-size="normal" data-variant="ghost" data-action="toggle-dd" aria-haspopup="listbox" aria-label="${esc(id)}"><span class="pointer-events-none select-none inline-grid items-center justify-items-center"><span data-slot="button-content" class="pointer-events-none select-none col-start-1 row-start-1 inline-flex items-center justify-center gap-1.5"><span class="flex min-w-0 items-center gap-1.5"><span class="min-w-0 truncate">${esc(sel ? sel[1] : '')}</span>${icon('chevron-down', 12, 'oc-select-caret')}</span></span></span></button><div class="ov-dd-menu" role="listbox">${opts}</div></div>`;
}

function settingsWorkspaceHTML() {
  const snap = S.snap || {};
  const s = settings();
  const rulesCount = st() && st().agentRules ? st().agentRules.length : 0;
  return ocPageHead('Workspace', 'Manage your local vault, storage, and data.')
    + ocSection('general', 'General',
      ocRow('Name', 'This name is used for display only.', ocValue('Personal'))
      + ocRow('Vault file', snap.vaultPath || '', btn('Show in Finder', { action: 'reveal-vault-file', variant: 'ghost-muted' }), { id: 'vault-file' })
      + ocRow('Contents', `${vaults().length} vaults, ${tokens().length} agent tokens, ${rulesCount} rules.`, ocValue(`${activeItems().length} items`))
      + ocRow('Last saved', 'The vault is encrypted and saved after every change.', ocValue(snap.lastSavedAt ? rel(snap.lastSavedAt) : 'Not saved yet', { muted: true })))
    + settingsVaultsSectionHTML()
    + settingsSyncSectionHTML()
    + settingsTravelSectionHTML()
    + ocSection('background', 'Menu bar',
      ocRow('Keep in menu bar', 'Keep running after you close the window, so agent approval prompts can still appear.', switchHTML('set-keep-in-menubar', {}, s.keepInMenuBar !== false, 'Keep in menu bar')))
    + ocSection('data', 'Import and export',
      ocRow('Import', 'From 1Password (1PUX), Bitwarden JSON, an OpenPassword export, or CSV. You see a preview before anything is saved.', btn('Import file', { action: 'import-choose' }))
      + ocRow('Open shared item', 'Import an item someone sent you as an .opshare file. You need the share code too.', btn('Open file', { action: 'share-import' }))
      + ocRow('Encrypted backup', 'A copy of the encrypted vault. The master password and Secret Key are still required to open it.', btn('Export backup', { action: 'export-backup' }))
      + ocRow('Plain export', 'CSV and JSON exports are not encrypted. Delete them after use.', btn('Export CSV', { action: 'export-csv', variant: 'ghost-muted' }) + btn('Export JSON', { action: 'export-json', variant: 'ghost-muted' })));
}

function settingsSecurityHTML() {
  const snap = S.snap || {};
  const s = settings();
  const autoOpts = [[1, '1 minute'], [5, '5 minutes'], [15, '15 minutes'], [30, '30 minutes'], [60, '1 hour'], [0, 'Never']];
  const clipOpts = [[10, '10 seconds'], [30, '30 seconds'], [60, '1 minute'], [120, '2 minutes'], [0, 'Never']];
  const bioOn = !!s.biometricUnlockEnabled;
  const touchRow = snap.biometricHardware
    ? ocRow(snap.touchIDHardware ? 'Touch ID' : 'Unlock with Mac password', 'Unlock with Touch ID or your Mac login password. A new Mac still needs the master password and Secret Key.', switchHTML(bioOn ? 'disable-biometric' : 'enable-biometric', {}, bioOn, 'Quick unlock'))
    : ocRow('Quick unlock', 'This Mac has no Touch ID and no login password.', ocValue('Not available', { muted: true }));
  const pwForm = S.changePasswordOpen ? ocBlockRow(`<div class="ov-form-stack">
      <div class="ov-field"><label for="cp-current">Current password</label><input id="cp-current" class="ov-input" type="password" placeholder="Current master password" autocomplete="current-password"></div>
      <div class="ov-row">
        <div class="ov-field ov-grow"><label for="cp-new">New password</label><input id="cp-new" class="ov-input" type="password" placeholder="At least 10 characters" autocomplete="new-password"></div>
        <div class="ov-field ov-grow"><label for="cp-confirm">Confirm new password</label><input id="cp-confirm" class="ov-input" type="password" placeholder="Repeat the new password" autocomplete="new-password"></div>
      </div>
      <div class="ov-strength" id="cp-strength">${strengthBars(0, '#5c5c5c', 'New password strength')}</div>
      <div id="cp-error" class="ov-input-error" style="display:none;margin-top:0"></div>
      <div class="flex justify-end gap-2">${btn('Cancel', { action: 'toggle-change-password', variant: 'ghost' })}${btn('Update password', { action: 'change-password', variant: 'submit' })}</div>
    </div>`) : '';
  return ocPageHead('Security', 'Unlock, auto-lock, recovery, and encryption for this vault.', btn('Lock now', { action: 'lock' }))
    + ocSection('unlock', 'Unlock',
      touchRow
      + ocRow('Master password', 'Changing it rewraps the root key. Your data and Secret Key stay the same.', S.changePasswordOpen ? '' : btn('Change', { action: 'toggle-change-password' }))
      + pwForm
      + ocRow('Secret Key', 'Stored in your Keychain. Together with the master password it unlocks the vault on a new Mac.', btn('Copy', { action: 'reveal-secret-key', variant: 'ghost-muted' }) + btn('Save Emergency Kit', { action: 'save-recovery-sheet' }))
      + settingsRecoveryRowHTML())
    + ocSection('autolock', 'Auto-lock',
      ocRow('Lock after inactivity', 'Counts only real idle time on this Mac. Agent requests count as activity.', ocSelect('autolock', autoOpts, s.autoLockMinutes, 'set-autolock'))
      + ocRow('Lock when the display sleeps', 'The vault always locks when the Mac sleeps, the screen locks, or the user switches.', switchHTML('set-lock-display-sleep', {}, s.lockOnDisplaySleep !== false, 'Lock when the display sleeps'))
      + ocRow('Clear clipboard', 'Copied secrets are hidden from clipboard managers and removed after this time.', ocSelect('clipboard', clipOpts, s.clipboardClearSeconds, 'set-clipboard')))
    + ocSection('encryption', 'Encryption',
      ocRow('Master key', 'PBKDF2-HMAC-SHA256 with 600,000 rounds, combined with the Secret Key.', ocValue('2SKD', { mono: true }))
      + ocRow('Key hierarchy', 'The master key wraps a random root key. The root key wraps one 256-bit key per vault.', ocValue('3 levels', { mono: true }))
      + ocRow('Items', 'Each item is encrypted on its own and bound to its vault, ID, type, and version.', ocValue('AES-256-GCM', { mono: true }))
      + ocRow('Agent server', 'Agents connect only from this Mac.', ocValue('127.0.0.1', { mono: true })));
}

function settingsPrivacyHTML() {
  const snap = S.snap || {};
  const on = snap.usageEventsEnabled !== false;
  const sum = S.usageSummary;
  const counts = sum ? `${sum.lastSevenDays.toLocaleString('en-US')} in the last 7 days · ${sum.total.toLocaleString('en-US')} total` : null;
  const top = sum && sum.top && sum.top.length
    ? ocBlockRow(`<p class="text-13 font-medium leading-5 tracking-[-0.04px] text-foreground mb-3">Most used, last 7 days</p><div class="oc-event-list">${sum.top.map(t => `<div class="oc-event-row"><span class="ov-mono">${esc(t.name)}</span><span class="ov-mono text-secondary">${t.count.toLocaleString('en-US')}</span></div>`).join('')}</div>`)
    : '';
  return ocPageHead('Privacy', 'What OpenPassword records and sends.')
    + ocSection('usage', 'Usage events',
      ocRow('Record usage events', 'Saves the name of each action, page view, and shortcut in a local file. Never passwords, titles, URLs, or search text. Nothing is sent.', switchHTML('set-usage-events', {}, on, 'Record usage events'))
      + ocRow('Recorded events', counts || skelHTML(200), btn('Show in Finder', { action: 'reveal-usage-events', variant: 'ghost-muted' }), { rawDescription: !counts })
      + top
      + ocRow('Clear usage events', 'Deletes the local event file. This cannot be undone.', btn('Clear', { action: 'clear-usage-events', variant: 'danger' })))
    + ocSection('network', 'Network',
      ocRow('Breach check', 'Sends only the first 5 characters of each password hash to Have I Been Pwned. The password never leaves this Mac.', btn('Open Watchtower', { action: 'nav', data: { page: 'watchtower' }, variant: 'ghost-muted' }))
      + ocRow('Updates', 'Checks a signed update feed on GitHub. Nothing about your vault is sent.', ocValue(snap.updatesConfigured ? 'On' : 'Not set up in this build', { muted: !snap.updatesConfigured })))
    + ocSection('activity', 'Activity log',
      ocRow('Activity log', 'Every unlock, copy, reveal, and agent request is kept encrypted in your vault, in a tamper-evident chain.', btn('Open', { action: 'nav', data: { page: 'audit' } })));
}

function settingsAccountHTML() {
  const snap = S.snap || {};
  const user = curUser();
  return ocPageHead('Account', 'Your profile, updates, and app details.', btn('Lock vault', { action: 'lock' }))
    + ocSection('profile', 'General',
      ocRow('Name', 'Shown in the activity log and on shared items.', ocValue(user ? user.name : 'You'))
      + ocRow('Account', 'No account is needed. Your vault exists only on this Mac and in the sync folders you choose.', ocValue('Local', { mono: true })))
    + ocSection('updates', 'Updates',
      ocRow('Version', 'OpenPassword for macOS.', ocValue(snap.appVersion || 'Development build', { mono: true }))
      + (snap.updatesConfigured
        ? (snap.update && snap.update.version ? ocRow(`Version ${snap.update.version} is available`, snap.update.ready ? 'Downloaded and verified. The app restarts to finish.' : 'Downloading in the background.', btn('Update now', { action: 'update-now', variant: 'submit' })) : '')
          + ocRow('Automatic updates', 'Download signed updates in the background and show an Update now button.', switchHTML('set-auto-updates', {}, snap.autoUpdates !== false, 'Automatic updates'))
          + ocRow('Check for updates', 'Every update must carry a valid signature before it installs.', btn('Check now', { action: 'check-updates' }))
        : ocRow('Check for updates', 'This build has no update feed. Install a release build to get updates.', ocValue('Not available', { muted: true }))))
    + ocSection('about', 'About',
      ocRow('Open source', 'The app, local core, CLI, and MCP bridge are open source under AGPL-3.0.', ocValue('AGPL-3.0', { mono: true }))
      + ocRow('Not in this version', 'Cloud sync, shared team vaults, and mobile apps. Folder sync and one-item sharing work today.', ''));
}

function settingsPageHTML() {
  const tab = S.settingsTab === 'about' ? 'account' : S.settingsTab;
  const body = tab === 'security' ? settingsSecurityHTML()
    : tab === 'privacy' ? settingsPrivacyHTML()
    : tab === 'browser' ? settingsBrowserHTML()
    : tab === 'account' ? settingsAccountHTML()
    : settingsWorkspaceHTML();
  return `<div class="ov-page oc-settings-page"><div class="oc-settings-inner">${body}</div></div>`;
}

/* =========================================================================
   Modals
   ========================================================================= */

function modalShell(inner, extraClass = '') {
  return `<div class="ov-overlay" data-action="overlay-close"><div class="ov-modal ${extraClass}" role="dialog" aria-modal="true">${inner}</div></div>`;
}
function modalHeadHTML(title, subtitle, iconName, iconTint) {
  return `<div class="ov-modal-head">
    ${iconName ? `<span class="ov-type-icon" style="--tint:${iconTint || '#6bd586'};width:36px;height:36px">${icon(iconName, 17)}</span>` : ''}
    <div class="ov-modal-head-main"><h2 class="ov-modal-title">${esc(title)}</h2>${subtitle ? `<p class="ov-modal-sub">${esc(subtitle)}</p>` : ''}</div>
    ${iconBtn('close', 'close-modal', {}, { title: 'Close', size: 14 })}
  </div><div class="ov-modal-rule"></div>`;
}
function modalHTML() {
  if (!S.modal) return '';
  switch (S.modal.type) {
    case 'editor': return editorModalHTML();
    case 'itemPicker': return itemPickerModalHTML();
    case 'shortcuts': return shortcutsModalHTML();
    case 'confirm': return confirmModalHTML();
    case 'share': return shareModalHTML();
    case 'addMember': return addMemberModalHTML();
    case 'tokenNew': return tokenNewModalHTML();
    case 'tokenCreated': return tokenCreatedModalHTML();
    case 'recovery': return recoveryModalHTML();
    case 'recoveryCode': return recoveryCodeModalHTML();
    case 'share': return shareModalHTML();
    case 'shareImport': return shareImportModalHTML();
    case 'travel': return travelModalHTML();
    case 'vaultName': return vaultNameModalHTML();
    case 'import': return importModalHTML();
    case 'rule': return ruleModalHTML();
    default: return '';
  }
}
function closeModal() {
  if (S.modal && S.modal.type === 'import' && S.importPreview) {
    S.importPreview = null; S.importBusy = false;
    call('cancelImport');
  }
  S.modal = null; S.editor = null; S.editorError = null; S.confirm = null; S.share = null; S.shareImport = null; S.travel = null; S.vaultEdit = null; S.recoveryCode = null; S.recoveryFormOpen = null; S.shareVaultId = null; S.addMemberDraft = null; S.tokenDraft = null; S.tokenCreated = null; S.ruleDraft = null; S.picker = null;
  render();
}

function confirmModalHTML() {
  const c = S.confirm || {};
  return modalShell(`
    ${modalHeadHTML(c.title || 'Are you sure?', '', null)}
    <div class="ov-modal-body"><p class="ov-sub" style="margin:0">${esc(c.message || '')}</p></div>
    <div class="ov-modal-foot">
      ${btn('Cancel', { action: 'close-modal', variant: 'ghost' })}
      ${btn(c.confirmLabel || 'Confirm', { action: 'confirm-yes', variant: c.danger ? 'danger' : 'neutral' })}
    </div>`, 'ov-modal-sm');
}
function openConfirm(opts) {
  S.confirm = opts;
  S.modal = { type: 'confirm' };
  render();
}

/* ---------- Item editor ---------- */

function defaultItem(vaultId, type) {
  return {
    id: uid(), vaultID: vaultId || (vaults()[0] || {}).id || '', folderID: null, type: type || 'login', title: '',
    username: '', password: '', urls: [], notes: '', totpSecret: '', totpAlgorithm: 'SHA1', totpDigits: 6, totpPeriod: 30,
    apiKeyID: '', apiKeySecret: '', apiBaseURL: '', environment: '',
    cardholder: '', cardNumber: '', cardExpiry: '', cardCVV: '', fullName: '', email: '', phone: '', address: '',
    sshPublicKey: '', sshPrivateKey: '', customFields: [], tags: [], isFavorite: false, isPinned: false,
    version: 1, createdBy: '', updatedBy: '', createdAt: Date.now(), updatedAt: Date.now(), deletedAt: null, expiresAt: null, passwordHistory: [],
    extra: {}
  };
}
function uid() {
  try { if (window.crypto && crypto.randomUUID) return crypto.randomUUID(); } catch (e) {}
  const b = new Uint8Array(16);
  (window.crypto || window.msCrypto).getRandomValues(b);
  b[6] = (b[6] & 0x0f) | 0x40; b[8] = (b[8] & 0x3f) | 0x80;
  const h = Array.from(b).map(x => x.toString(16).padStart(2, '0')).join('');
  return `${h.slice(0, 8)}-${h.slice(8, 12)}-${h.slice(12, 16)}-${h.slice(16, 20)}-${h.slice(20)}`;
}
function openNewEditor(opts = {}) {
  const type = opts.type || 'login';
  const item = defaultItem(opts.vaultID || (S.vaultFilter || (vaults()[0] || {}).id), type);
  if (opts.password) item.password = opts.password;
  S.editor = { mode: 'new', item, tagsText: '', urlsText: '', error: null };
  S.modal = { type: 'editor' };
  render();
  setTimeout(() => { const el = document.getElementById('ed-title'); if (el) el.focus(); }, 40);
}
async function openEditorFor(id) {
  const res = await call('getItemForEdit', { id });
  if (!res || !res.ok || !res.item) { toast((res && res.error) || 'Item not found', 'circle-exclamation'); return; }
  const item = res.item;
  S.editor = { mode: 'edit', item, tagsText: (item.tags || []).join(', '), urlsText: (item.urls || []).join('\n'), error: null };
  S.modal = { type: 'editor' };
  render();
  setTimeout(() => { const el = document.getElementById('ed-title'); if (el) el.focus(); }, 40);
}
function editorCapture() {
  if (!S.editor) return;
  const g = id => { const el = document.getElementById(id); return el ? el.value : ''; };
  const it = S.editor.item;
  ['title','username','password','totpSecret','apiKeyID','apiKeySecret','apiBaseURL','environment','cardholder','cardNumber','cardExpiry','cardCVV','fullName','email','phone','address','sshPublicKey','sshPrivateKey','notes'].forEach(key => {
    const el = document.getElementById('ed-' + key);
    if (el) it[key] = el.value;
  });
  (TYPE_EXTRA[it.type] || []).forEach(f => {
    const el = document.getElementById('ed-extra-' + f.key);
    if (el) { it.extra = it.extra || {}; it.extra[f.key] = el.value; }
  });
  const tagsEl = document.getElementById('ed-tags');
  if (tagsEl) S.editor.tagsText = tagsEl.value;
  const urlsEl = document.getElementById('ed-urls');
  if (urlsEl) S.editor.urlsText = urlsEl.value;
  it.urls = (S.editor.urlsText || '').split('\n').map(s => s.trim()).filter(Boolean);
  const cfRows = Array.from(document.querySelectorAll('[data-cf-row]'));
  if (cfRows.length || (it.customFields || []).length) {
    const next = cfRows.map(row => {
      const idx = Number(row.dataset.index);
      const prev = it.customFields[idx] || { id: uid(), isSecret: false };
      const label = row.querySelector('[data-cf-label]').value;
      const val = row.querySelector('[data-cf-value]').value;
      return { id: prev.id, label, value: val, isSecret: !!prev.isSecret };
    });
    it.customFields = next;
  }
}
function edInput(label, id, value, opts = {}) {
  return `<div class="ov-field"><label for="${id}">${esc(label)}</label><input id="${id}" class="ov-input ${opts.mono ? 'ov-mono' : ''}" type="${opts.type || 'text'}" value="${esc(value || '')}" placeholder="${esc(opts.placeholder || '')}" autocomplete="off" spellcheck="false"></div>`;
}
function edTextarea(label, id, value, placeholder, minHeight = 72, mono = false) {
  return `<div class="ov-field"><label for="${id}">${esc(label)}</label><textarea id="${id}" class="ov-textarea ${mono ? 'ov-mono' : ''}" style="min-height:${minHeight}px" placeholder="${esc(placeholder)}" spellcheck="false">${esc(value || '')}</textarea></div>`;
}
function edExtraFields(it) {
  const fields = TYPE_EXTRA[it.type] || [];
  const ex = it.extra || {};
  const html = fields.map(f => edInput(f.label, 'ed-extra-' + f.key, ex[f.key], { placeholder: f.placeholder || '', mono: !!f.mono }));
  const out = [];
  for (let i = 0; i < html.length; i += 2) out.push(html[i + 1] ? `<div class="ov-row">${html[i]}${html[i + 1]}</div>` : html[i]);
  return out.join('');
}
function edPasswordField(it, label = 'Password') {
  return `<div class="ov-field"><label for="ed-password">${esc(label)}</label><div class="ov-text-input-row"><input id="ed-password" class="ov-input ov-mono" type="text" value="${esc(it.password || '')}" placeholder="Enter or generate a password" autocomplete="off" spellcheck="false">${btn('Generate', { icon: 'ov-icon-wand', action: 'editor-gen', cls: S.editor && S.editor.gen && S.editor.gen.open ? 'ov-btn-on' : '' })}</div>${editorGenPanelHTML()}</div>`;
}
function editorTypeFieldsHTML(it) {
  switch (it.type) {
    case 'wifi':
      return `${edExtraFields(it)}${edPasswordField(it, 'Wi-Fi password')}${edTextarea('Notes', 'ed-notes', it.notes, 'Add private notes…', 76)}`;
    case 'server':
    case 'database':
      return `${edExtraFields(it)}<div class="ov-row">${edInput('Username', 'ed-username', it.username, { placeholder: it.type === 'server' ? 'root' : 'postgres' })}</div>${edPasswordField(it)}
        ${edTextarea('Websites', 'ed-urls', S.editor.urlsText, 'Admin panel URL (one per line)', 58)}
        ${edTextarea('Notes', 'ed-notes', it.notes, 'Add private notes…', 76)}`;
    case 'bankAccount':
    case 'softwareLicense':
      return `${edExtraFields(it)}${edTextarea('Websites', 'ed-urls', S.editor.urlsText, 'https://example.com (one per line)', 58)}${edTextarea('Notes', 'ed-notes', it.notes, 'Add private notes…', 76)}`;
    case 'document':
      return `${edTextarea('Notes', 'ed-notes', it.notes, 'What is this document?', 90)}<div class="ov-item-sub">Save the item, then attach the file on the item page. Files are encrypted with their own key.</div>`;
    case 'login':
      return `${edInput('Username', 'ed-username', it.username, { placeholder: 'name@example.com or username' })}
        ${edPasswordField(it)}
        ${edInput('One-time code secret (TOTP)', 'ed-totpSecret', it.totpSecret, { placeholder: 'Base32 secret or otpauth:// URI', mono: true })}
        <div class="ov-row">
          <div class="ov-field ov-grow"><span class="ov-field-label">TOTP algorithm</span>${dropdownHTML('ed-totp-alg', it.totpAlgorithm || 'SHA1', 'lock', ['SHA1', 'SHA256', 'SHA512'].map(a => ddOptionHTML(a, 'editor-totp-alg', { value: a }, { selected: (it.totpAlgorithm || 'SHA1') === a })).join(''), { block: true })}</div>
          <div class="ov-field ov-grow"><span class="ov-field-label">TOTP digits</span>${dropdownHTML('ed-totp-digits', String(it.totpDigits || 6), 'lock', [6, 8].map(d => ddOptionHTML(String(d), 'editor-totp-digits', { value: d }, { selected: Number(it.totpDigits || 6) === d })).join(''), { block: true })}</div>
        </div>
        ${edTextarea('Websites', 'ed-urls', S.editor.urlsText, 'https://example.com (one per line)', 58)}
        ${edTextarea('Notes', 'ed-notes', it.notes, 'Add private notes…', 76)}`;
    case 'password':
      return `${edPasswordField(it)}
        ${edTextarea('Notes', 'ed-notes', it.notes, 'Add private notes…', 76)}`;
    case 'apiKey':
      return `<div class="ov-field"><label for="ed-apiKeySecret">API key</label><div class="ov-text-input-row"><input id="ed-apiKeySecret" class="ov-input ov-mono" type="text" value="${esc(it.apiKeySecret || '')}" placeholder="Paste or generate an API key" autocomplete="off" spellcheck="false">${btn('Generate', { icon: 'ov-icon-wand', action: 'editor-gen-key' })}</div></div>
        ${edInput('Key ID', 'ed-apiKeyID', it.apiKeyID, { placeholder: 'Optional key or project ID', mono: true })}
        <div class="ov-row">${edInput('Endpoint', 'ed-apiBaseURL', it.apiBaseURL, { placeholder: 'https://api.example.com/v1', mono: true })}${edInput('Environment', 'ed-environment', it.environment, { placeholder: 'Production' })}</div>
        ${edTextarea('Notes', 'ed-notes', it.notes, 'Add private notes…', 76)}`;
    case 'secureNote':
      return edTextarea('Note', 'ed-notes', it.notes, 'Write a secure note…', 160);
    case 'creditCard':
      return `${edInput('Cardholder', 'ed-cardholder', it.cardholder, { placeholder: 'Name on card' })}
        <div class="ov-row">${edInput('Card number', 'ed-cardNumber', it.cardNumber, { placeholder: '4242 4242 4242 4242', mono: true })}${edInput('Expiry', 'ed-cardExpiry', it.cardExpiry, { placeholder: 'MM/YY', mono: true })}${edInput('Security code', 'ed-cardCVV', it.cardCVV, { placeholder: '123', mono: true })}</div>
        ${edTextarea('Notes', 'ed-notes', it.notes, 'Add private notes…', 76)}`;
    case 'identity':
      return `<div class="ov-row">${edInput('Full name', 'ed-fullName', it.fullName, { placeholder: 'Full name' })}${edInput('Email', 'ed-email', it.email, { placeholder: 'name@example.com' })}</div>
        ${edInput('Phone', 'ed-phone', it.phone, { placeholder: '+49 151 00000000' })}
        ${edTextarea('Address', 'ed-address', it.address, 'Street, city, country', 64)}
        ${edTextarea('Notes', 'ed-notes', it.notes, 'Add private notes…', 76)}`;
    case 'sshKey':
      return `${edInput('Username', 'ed-username', it.username, { placeholder: 'ubuntu' })}
        ${edTextarea('Public key', 'ed-sshPublicKey', it.sshPublicKey, 'ssh-ed25519 AAAA…', 72, true)}
        ${edTextarea('Private key', 'ed-sshPrivateKey', it.sshPrivateKey, '-----BEGIN OPENSSH PRIVATE KEY-----', 100, true)}
        ${edTextarea('Notes', 'ed-notes', it.notes, 'Add private notes…', 76)}`;
    default: return '';
  }
}
function editorModalHTML() {
  if (!S.editor) return '';
  const it = S.editor.item;
  const meta = TYPES[it.type] || TYPES.login;
  const typeOpts = Object.keys(TYPES).map(t => ddOptionHTML(TYPES[t].title, 'editor-type', { value: t }, { selected: t === it.type })).join('');
  const vaultOpts = vaults().map(v => ddOptionHTML(v.name, 'editor-vault', { value: v.id }, { selected: v.id === it.vaultID })).join('');
  const vaultFolders = folders().filter(f => f.vaultID === it.vaultID);
  const folderOpts = ddOptionHTML('No folder', 'editor-folder', { value: '' }, { selected: !it.folderID }) + (vaultFolders.length ? '<div class="ov-dd-sep"></div>' : '') + vaultFolders.map(f => ddOptionHTML(f.name, 'editor-folder', { value: f.id }, { selected: f.id === it.folderID })).join('');
  const cfs = (it.customFields || []).map((cf, i) => `<div class="ov-row" data-cf-row data-index="${i}" style="align-items:center">
      <input class="ov-input" data-cf-label placeholder="Label" value="${esc(cf.label || '')}" style="width:150px;flex:none" autocomplete="off">
      <input class="ov-input" data-cf-value placeholder="Value" value="${esc(cf.value || '')}" style="flex:1" autocomplete="off">
      ${iconBtn(cf.isSecret ? 'outline-eye-slash' : 'eye', 'editor-toggle-cf', { index: i }, { title: cf.isSecret ? 'Marked as secret' : 'Mark as secret', cls: cf.isSecret ? 'ov-gold' : '' })}
      ${iconBtn('close', 'editor-remove-cf', { index: i }, { title: 'Remove field' })}
    </div>`).join('');
  const body = `<div class="ov-modal-body ov-scroll" style="padding-top:16px">
    <div class="ov-form-stack">
      <div class="ov-row">
        <div class="ov-field ov-grow"><span class="ov-field-label">Type</span>${dropdownHTML('ed-type', meta.title, meta.symbol, typeOpts, { block: true })}</div>
        <div class="ov-field ov-grow"><span class="ov-field-label">Vault</span>${dropdownHTML('ed-vault', vaultName(it.vaultID), vaultSymbolIcon((vaultById(it.vaultID) || {}).symbol), vaultOpts, { block: true })}</div>
        <div class="ov-field ov-grow"><span class="ov-field-label">Folder</span>${dropdownHTML('ed-folder', folderName(it.folderID) || 'No folder', 'folder', folderOpts, { block: true })}</div>
      </div>
      <div class="ov-field"><label for="ed-title">Name</label><input id="ed-title" class="ov-input" style="height:34px;font-size:14px" type="text" value="${esc(it.title || '')}" placeholder="e.g. GitHub, OpenAI API Key, Office WiFi" autocomplete="off" spellcheck="false"></div>
      ${editorTypeFieldsHTML(it)}
      ${edInput('Tags', 'ed-tags', S.editor.tagsText, { placeholder: 'work, dev, personal' })}
      <div>
        <div class="ov-inline" style="margin-bottom:8px"><span class="ov-eyebrow">Custom fields</span><span class="ov-spacer"></span>${btn('Add field', { icon: 'plus', action: 'editor-add-cf', size: 'small', variant: 'ghost' })}</div>
        ${cfs ? `<div class="ov-stack-sm">${cfs}</div>` : ''}
      </div>
      <div class="ov-switch-row">
        <div class="ov-switch-copy"><strong>Favorite</strong><span>Pin this item to Favorites for quick access.</span></div>
        ${switchHTML('editor-toggle-fav', {}, !!it.isFavorite)}
      </div>
    </div>
  </div>
  <div class="ov-modal-foot">
    <span class="ov-modal-error">${esc(S.editor.error || '')}</span>
    ${btn('Cancel', { action: 'close-modal', variant: 'outline' })}
    ${btn(S.editor.mode === 'edit' ? 'Save changes' : 'Add item', { icon: S.editor.mode === 'edit' ? 'check' : 'plus', action: 'editor-save', cls: 'ov-submit ov-btn-icongap' })}
  </div>`;
  return modalShell(`<div class="ov-modal-head">
      <span id="ed-preview-icon" style="display:inline-flex;flex:none">${itemLogoHTML(Object.assign({}, it, { urls: (S.editor.urlsText || '').split('\n').map(s => s.trim()).filter(Boolean) }), 'ov-type-icon-lg')}</span>
      <div class="ov-modal-head-main"><h2 class="ov-modal-title">${S.editor.mode === 'edit' ? 'Edit item' : 'New item'}</h2><p class="ov-modal-sub">${S.editor.mode === 'edit' ? 'Update fields and save your changes.' : 'Save a new item in an encrypted vault.'}</p></div>
      ${iconBtn('close', 'close-modal', {}, { title: 'Close', size: 14 })}
    </div><div class="ov-modal-rule"></div>${body}`, 'ov-modal-tall');
}
async function editorSave() {
  editorCapture();
  const it = S.editor.item;
  const title = (it.title || '').trim();
  if (!title) { S.editor.error = 'Add a name for this item.'; render(); return; }
  if (!vaultById(it.vaultID)) { S.editor.error = 'Choose a vault for this item.'; render(); return; }
  if (it.folderID && (!folderById(it.folderID) || folderById(it.folderID).vaultID !== it.vaultID)) it.folderID = null;
  it.title = title;
  const seen = new Set(); const tags = [];
  (S.editor.tagsText || '').split(',').forEach(piece => { const t = piece.trim().toLowerCase(); if (t && !seen.has(t)) { seen.add(t); tags.push(t); } });
  it.tags = tags;
  it.urls = (S.editor.urlsText || '').split('\n').map(s => s.trim()).filter(Boolean);
  const wasNew = S.editor.mode === 'new';
  const res = await call('upsertItem', { item: it });
  if (!res.ok) { S.editor.error = res.error || 'Could not save the item.'; render(); return; }
  if (res.snapshot) S.snap = res.snapshot;
  const savedId = res.itemId || it.id;
  S.modal = null; S.editor = null;
  if (wasNew) { S.page = 'items'; S.mode = 'all'; S.vaultFilter = null; S.folderFilter = null; S.itemQuery = ''; }
  S.selectedItemId = savedId;
  render();
  toast(wasNew ? 'Item added' : 'Item saved', 'check');
}

/* ---------- Share vault modal ---------- */

function shareModalHTML() {
  const v = vaultById(S.shareVaultId);
  if (!v) return '';
  const me = curUser();
  const rows = members().map(m => {
    const isMe = me && m.id === me.id;
    const role = (v.shares || []).find(s => s.memberID === m.id)?.role || '';
    let control;
    if (isMe) {
      control = `<span class="ov-dd-trigger" style="width:170px;height:30px;justify-content:center;font-size:12px;color:#6bd586;cursor:default;background:color-mix(in srgb,#6bd586 8%,transparent)">Owner · full access</span>`;
    } else {
      const opts = [ddOptionHTML('No access', 'share-role', { member: m.id, role: '' }, { selected: !role }), '<div class="ov-dd-sep"></div>'].concat(['viewer', 'editor', 'manager'].map(r => ddOptionHTML(vRoleLabel(r), 'share-role', { member: m.id, role: r }, { selected: role === r, sub: r === 'viewer' ? 'Can view and copy items' : r === 'editor' ? 'Can add and edit items' : 'Can edit items and people' }))).join('');
      control = dropdownHTML('share-' + m.id, role ? vRoleLabel(role) : 'No access', null, opts, { block: false, menuClass: 'ov-dd-right' });
    }
    return `<div class="ov-member-row" style="padding:10px 0">
      ${avatar(initialsOf(m.name), m.colorHex, 30)}
      <div class="ov-member-main"><div class="ov-member-name">${esc(m.name)}</div><div class="ov-member-email">${esc(m.email)}</div></div>
      ${control}
    </div>`;
  }).join('');
  return modalShell(`
    ${modalHeadHTML('Share ' + v.name, 'Choose who can open this vault and what they can do.', vaultSymbolIcon(v.symbol), '#' + v.tintHex)}
    <div class="ov-modal-body ov-scroll" style="padding-top:8px">${rows}
      <div class="ov-inline" style="align-items:flex-start;margin-top:14px;gap:8px">${icon('info', 13, 'ov-faint')}<span class="ov-faint" style="font-size:11px;line-height:17px">Access changes apply on this Mac now. Cloud sync will deliver them to people later.</span></div>
    </div>
    <div class="ov-modal-foot">${btn('Done', { icon: 'check', action: 'close-modal', cls: 'ov-submit ov-btn-icongap' })}</div>`, 'ov-modal-md');
}

/* ---------- Add member modal ---------- */

function addMemberModalHTML() {
  const d = S.addMemberDraft || { name: '', email: '', role: 'member', error: null };
  const roleOpts = ['member', 'admin', 'viewer'].map(r => ddOptionHTML(MEMBER_ROLE[r], 'add-member-role', { value: r }, { selected: r === d.role, sub: memberRoleDescription(r) })).join('');
  return modalShell(`
    ${modalHeadHTML('Add member', 'Members are stored locally on this Mac until cloud sync is added.', 'plus', '#6bd586')}
    <div class="ov-modal-body">
      <div class="ov-form-stack">
        <div class="ov-field"><label for="am-name">Name</label><input id="am-name" class="ov-input ov-input-lg" type="text" value="${esc(d.name || '')}" placeholder="Full name" autocomplete="off"></div>
        <div class="ov-field"><label for="am-email">Email</label><input id="am-email" class="ov-input ov-input-lg" type="text" value="${esc(d.email || '')}" placeholder="name@example.com" autocomplete="off" spellcheck="false"></div>
        <div class="ov-field"><span class="ov-field-label">Role</span>${dropdownHTML('am-role', MEMBER_ROLE[d.role] || 'Member', 'ov-icon-users', roleOpts, { block: true })}</div>
        ${d.error ? `<div class="ov-input-error" style="margin-top:0">${esc(d.error)}</div>` : ''}
      </div>
    </div>
    <div class="ov-modal-foot">${btn('Cancel', { action: 'close-modal', variant: 'outline' })}${btn('Add member', { icon: 'plus', action: 'add-member-save', cls: 'ov-submit ov-btn-icongap' })}</div>`, 'ov-modal-sm');
}

/* ---------- Agent token modals ---------- */

function tokenNewModalHTML() {
  const d = S.tokenDraft || { name: '', vaultIds: [], template: 'useOnly', expiresInHours: 168, allowWhileLocked: false, maxLeaseMinutes: 60, error: null };
  const ids = d.vaultIds || [];
  const templateRows = Object.keys(TOKEN_TEMPLATES).map(key => {
    const meta = TOKEN_TEMPLATES[key];
    const sel = d.template === key;
    return `<button type="button" class="ov-choice-row ${sel ? 'selected' : ''}" data-action="token-template" data-value="${key}"><span class="ov-radio-dot">${sel ? icon('check', 11) : ''}</span><span class="ov-choice-label">${esc(meta.label)}</span><span class="ov-choice-meta" style="text-align:right;max-width:58%">${esc(meta.desc)}</span></button>`;
  }).join('');
  const vaultRows = vaults().map(v => {
    const sel = ids.includes(v.id);
    return `<button type="button" class="ov-choice-row ${sel ? 'selected' : ''}" data-action="toggle-token-vault" data-vault="${esc(v.id)}"><span class="ov-checkbox">${icon('check', 11)}</span>${vaultIcon(v, 'ov-type-icon-sm')}<span class="ov-choice-label">${esc(v.name)}</span><span class="ov-choice-meta">${activeItems().filter(i => i.vaultID === v.id).length} items</span></button>`;
  }).join('');
  const expiryOpts = [[24, '24 hours'], [168, '7 days'], [720, '30 days'], [0, 'No expiry']].map(([val, label]) => ddOptionHTML(label, 'token-expiry', { value: val }, { selected: Number(d.expiresInHours) === val })).join('');
  const leaseOpts = [[60, '1 hour'], [480, '8 hours'], [1440, '24 hours (overnight runs)']].map(([val, label]) => ddOptionHTML(label, 'token-maxlease', { value: val }, { selected: Number(d.maxLeaseMinutes) === val })).join('');
  const expiryLabel = { 24: '24 hours', 168: '7 days', 720: '30 days', 0: 'No expiry' }[Number(d.expiresInHours)] || '7 days';
  const leaseLabel = { 60: '1 hour', 480: '8 hours', 1440: '24 hours (overnight runs)' }[Number(d.maxLeaseMinutes)] || '1 hour';
  return modalShell(`
    ${modalHeadHTML('New agent token', 'A token lets one local agent call MCP with a limited scope. It is shown once and stored hashed.', 'lock', '#6bd586')}
    <div class="ov-modal-body ov-scroll">
      <div class="ov-form-stack">
        <div class="ov-field"><label for="tk-name">Token name</label><input id="tk-name" class="ov-input ov-input-lg" type="text" value="${esc(d.name || '')}" placeholder="e.g. Claude Code, CI deploy bot" autocomplete="off"></div>
        <div class="ov-field"><span class="ov-field-label">Template</span>
          <div class="ov-stack-sm" style="margin-top:4px">${templateRows}</div>
        </div>
        <div class="ov-row">
          <div class="ov-field ov-grow"><span class="ov-field-label">Expires</span>${dropdownHTML('tk-expiry', expiryLabel, 'clock', expiryOpts, { block: true })}</div>
          <div class="ov-field ov-grow"><span class="ov-field-label">Longest lease</span>${dropdownHTML('tk-lease', leaseLabel, 'clock', leaseOpts, { block: true })}</div>
        </div>
        <div class="ov-inset" style="padding:10px 12px">${switchRowHTML({ title: 'Allow leases while the vault is locked', subtitle: 'Approved leases keep working after lock until they expire. You can end them any time.', action: 'token-toggle-lock', data: {}, on: !!d.allowWhileLocked })}</div>
        <div class="ov-field"><span class="ov-field-label">Vault access</span><span class="ov-input-hint" style="margin-top:0">Leave every vault off to allow all vaults, including new ones. Write tools default to the Agent inbox vault unless you name a vault.</span>
          <div class="ov-stack-sm" style="margin-top:4px">${vaultRows}</div>
        </div>
        ${d.error ? `<div class="ov-input-error" style="margin-top:0">${esc(d.error)}</div>` : ''}
      </div>
    </div>
    <div class="ov-modal-foot">${btn('Cancel', { action: 'close-modal', variant: 'outline' })}${btn('Create token', { icon: 'plus', action: 'token-create', cls: 'ov-submit ov-btn-icongap' })}</div>`, 'ov-modal-md');
}
function tokenCreatedModalHTML() {
  const tok = S.tokenCreated;
  if (!tok) return '';
  const stdioCfg = mcpConfigText().replace('op_your_token_here', tok.secret);
  const httpCfg = mcpHttpConfigText().replace('op_your_token_here', tok.secret);
  const templateLabel = TOKEN_TEMPLATES[tok.template] ? TOKEN_TEMPLATES[tok.template].label : 'token';
  return modalShell(`
    ${modalHeadHTML('Token created', 'Copy this token now. It is stored hashed and cannot be shown again.', 'shield', '#6bd586')}
    <div class="ov-modal-body ov-scroll">
      <div class="ov-stack">
        <div class="ov-field"><span class="ov-field-label">Token secret (${esc(templateLabel)})</span><div class="ov-text-input-row"><div class="ov-code-inline ov-mono" style="flex:1;overflow-wrap:anywhere">${esc(tok.secret)}</div>${btn('Copy', { icon: 'copy', action: 'copy-token-secret', cls: 'ov-btn-icongap' })}</div></div>
        ${tok.agentSetup ? `<div class="ov-field"><div class="ov-inline"><span class="ov-field-label" style="flex:1">Set up ${esc(tok.agentName)}: ${esc(tok.agentHint)}</span>${btn('Copy setup', { icon: 'copy', action: 'copy-agent-setup', size: 'small', variant: 'ghost', cls: 'ov-btn-icongap' })}</div><pre class="ov-code-block">${esc(agentSetupText(tok.agentSetup, tok.secret))}</pre><span class="ov-input-hint">${tok.agentSetup === 'claudeCode' ? 'Paste this into Terminal.' : 'Add this to the file, then restart ' + esc(tok.agentName) + '.'} OpenPassword does not change other apps' files.</span></div><details class="ov-details"><summary>Generic MCP config</summary>` : ''}
        <div class="ov-field"><div class="ov-inline"><span class="ov-field-label" style="flex:1">MCP client config (stdio bridge)</span>${btn('Copy config', { icon: 'copy', action: 'copy-token-config', size: 'small', variant: 'ghost', cls: 'ov-btn-icongap' })}</div><pre class="ov-code-block">${esc(stdioCfg)}</pre></div>
        <details class="ov-details"><summary>HTTP config instead</summary><pre class="ov-code-block" style="margin-top:8px">${esc(httpCfg)}</pre></details>${tok.agentSetup ? '</details>' : ''}
        <div class="ov-inset" style="padding:10px 12px"><span class="ov-muted" style="font-size:12px;line-height:18px">The agent gets only the ${esc(templateLabel)} permissions. Sensitive actions still need your approval in the app.</span></div>
      </div>
    </div>
    <div class="ov-modal-foot">${btn('Done', { icon: 'check', action: 'close-token-created', cls: 'ov-submit ov-btn-icongap' })}</div>`, 'ov-modal-md');
}
function mcpConfigTextFor(tokenSecret) {
  return mcpConfigText().replace('op_your_token_here', tokenSecret);
}

/* ---------- Recovery sheet modal ---------- */

function recoveryModalHTML() {
  const r = S.recovery;
  if (!r) return '';
  const bioHardware = S.snap && S.snap.biometricHardware;
  const bioOn = !!(st() && settings().biometricUnlockEnabled);
  return modalShell(`
    ${modalHeadHTML('Save your Secret Key', 'OpenPassword uses two secrets: your master password and this Secret Key. You need both to unlock your vault on another Mac.', 'ov-icon-shield', '#6bd586')}
    <div class="ov-modal-body ov-scroll">
      <div class="ov-stack">
        <div class="ov-field"><span class="ov-field-label">Secret Key</span>
          <div class="ov-code-block ov-mono" style="font-size:14px;letter-spacing:.4px;overflow-wrap:anywhere">${esc(r.secretKey || '')}</div>
          <div class="ov-inline" style="margin-top:8px;flex-wrap:wrap">
            ${btn('Copy Secret Key', { icon: 'copy', action: 'copy-recovery-key', cls: 'ov-btn-icongap' })}
            ${btn('Save Emergency Kit', { icon: 'download', action: 'save-recovery-sheet', cls: 'ov-btn-icongap' })}
            <span class="ov-spacer"></span>
            ${bioHardware ? (bioOn ? badge('TOUCH ID ON', 'green') : btn('Enable Touch ID', { icon: 'lock', action: 'enable-biometric', cls: 'ov-btn-icongap' })) : ''}
          </div>
        </div>
        <div class="ov-inset" style="padding:10px 12px"><div class="ov-inline" style="align-items:flex-start;gap:8px">${icon('info', 13, 'ov-faint')}<span class="ov-muted" style="font-size:12px;line-height:18px">A copy is stored in your macOS Keychain on this Mac. If you move the vault file to another Mac, OpenPassword asks for this Secret Key. Without it, nobody can recover the vault. Not even us.</span></div></div>
        ${r.error ? `<div class="ov-input-error" style="margin-top:0">${esc(r.error)}</div>` : ''}
      </div>
    </div>
    <div class="ov-modal-foot">${btn(r.firstRun ? 'I saved it, open my vault' : 'Done', { icon: 'check', action: 'close-recovery', cls: 'ov-submit ov-btn-icongap' })}</div>`, 'ov-modal-md');
}

/* ---------- Import preview modal ---------- */

function importModalHTML() {
  const p = S.importPreview;
  if (!p) return '';
  const titles = (p.titles || []).map(t => `<div class="ov-history-row" style="padding:7px 0"><div class="ov-history-main"><div class="ov-item-title" style="font-size:13px">${esc(t)}</div></div></div>`).join('');
  return modalShell(`
    ${modalHeadHTML('Import ' + p.count + ' item' + (p.count === 1 ? '' : 's'), 'Review before importing. Nothing has been saved yet.', 'download', '#6bd586')}
    <div class="ov-modal-body">
      <div class="ov-stack">
        <div class="ov-inset">
          <div class="ov-kv"><span>Format</span><span>${esc(p.format || '')}</span></div>
          <div class="ov-kv"><span>Items to import</span><span>${esc(String(p.count))}</span></div>
          <div class="ov-kv"><span>Destination vault</span><span>${esc(p.vault || '')}</span></div>
          ${p.skipped ? `<div class="ov-kv"><span>Skipped</span><span>${esc(String(p.skipped))}</span></div>` : ''}
        </div>
        ${titles ? `<div class="ov-inset" style="max-height:160px;overflow:auto">${titles}${p.count > 5 ? `<div class="ov-faint" style="font-size:11px;padding-top:6px">and ${p.count - 5} more</div>` : ''}</div>` : ''}
        <p class="ov-muted" style="font-size:12px;line-height:18px;margin:0">Imported items are encrypted as soon as they are saved. They are tagged with <span class="ov-mono">import</span> in their created-by field.</p>
      </div>
    </div>
    <div class="ov-modal-foot">${btn('Cancel', { action: 'import-cancel', variant: 'outline' })}${btn(S.importBusy ? 'Importing…' : 'Import ' + p.count + ' items', { icon: 'download', action: 'import-commit', cls: 'ov-submit ov-btn-icongap' })}</div>`, 'ov-modal-md');
}

/* ---------- Rule modal ---------- */

function ruleDraftFromRule(rule) {
  const fmt = m => String(Math.floor(m / 60)).padStart(2, '0') + ':' + String(m % 60).padStart(2, '0');
  return {
    id: rule ? rule.id : null,
    name: rule ? rule.name : '',
    effect: rule ? rule.effect : 'deny',
    enabled: rule ? rule.enabled !== false : true,
    subjectTokenIDs: rule ? (rule.subjectTokenIDs || []).slice() : [],
    actions: rule ? (rule.actions || []).slice() : [],
    vaultIDs: rule ? (rule.vaultIDs || []).slice() : [],
    windowEnabled: !!(rule && rule.windowStart != null && rule.windowEnd != null),
    windowStart: rule && rule.windowStart != null ? fmt(rule.windowStart) : '22:00',
    windowEnd: rule && rule.windowEnd != null ? fmt(rule.windowEnd) : '07:00',
    limitEnabled: !!(rule && rule.dailyLimit),
    dailyLimit: rule && rule.dailyLimit ? String(rule.dailyLimit) : '60',
    error: null
  };
}
function openRuleModal(rule) {
  S.ruleDraft = ruleDraftFromRule(rule);
  S.modal = { type: 'rule' };
  render();
  setTimeout(() => { const el = document.getElementById('rule-name'); if (el) el.focus(); }, 40);
}
function captureRuleDraft() {
  const d = S.ruleDraft;
  if (!d) return d;
  const nameEl = document.getElementById('rule-name');
  if (nameEl) d.name = nameEl.value;
  const startEl = document.getElementById('rule-window-start');
  const endEl = document.getElementById('rule-window-end');
  if (startEl) d.windowStart = startEl.value || d.windowStart;
  if (endEl) d.windowEnd = endEl.value || d.windowEnd;
  const limitEl = document.getElementById('rule-daily-limit');
  if (limitEl) d.dailyLimit = limitEl.value || d.dailyLimit;
  return d;
}
function parseTimeMinutes(value, fallback) {
  const m = String(value || '').match(/^(\d{1,2}):(\d{2})$/);
  if (!m) return fallback;
  return Math.max(0, Math.min(1439, Number(m[1]) * 60 + Number(m[2])));
}
function ruleModalHTML() {
  const d = S.ruleDraft;
  if (!d) return '';
  const effectRows = Object.keys(RULE_EFFECTS).map(key => `<button type="button" class="ov-choice-row ${d.effect === key ? 'selected' : ''}" data-action="rule-effect" data-value="${key}"><span class="ov-radio-dot">${d.effect === key ? icon('check', 11) : ''}</span><span class="ov-choice-label">${esc(RULE_EFFECTS[key].label)}</span><span class="ov-choice-meta" style="text-align:right;max-width:55%">${esc(RULE_EFFECTS[key].hint)}</span></button>`).join('');
  const tokenRows = tokens().map(t => { const sel = (d.subjectTokenIDs || []).includes(t.id); return `<button type="button" class="ov-choice-row ${sel ? 'selected' : ''}" data-action="rule-toggle-subject" data-id="${esc(t.id)}"><span class="ov-checkbox">${icon('check', 11)}</span><span class="ov-choice-label">${esc(t.name)}</span><span class="ov-choice-meta">${esc(TOKEN_TEMPLATES[t.template] ? TOKEN_TEMPLATES[t.template].label : '')}</span></button>`; }).join('');
  const actionRows = RULE_ACTIONS.map(([key, label]) => { const sel = (d.actions || []).includes(key); return `<button type="button" class="ov-chip ${sel ? 'selected' : ''}" data-action="rule-toggle-action" data-value="${key}">${esc(label)}</button>`; }).join('');
  const vaultRows = vaults().map(v => { const sel = (d.vaultIDs || []).includes(v.id); return `<button type="button" class="ov-choice-row ${sel ? 'selected' : ''}" data-action="rule-toggle-vault" data-id="${esc(v.id)}"><span class="ov-checkbox">${icon('check', 11)}</span>${vaultIcon(v, 'ov-type-icon-sm')}<span class="ov-choice-label">${esc(v.name)}</span></button>`; }).join('');
  return modalShell(`
    ${modalHeadHTML(d.id ? 'Edit rule' : 'New rule', 'Rules are checked before every agent tool call.', 'ov-icon-shield', '#6bd586')}
    <div class="ov-modal-body ov-scroll">
      <div class="ov-form-stack">
        <div class="ov-field"><label for="rule-name">Rule name</label><input id="rule-name" class="ov-input ov-input-lg" type="text" value="${esc(d.name || '')}" placeholder="e.g. No secret reveals at night" autocomplete="off" spellcheck="false"></div>
        <div class="ov-field"><span class="ov-field-label">When this rule matches</span><div class="ov-stack-sm" style="margin-top:4px">${effectRows}</div></div>
        <div class="ov-field"><span class="ov-field-label">Agents</span><span class="ov-input-hint" style="margin-top:0">Leave every agent off to apply the rule to all agents, including future tokens.</span>
          <div class="ov-stack-sm" style="margin-top:4px">${tokenRows || '<span class="ov-faint" style="font-size:12px">No agent tokens yet. The rule applies to all agents.</span>'}</div>
        </div>
        <div class="ov-field"><span class="ov-field-label">Actions</span><span class="ov-input-hint" style="margin-top:0">None selected means every action.</span>
          <div class="ov-chipbar" style="margin-top:4px;flex-wrap:wrap">${actionRows}</div>
        </div>
        <div class="ov-field"><span class="ov-field-label">Vaults</span><span class="ov-input-hint" style="margin-top:0">None selected means every vault.</span>
          <div class="ov-stack-sm" style="margin-top:4px">${vaultRows}</div>
        </div>
        <div class="ov-inset">
          ${switchRowHTML({ title: 'Only during a time window', subtitle: 'Useful for overnight agents. Windows can cross midnight.', action: 'rule-toggle-window', data: {}, on: !!d.windowEnabled })}
          ${d.windowEnabled ? `<div class="ov-row" style="margin-top:10px"><div class="ov-field ov-grow"><label for="rule-window-start">From</label><input id="rule-window-start" class="ov-input" type="time" value="${esc(d.windowStart || '22:00')}"></div><div class="ov-field ov-grow"><label for="rule-window-end">To</label><input id="rule-window-end" class="ov-input" type="time" value="${esc(d.windowEnd || '07:00')}"></div></div>` : ''}
        </div>
        <div class="ov-inset">
          ${switchRowHTML({ title: 'Only after a daily limit', subtitle: 'Counts matching actions since midnight, local time. Great for budgets and rate limits.', action: 'rule-toggle-limit', data: {}, on: !!d.limitEnabled })}
          ${d.limitEnabled ? `<div class="ov-field" style="margin-top:10px"><label for="rule-daily-limit">Actions per day before this rule applies</label><input id="rule-daily-limit" class="ov-input" type="number" min="1" max="100000" value="${esc(d.dailyLimit || '60')}"></div>` : ''}
        </div>
        ${d.error ? `<div class="ov-input-error" style="margin-top:0">${esc(d.error)}</div>` : ''}
      </div>
    </div>
    <div class="ov-modal-foot">${btn('Cancel', { action: 'close-modal', variant: 'outline' })}${btn(d.id ? 'Save rule' : 'Add rule', { icon: 'check', action: 'rule-save', cls: 'ov-submit ov-btn-icongap' })}</div>`, 'ov-modal-md');
}

/* ---------- Agent approval prompt ---------- */

function approvalTitle(p) {
  switch (p.kind) {
    case 'reveal': return 'Agent wants to reveal secret values';
    case 'use': return 'Agent wants to use a secret';
    case 'create': return 'Agent wants to create an item';
    case 'update': return 'Agent wants to update an item';
    case 'rotate': return 'Agent wants to rotate a secret';
    case 'trash': return 'Agent wants to move an item to Trash';
    case 'rule': return 'Approval required by a rule';
    default: return 'Agent is requesting access';
  }
}
function agentPromptHTML() {
  const p = S.agentPrompt;
  if (!p) return '';
  const reveal = p.kind === 'reveal';
  const options = Array.isArray(p.options) ? p.options : [];
  const durationLabel = m => m >= 60 ? 'Approve for ' + (Math.round(m / 60 * 10) / 10) + ' hour' + (m >= 120 ? 's' : '') : 'Approve for ' + m + ' minutes';
  const optionButtons = options.map(m => btn(durationLabel(m), { action: 'agent-approve-duration', data: { id: p.id, duration: m }, size: 'normal' })).join('');
  const needsPassword = p.requiresBiometric && !p.biometricAvailable;
  const busy = !!S.agentPromptBusy;
  return `<div class="ov-overlay ov-agent-overlay"><div class="ov-modal ${reveal ? 'ov-modal-sm' : 'ov-modal-md'} ov-agent-modal" role="alertdialog" aria-modal="true" aria-labelledby="ov-agent-title">
    <div class="ov-modal-head">
      <span class="ov-type-icon" style="--tint:${reveal ? '#f17471' : p.kind === 'rule' ? '#f2cf76' : '#6bd586'};width:38px;height:38px;flex:none">${icon(reveal ? 'eye' : p.kind === 'rule' ? 'ov-icon-shield' : 'shield', 18)}</span>
      <div class="ov-modal-head-main">
        <div class="ov-inline" style="gap:8px"><h2 class="ov-modal-title" id="ov-agent-title">${esc(approvalTitle(p))}</h2>${badge(reveal ? 'HIGH RISK' : 'ACTION REQUIRED', reveal ? 'red' : 'yellow')}</div>
        <p class="ov-modal-sub">${esc(p.tokenName || 'Agent')}${p.clientName ? ' · ' + esc(p.clientName) : ''}</p>
      </div>
    </div>
    <div class="ov-modal-rule"></div>
    <div class="ov-modal-body ov-scroll">
      <div class="ov-inset">
        <div class="ov-kv"><span>Agent</span><span>${esc(p.tokenName || '')}</span></div>
        ${p.clientName ? `<div class="ov-kv"><span>Client</span><span>${esc(p.clientName)}</span></div>` : ''}
        ${p.tool ? `<div class="ov-kv"><span>Tool</span><span class="ov-mono" style="font-size:11px">${esc(p.tool)}</span></div>` : ''}
        <div class="ov-kv"><span>${p.kind === 'use' ? 'Secrets' : 'Item'}</span><span>${esc(p.itemTitle || '')}</span></div>
        ${p.vaultName ? `<div class="ov-kv"><span>Vault</span><span>${esc(p.vaultName)}</span></div>` : ''}
        ${p.ruleName ? `<div class="ov-kv"><span>Rule</span><span>${esc(p.ruleName)}</span></div>` : ''}
        ${p.detail ? `<div class="ov-kv"><span>Details</span><span>${esc(p.detail)}</span></div>` : ''}
      </div>
      ${p.reason ? `<div class="ov-approval-reason"><span class="ov-eyebrow">Stated reason</span><div>“${esc(p.reason)}”</div></div>` : ''}
      ${p.riskText ? `<div class="ov-approval-risk ${reveal ? 'danger' : ''}">${icon(reveal ? 'warning' : 'ov-icon-shield', 13)}<span>${esc(p.riskText)}</span></div>` : ''}
      ${p.requiresBiometric ? (p.biometricAvailable ? `<div class="ov-muted" style="font-size:12px;line-height:18px;margin-top:10px">${icon('lock', 12)} Touch ID or your Mac password confirms this approval.</div>` : `<div class="ov-field" style="margin-top:12px"><label for="ov-agent-password">Master password required to approve</label><span class="ov-input-wrap">${icon('lock', 13)}<input id="ov-agent-password" class="ov-input" type="password" placeholder="Master password" autocomplete="off" spellcheck="false"></span></div>`) : ''}
      ${S.agentPromptError ? `<div class="ov-input-error" style="margin-top:10px">${esc(S.agentPromptError)}</div>` : ''}
      <p class="ov-muted" style="font-size:11px;line-height:17px;margin:12px 0 0">Requests timeout and deny after 120 seconds. Every approval and denial is recorded in Agent activity and Audit. Secret values are never logged.</p>
    </div>
    <div class="ov-modal-foot" style="flex-wrap:wrap;gap:8px">
      ${btn('Deny', { action: 'agent-deny', data: { id: p.id }, variant: 'ghost', size: 'large' })}
      <span class="ov-spacer"></span>
      ${optionButtons}
      ${btn(reveal ? 'Approve and reveal' : 'Approve once', { icon: 'check', action: 'agent-approve', data: { id: p.id }, variant: 'submit', size: 'large', cls: 'ov-btn-icongap' })}
    </div>
  </div></div>`;
}
async function decideAgentRequest(id, approved, durationMinutes) {
  if (S.agentPromptBusy) return;
  const p = S.agentPrompt;
  const passwordEl = document.getElementById('ov-agent-password');
  const password = passwordEl ? passwordEl.value : '';
  if (approved && p && p.requiresBiometric && !p.biometricAvailable && !password) {
    S.agentPromptError = 'Enter your master password to approve.';
    render();
    return;
  }
  S.agentPromptBusy = true;
  S.agentPromptError = '';
  render();
  const payload = { id, approved };
  if (durationMinutes != null) payload.durationMinutes = durationMinutes;
  if (password) payload.password = password;
  const res = await call('agentDecision', payload);
  S.agentPromptBusy = false;
  if (res && res.ok) {
    S.agentPrompt = null;
    S.agentPromptError = '';
    if (res.snapshot) S.snap = res.snapshot;
    render();
    toast(approved ? 'Agent request approved' : 'Agent request denied', approved ? 'check' : 'circle-x');
  } else {
    S.agentPromptError = (res && res.error) || 'Could not complete the request.';
    render();
  }
}

/* =========================================================================
   Actions
   ========================================================================= */

onAction('overlay-close', (el, e) => {
  if (e.target !== el) return;
  if (S.modal && S.modal.type === 'recovery' && S.recovery && S.recovery.firstRun) return;
  closeModal();
});
onAction('close-modal', () => closeModal());
onAction('close-token-created', () => { S.tokenCreated = null; S.modal = null; render(); });
onAction('close-recovery', () => { const firstRun = S.recovery && S.recovery.firstRun; S.recovery = null; S.modal = null; render(); if (firstRun) toast('Welcome to OpenPassword', 'check'); });
onAction('toggle-setup-demo', () => { S.setupDemo = !S.setupDemo; render(); });
onAction('do-setup', () => doSetup());
onAction('do-unlock', () => doUnlock());
onAction('do-unlock-biometric', () => doUnlockBiometric());
onAction('panic-lock', async () => { await panicLock(); });
onAction('agent-approve', el => decideAgentRequest(el.dataset.id, true, null));
onAction('agent-approve-duration', el => decideAgentRequest(el.dataset.id, true, Number(el.dataset.duration)));
onAction('agent-deny', el => decideAgentRequest(el.dataset.id, false, null));

/* ----- secret key, recovery, Touch ID ----- */
onAction('reveal-secret-key', async () => {
  const res = await call('revealSecretKey');
  if (!res || !res.ok) { toast((res && res.error) || 'Could not read the Secret Key', 'circle-exclamation'); return; }
  if (res.snapshot) S.snap = res.snapshot;
  await copyViaBridge(res.secretKey, 'Secret Key', null);
});
onAction('save-recovery-sheet', async () => {
  const res = await call('saveRecoverySheet');
  if (res.snapshot) S.snap = res.snapshot;
  if (res.ok && res.saved) { S.recovery = null; if (S.modal) S.modal = null; render(); toast('Emergency Kit saved', 'download'); }
  else if (res.ok === false) toast(res.error || 'Could not save the Emergency Kit', 'circle-exclamation');
});
onAction('copy-recovery-key', async () => { if (S.recovery && S.recovery.secretKey) await copyViaBridge(S.recovery.secretKey, 'Secret Key', null); });
onAction('enable-biometric', async () => {
  const res = await call('enableBiometric');
  if (res.snapshot) S.snap = res.snapshot;
  if (res.ok) { if (S.recovery) S.recovery.biometric = true; render(); toast('Touch ID unlock enabled', 'check'); }
  else { if (S.recovery) S.recovery.error = res.error || 'Could not enable Touch ID.'; render(); toast(res.error || 'Could not enable Touch ID', 'circle-exclamation'); }
});
onAction('disable-biometric', async () => {
  const res = await call('disableBiometric');
  if (res.snapshot) S.snap = res.snapshot;
  render();
  toast('Touch ID unlock turned off', 'lock');
});
onAction('confirm-yes', async () => {
  const c = S.confirm;
  if (!c || !c.onConfirm) return;
  S.modal = null; S.confirm = null;
  await c.onConfirm();
  render();
});

/* ----- items ----- */
onAction('select-item', el => { S.selectedItemId = el.dataset.id; refreshItemsBody(); });
onAction('set-vault-filter', el => { S.vaultFilter = el.dataset.vault || null; if (S.folderFilter && S.vaultFilter && (folderById(S.folderFilter) || {}).vaultID !== S.vaultFilter) S.folderFilter = null; render(); });
onAction('set-folder-filter', el => { S.folderFilter = el.dataset.folder || null; render(); });
onAction('new-item', () => openItemPicker());
onAction('new-item-type', el => { document.querySelectorAll('.ov-dd.open').forEach(x => x.classList.remove('open')); openNewEditor({ type: el.dataset.type || 'login' }); });
onAction('edit-item', el => { openEditorFor(el.dataset.id); });
onAction('toggle-favorite', async el => {
  const res = await call('toggleFavorite', { id: el.dataset.id });
  if (res.snapshot) S.snap = res.snapshot;
  render();
});
onAction('toggle-pinned', async el => {
  const res = await call('togglePinned', { id: el.dataset.id });
  if (res.snapshot) S.snap = res.snapshot;
  render();
});
onAction('reveal-field', async el => {
  const id = el.dataset.id; const key = el.dataset.key; const item = itemById(id);
  if (!item) return;
  const rk = id + ':' + key;
  if (S.revealed.has(rk)) { S.revealed.delete(rk); delete S.revealedValues[rk]; refreshItemsBody(); return; }
  const res = await call('getSecret', { id, key });
  if (!res || !res.ok) { toast((res && res.error) || 'Could not reveal value', 'circle-exclamation'); return; }
  if (res.snapshot) S.snap = res.snapshot;
  S.revealedValues[rk] = res.value;
  S.revealed.add(rk);
  refreshItemsBody();
});
onAction('copy-item', async el => { await copyStoredField(el.dataset.id, el.dataset.key, el.dataset.label || 'value'); });
onAction('copy-totp', async el => {
  const id = el.dataset.id;
  const res = await call('totp', { itemId: id });
  if (res && res.ok) await copyViaBridge(res.code, 'one-time code', id);
  else toast('Could not create one-time code', 'circle-exclamation');
});
onAction('open-url', async el => { if (el.dataset.url) await call('openExternal', { url: el.dataset.url }); });
onAction('delete-item', async el => {
  const id = el.dataset.id;
  const res = await call('deleteItem', { id });
  if (res.snapshot) S.snap = res.snapshot;
  if (res.ok === false) { toast(res.error || 'Could not delete item', 'circle-exclamation'); return; }
  if (S.selectedItemId === id) S.selectedItemId = null;
  render();
  toast('Moved to Trash', 'trash');
});
onAction('restore-item', async el => {
  const id = el.dataset.id;
  const res = await call('restoreItem', { id });
  if (res.snapshot) S.snap = res.snapshot;
  S.selectedItemId = id;
  render();
  toast('Item restored', 'reset');
});
onAction('purge-item', el => {
  const id = el.dataset.id;
  openConfirm({ title: 'Delete permanently?', message: 'This item cannot be recovered after this action.', confirmLabel: 'Delete permanently', danger: true, onConfirm: async () => {
    const res = await call('purgeItem', { id });
    if (res.snapshot) S.snap = res.snapshot;
    if (S.selectedItemId === id) S.selectedItemId = null;
    toast('Deleted permanently', 'trash');
  }});
});
onAction('empty-trash', () => {
  openConfirm({ title: 'Empty Trash?', message: `${plural(trashedItems().length, 'item')} will be deleted permanently. This cannot be undone.`, confirmLabel: 'Empty Trash', danger: true, onConfirm: async () => {
    const res = await call('emptyTrash', {});
    if (res.snapshot) S.snap = res.snapshot;
    S.selectedItemId = null;
    toast('Trash emptied', 'trash');
  }});
});

/* ----- editor ----- */
onAction('editor-type', el => { editorCapture(); S.editor.item.type = el.dataset.value; S.editor.error = null; render(); });
onAction('editor-vault', el => {
  editorCapture();
  S.editor.item.vaultID = el.dataset.value;
  if (S.editor.item.folderID) { const f = folderById(S.editor.item.folderID); if (!f || f.vaultID !== el.dataset.value) S.editor.item.folderID = null; }
  S.editor.error = null;
  render();
});
onAction('editor-folder', el => { editorCapture(); S.editor.item.folderID = el.dataset.value || null; render(); });
onAction('editor-totp-alg', el => { editorCapture(); S.editor.item.totpAlgorithm = el.dataset.value || 'SHA1'; render(); });
onAction('editor-totp-digits', el => { editorCapture(); S.editor.item.totpDigits = Number(el.dataset.value) || 6; render(); });
onAction('editor-gen-key', async () => {
  editorCapture();
  const res = await call('generate', { options: { mode: 'random', length: 36, numbers: true, symbols: false } });
  if (res && res.ok && S.editor) { S.editor.item.apiKeySecret = res.value; render(); }
});
onAction('editor-add-cf', () => {
  editorCapture();
  S.editor.item.customFields = S.editor.item.customFields || [];
  S.editor.item.customFields.push({ id: uid(), label: '', value: '', isSecret: false });
  render();
});
onAction('editor-remove-cf', el => { editorCapture(); S.editor.item.customFields.splice(Number(el.dataset.index), 1); render(); });
onAction('editor-toggle-cf', el => {
  editorCapture();
  const idx = Number(el.dataset.index);
  if (S.editor.item.customFields[idx]) S.editor.item.customFields[idx].isSecret = !S.editor.item.customFields[idx].isSecret;
  render();
});
onAction('editor-toggle-fav', () => { editorCapture(); S.editor.item.isFavorite = !S.editor.item.isFavorite; render(); });
onAction('editor-save', () => editorSave());

/* ----- watchtower ----- */
onAction('watch-filter', el => { S.watchFilter = el.dataset.filter || null; S.page = 'watchtower'; render({ resetScroll: true }); });
onAction('watch-clear', () => { S.watchFilter = null; S.page = 'watchtower'; render({ resetScroll: true }); });
onAction('open-item', el => { openItemInList(el.dataset.id); });
onAction('check-breaches', async () => {
  if (S.breachBusy) return;
  S.breachBusy = true;
  if (S.page === 'watchtower') render();
  const res = await call('checkBreaches');
  S.breachBusy = false;
  if (res && res.snapshot) S.snap = res.snapshot;
  if (S.page === 'watchtower') render();
  if (res && res.ok) {
    if (res.found > 0) toast(`${res.found} password${res.found === 1 ? '' : 's'} found in known breaches`, 'warning');
    else toast('No breached passwords found', 'check');
  } else {
    toast((res && res.error) || 'Breach check failed', 'circle-exclamation');
  }
});

/* ----- generator ----- */
onAction('gen-mode', el => {
  S.gen.mode = el.dataset.value; S.gen.result = null; S.gen.value = '';
  render();
  queueGenerate(0);
});
onAction('gen-regen', () => { queueGenerate(0); });
onAction('gen-toggle', el => {
  const key = el.dataset.key;
  if (key in S.gen) {
    S.gen[key] = !S.gen[key];
    el.classList.toggle('on', !!S.gen[key]);
    el.setAttribute('aria-checked', S.gen[key] ? 'true' : 'false');
    queueGenerate(0);
  }
});
onAction('gen-toggle-rule', el => {
  const key = el.dataset.key;
  if (key in S.gen) {
    S.gen[key] = !S.gen[key];
    el.classList.toggle('on', !!S.gen[key]);
    el.setAttribute('aria-checked', S.gen[key] ? 'true' : 'false');
    queueGenerate(0);
  }
});
onAction('gen-sep', el => {
  S.gen.separator = el.dataset.value || 'hyphen';
  S.gen.result = null; S.gen.value = '';
  render();
  queueGenerate(0);
});
function genKindLabel() { return S.gen.mode === 'memorable' ? 'passphrase' : S.gen.mode === 'pin' ? 'PIN' : 'password'; }
onAction('gen-copy', async () => {
  if (!S.gen.result) await requestGenerate();
  if (S.gen.result) {
    await call('recordGenerated', { value: S.gen.result.value, kind: genKindLabel() });
    await copyViaBridge(S.gen.result.value, genKindLabel(), null);
  }
});
onAction('gen-use', async () => {
  if (!S.gen.result) await requestGenerate();
  if (S.gen.result) {
    await call('recordGenerated', { value: S.gen.result.value, kind: genKindLabel() });
    openNewEditor({ type: 'login', password: S.gen.result.value });
  }
});
onAction('gen-hist-reveal', async el => {
  const id = el.dataset.id;
  S.genRevealed = S.genRevealed || {};
  if (S.genRevealed[id]) { delete S.genRevealed[id]; render(); return; }
  const res = await call('revealGenerated', { id });
  if (res.ok === false) { toast(res.error || 'Could not show this password', 'circle-exclamation'); return; }
  if (!S.snap || S.snap.phase !== 'unlocked') return; // locked while waiting: keep nothing
  S.genRevealed = S.genRevealed || {};
  S.genRevealed[id] = res.value;
  render();
});
onAction('gen-hist-copy', async el => {
  const res = await call('copyGenerated', { id: el.dataset.id });
  if (res.ok === false) { toast(res.error || 'Could not copy', 'circle-exclamation'); return; }
  render();
  markCopied(el);
  toast('Copied generated password', 'copy');
});
onAction('gen-hist-clear', async () => {
  const res = await call('clearGeneratorHistory', {});
  if (res.ok === false) { toast(res.error || 'Could not clear the history', 'circle-exclamation'); return; }
  S.genRevealed = {};
  render();
  toast('Generator history cleared', 'check');
});

/* ----- team (preview) ----- */
onAction('open-add-member', () => { S.addMemberDraft = { name: '', email: '', role: 'member', error: null }; S.modal = { type: 'addMember' }; render(); setTimeout(() => { const el = document.getElementById('am-name'); if (el) el.focus(); }, 40); });
onAction('add-member-role', el => {
  const d = S.addMemberDraft || {};
  const n = document.getElementById('am-name'); const em = document.getElementById('am-email');
  if (n) d.name = n.value; if (em) d.email = em.value;
  d.role = el.dataset.value; S.addMemberDraft = d; render();
});
onAction('add-member-save', async () => {
  const d = S.addMemberDraft || {};
  const n = document.getElementById('am-name'); const em = document.getElementById('am-email');
  d.name = n ? n.value : ''; d.email = em ? em.value : '';
  const name = d.name.trim(), email = d.email.trim().toLowerCase();
  if (!name) { d.error = "Enter the member's name."; S.addMemberDraft = d; render(); return; }
  if (!email.includes('@') || !email.includes('.')) { d.error = 'Enter a valid email address.'; S.addMemberDraft = d; render(); return; }
  const res = await call('addMember', { name, email, role: d.role || 'member' });
  if (!res.ok) { d.error = res.error || 'A member with this email already exists.'; S.addMemberDraft = d; render(); return; }
  if (res.snapshot) S.snap = res.snapshot;
  const added = res.memberName || name;
  S.modal = null; S.addMemberDraft = null;
  render();
  toast(`${added} added (preview only)`, 'check');
});
onAction('pick-member-role', async el => {
  document.querySelectorAll('.ov-dd.open').forEach(x => x.classList.remove('open'));
  const res = await call('updateMemberRole', { id: el.dataset.id, role: el.dataset.role });
  if (res.snapshot) S.snap = res.snapshot;
  if (res.ok === false) { toast(res.error || 'Could not update role', 'circle-exclamation'); return; }
  render();
  toast('Role updated (preview only)', 'check');
});
onAction('remove-member', el => {
  const id = el.dataset.id;
  const m = memberById(id);
  document.querySelectorAll('.ov-dd.open').forEach(x => x.classList.remove('open'));
  openConfirm({ title: `Remove ${m ? m.name : 'member'}?`, message: 'They lose access to every vault that is shared with them in this preview.', confirmLabel: 'Remove from team', danger: true, onConfirm: async () => {
    const res = await call('removeMember', { id });
    if (res.snapshot) S.snap = res.snapshot;
    toast('Member removed', 'check');
  }});
});
onAction('open-share', el => { S.shareVaultId = el.dataset.vault; S.modal = { type: 'share' }; render(); });
onAction('share-role', async el => {
  document.querySelectorAll('.ov-dd.open').forEach(x => x.classList.remove('open'));
  const res = await call('setShare', { vaultId: S.shareVaultId, memberId: el.dataset.member, role: el.dataset.role || null });
  if (res.snapshot) S.snap = res.snapshot;
  if (res.ok === false) { toast(res.error || 'Could not change access', 'circle-exclamation'); return; }
  render();
});

/* ----- agent tokens ----- */
onAction('toggle-agent', async () => {
  const res = await call('setAgentEnabled', { enabled: !settings().agentEnabled });
  if (res.snapshot) S.snap = res.snapshot;
  render();
});
onAction('open-new-token', () => {
  S.tokenDraft = { name: '', vaultIds: [], template: 'useOnly', expiresInHours: 168, allowWhileLocked: false, maxLeaseMinutes: 60, error: null };
  S.modal = { type: 'tokenNew' };
  render();
  setTimeout(() => { const el = document.getElementById('tk-name'); if (el) el.focus(); }, 40);
});
function tokenDraftCapture() {
  const d = S.tokenDraft;
  if (!d) return null;
  const nameEl = document.getElementById('tk-name');
  if (nameEl) d.name = nameEl.value;
  S.tokenDraft = d;
  return d;
}
onAction('toggle-token-vault', el => {
  const d = tokenDraftCapture(); if (!d) return;
  const id = el.dataset.vault;
  const set = new Set(d.vaultIds || []);
  if (set.has(id)) set.delete(id); else set.add(id);
  d.vaultIds = Array.from(set); S.tokenDraft = d; render();
});
onAction('token-template', el => { const d = tokenDraftCapture(); if (!d) return; d.template = el.dataset.value || 'useOnly'; S.tokenDraft = d; render(); });
onAction('token-expiry', el => { const d = tokenDraftCapture(); if (!d) return; d.expiresInHours = Number(el.dataset.value); S.tokenDraft = d; render(); });
onAction('token-maxlease', el => { const d = tokenDraftCapture(); if (!d) return; d.maxLeaseMinutes = Number(el.dataset.value); S.tokenDraft = d; render(); });
onAction('token-toggle-lock', () => { const d = tokenDraftCapture(); if (!d) return; d.allowWhileLocked = !d.allowWhileLocked; S.tokenDraft = d; render(); });
onAction('token-create', async () => {
  const d = tokenDraftCapture(); if (!d) return;
  const clean = (d.name || '').trim();
  if (!clean) { d.error = 'Enter a name for the token.'; S.tokenDraft = d; render(); return; }
  const res = await call('createToken', {
    name: clean, vaultIDs: d.vaultIds || [], template: d.template || 'useOnly',
    expiresInHours: Number(d.expiresInHours), allowWhileLocked: !!d.allowWhileLocked, maxLeaseMinutes: Number(d.maxLeaseMinutes) || 60
  });
  if (!res.ok) { d.error = res.error || 'Could not create the token.'; S.tokenDraft = d; render(); return; }
  if (res.snapshot) S.snap = res.snapshot;
  S.tokenDraft = null;
  S.tokenCreated = res.token ? Object.assign({}, res.token, d.agentSetup ? { agentSetup: d.agentSetup, agentHint: d.agentHint, agentName: d.agentName } : {}) : null;
  if (d.agentSetup) S.agentScan = null;
  S.modal = { type: 'tokenCreated' };
  render();
  toast('Agent token created', 'check');
});
onAction('revoke-token', el => {
  const id = el.dataset.id; const tok = tokens().find(t => t.id === id);
  openConfirm({ title: `Revoke ${tok ? tok.name : 'token'}?`, message: 'Agents that use this token lose access immediately, and every lease from this token ends. This cannot be undone.', confirmLabel: 'Revoke', danger: true, onConfirm: async () => {
    const res = await call('revokeToken', { id });
    if (res.snapshot) S.snap = res.snapshot;
    toast('Token revoked', 'check');
  }});
});
onAction('copy-token-secret', async () => { if (S.tokenCreated) await copyViaBridge(S.tokenCreated.secret, 'agent token', null); });
onAction('copy-agent-setup', async () => { if (S.tokenCreated && S.tokenCreated.agentSetup) await copyViaBridge(agentSetupText(S.tokenCreated.agentSetup, S.tokenCreated.secret), 'Setup', null); });
onAction('copy-token-config', async () => { if (S.tokenCreated) await copyViaBridge(mcpConfigText().replace('op_your_token_here', S.tokenCreated.secret), 'MCP config', null); });

/* ----- MCP ----- */
onAction('copy-endpoint', async () => { await copyViaBridge(mcpEndpoint(), 'MCP endpoint', null); });
onAction('copy-mcp-config', async () => { await copyViaBridge(mcpConfigText(), 'MCP config', null); });
onAction('copy-mcp-http-config', async () => { await copyViaBridge(mcpHttpConfigText(), 'MCP HTTP config', null); });
onAction('copy-curl', async () => { await copyViaBridge(mcpCurlText(), 'curl command', null); });

/* ----- rules ----- */
onAction('new-rule', () => openRuleModal(null));
onAction('edit-rule', el => { const rule = ((st() && st().agentRules) || []).find(r => r.id === el.dataset.id); if (rule) openRuleModal(rule); });
onAction('rule-effect', el => { captureRuleDraft(); S.ruleDraft.effect = el.dataset.value || 'deny'; render(); });
onAction('rule-toggle-subject', el => {
  captureRuleDraft();
  const id = el.dataset.id;
  const set = new Set(S.ruleDraft.subjectTokenIDs || []);
  if (set.has(id)) set.delete(id); else set.add(id);
  S.ruleDraft.subjectTokenIDs = Array.from(set);
  render();
});
onAction('rule-toggle-action', el => {
  captureRuleDraft();
  const value = el.dataset.value;
  const set = new Set(S.ruleDraft.actions || []);
  if (set.has(value)) set.delete(value); else set.add(value);
  S.ruleDraft.actions = RULE_ACTIONS.map(x => x[0]).filter(k => set.has(k));
  render();
});
onAction('rule-toggle-vault', el => {
  captureRuleDraft();
  const id = el.dataset.id;
  const set = new Set(S.ruleDraft.vaultIDs || []);
  if (set.has(id)) set.delete(id); else set.add(id);
  S.ruleDraft.vaultIDs = Array.from(set);
  render();
});
onAction('rule-toggle-window', () => { captureRuleDraft(); S.ruleDraft.windowEnabled = !S.ruleDraft.windowEnabled; render(); });
onAction('rule-toggle-limit', () => { captureRuleDraft(); S.ruleDraft.limitEnabled = !S.ruleDraft.limitEnabled; render(); });
onAction('rule-toggle-enabled', async el => {
  const res = await call('toggleRule', { id: el.dataset.id });
  if (res.snapshot) S.snap = res.snapshot;
  if (res.ok === false) { toast(res.error || 'Could not update the rule', 'circle-exclamation'); return; }
  render();
});
onAction('delete-rule', el => {
  const id = el.dataset.id;
  const rule = ((st() && st().agentRules) || []).find(r => r.id === id);
  openConfirm({ title: `Delete "${rule ? rule.name : 'rule'}"?`, message: 'Agent requests will no longer be checked against this rule.', confirmLabel: 'Delete rule', danger: true, onConfirm: async () => {
    const res = await call('deleteRule', { id });
    if (res.snapshot) S.snap = res.snapshot;
    toast('Rule deleted', 'trash');
  }});
});
onAction('rule-save', async () => {
  const d = captureRuleDraft(); if (!d) return;
  const name = (d.name || '').trim();
  if (!name) { d.error = 'Give the rule a name.'; S.ruleDraft = d; render(); return; }
  const startMin = parseTimeMinutes(d.windowStart, 22 * 60);
  const endMin = parseTimeMinutes(d.windowEnd, 7 * 60);
  let dailyLimit = null;
  if (d.limitEnabled) {
    const n = Number(d.dailyLimit);
    if (!Number.isFinite(n) || n < 1) { d.error = 'Enter a daily limit of at least 1.'; S.ruleDraft = d; render(); return; }
    dailyLimit = Math.floor(n);
  }
  const rule = {
    id: d.id || null, name, enabled: d.enabled !== false, effect: d.effect || 'deny',
    subjectTokenIDs: d.subjectTokenIDs || [], actions: d.actions || [], vaultIDs: d.vaultIDs || [], itemTypes: [],
    windowStart: d.windowEnabled ? startMin : null, windowEnd: d.windowEnabled ? endMin : null, dailyLimit
  };
  const res = await call(d.id ? 'updateRule' : 'createRule', { rule });
  if (!res.ok) { d.error = res.error || 'Could not save the rule.'; S.ruleDraft = d; render(); return; }
  if (res.snapshot) S.snap = res.snapshot;
  S.ruleDraft = null; S.modal = null;
  render();
  toast(d.id ? 'Rule saved' : 'Rule added', 'check');
});

/* ----- activity ----- */
onAction('activity-filter', el => { S.activityFilter = el.dataset.filter || 'all'; render(); });
onAction('revoke-lease', async el => {
  const res = await call('revokeLease', { id: el.dataset.id });
  if (res.snapshot) S.snap = res.snapshot;
  render();
  toast('Agent lease ended', 'lock');
});
onAction('revoke-all-leases', () => {
  openConfirm({ title: 'End all agent sessions?', message: 'Every active lease and running agent session ends now. Agents must request new access.', confirmLabel: 'End all sessions', danger: true, onConfirm: async () => {
    const res = await call('revokeAllLeases', {});
    if (res.snapshot) S.snap = res.snapshot;
    toast('All agent sessions ended', 'lock');
  }});
});
onAction('export-activity', async () => {
  const res = await call('exportActivity', {});
  if (res.ok && res.saved) toast('Activity exported', 'download');
  else if (res.ok === false) toast(res.error || 'Could not export activity', 'circle-exclamation');
});

/* ----- audit ----- */
onAction('audit-filter', el => { S.auditFilter = el.dataset.filter || 'all'; render(); });

/* ----- import / export ----- */
onAction('import-choose', async () => {
  const res = await call('chooseImportFile', {});
  if (!res || !res.ok) {
    if (res && res.snapshot) S.snap = res.snapshot;
    toast((res && res.error) || 'Could not import the file', 'circle-exclamation');
    render();
    return;
  }
  if (res.preview) { S.importPreview = res.preview; S.modal = { type: 'import' }; render(); return; }
  if (res.snapshot) S.snap = res.snapshot;
  render();
});
onAction('import-commit', async () => {
  if (S.importBusy) return;
  S.importBusy = true; render();
  const res = await call('commitImport', {});
  S.importBusy = false;
  if (res.snapshot) S.snap = res.snapshot;
  S.importPreview = null; S.modal = null;
  render();
  if (res.ok) toast(`Imported ${res.imported || 0} item${res.imported === 1 ? '' : 's'}`, 'download');
  else toast(res.error || 'Could not import items', 'circle-exclamation');
});
onAction('import-cancel', async () => {
  const res = await call('cancelImport', {});
  if (res.snapshot) S.snap = res.snapshot;
  S.importPreview = null; S.modal = null;
  render();
});
onAction('export-csv', () => {
  openConfirm({ title: 'Export unencrypted CSV?', message: 'This file will contain every password, API key, and note in plain text. Anyone who opens it can read your secrets. Store it somewhere safe and delete it when you are done.', confirmLabel: 'Choose file and export', danger: true, onConfirm: async () => {
    const res = await call('exportCSV', {});
    if (res.snapshot) S.snap = res.snapshot;
    if (res.ok && res.saved) toast('CSV export saved', 'download');
    else if (res.ok === false) toast(res.error || 'Could not export', 'circle-exclamation');
  }});
});
onAction('export-json', () => {
  openConfirm({ title: 'Export unencrypted JSON?', message: 'This file will contain every password, API key, and note in plain text. Anyone who opens it can read your secrets. Store it somewhere safe and delete it when you are done.', confirmLabel: 'Choose file and export', danger: true, onConfirm: async () => {
    const res = await call('exportJSON', {});
    if (res.snapshot) S.snap = res.snapshot;
    if (res.ok && res.saved) toast('JSON export saved', 'download');
    else if (res.ok === false) toast(res.error || 'Could not export', 'circle-exclamation');
  }});
});

/* ----- settings ----- */
onAction('set-lock-display-sleep', async () => { const next = !(settings().lockOnDisplaySleep !== false); const res = await call('setLockOnDisplaySleep', { enabled: next }); if (res.snapshot) S.snap = res.snapshot; else if (S.snap && S.snap.settings) S.snap.settings.lockOnDisplaySleep = next; render(); toast(next ? 'Locks when the display sleeps' : 'Stays unlocked when the display sleeps', 'check'); });
onAction('set-autolock', async el => { const res = await call('setAutoLock', { minutes: Number(el.dataset.value) }); if (res.snapshot) S.snap = res.snapshot; render(); toast('Auto-lock updated', 'check'); });
onAction('set-keep-in-menubar', async () => {
  const next = !(settings().keepInMenuBar !== false);
  const res = await call('setKeepInMenuBar', { enabled: next });
  if (res.snapshot) S.snap = res.snapshot;
  render();
  toast(next ? 'OpenPassword will stay in the menu bar' : 'OpenPassword will quit when the window closes', 'check');
});
onAction('toggle-change-password', () => { S.changePasswordOpen = !S.changePasswordOpen; render(); if (S.changePasswordOpen) setTimeout(() => { const i = document.getElementById('cp-current'); if (i) i.focus(); }, 20); });
onAction('reveal-vault-file', async () => { const res = await call('revealVaultFile'); if (res.ok === false) toast(res.error || 'Could not show the vault file', 'circle-exclamation'); });
async function loadUsageSummary() {
  const res = await call('usageEventsSummary');
  if (res && res.ok) { S.usageSummary = res.summary; if (S.page === 'settings' && S.settingsTab === 'privacy') render(); }
}
onAction('set-usage-events', async () => {
  const next = !(S.snap && S.snap.usageEventsEnabled !== false);
  const res = await call('setUsageEvents', { enabled: next });
  if (res.snapshot) S.snap = res.snapshot;
  render(); loadUsageSummary();
  toast(next ? 'Usage events are recorded on this Mac' : 'Usage events are off', 'check');
});
onAction('reveal-usage-events', async () => { flushTrack(); await call('revealUsageEvents'); });
onAction('clear-usage-events', () => {
  openConfirm({ title: 'Clear usage events?', message: 'This deletes the local event file. It cannot be undone.', confirmLabel: 'Clear events', danger: true, onConfirm: async () => { trackQueue.length = 0; await call('clearUsageEvents'); S.usageSummary = null; loadUsageSummary(); toast('Usage events cleared', 'check'); } });
});
onAction('set-auto-updates', async () => { const next = !(S.snap && S.snap.autoUpdates !== false); const res = await call('setAutoUpdates', { enabled: next }); if (res.snapshot) S.snap = res.snapshot; render(); toast(next ? 'Automatic updates on' : 'Automatic updates off', 'check'); });
onAction('update-now', async () => { flushTrack(); const res = await call('updateNow'); if (res.ok === false) toast(res.error || 'Could not start the update', 'circle-exclamation'); });
onAction('check-updates', async () => { const res = await call('checkForUpdates'); if (res.ok === false) toast(res.error || 'Updates are not available in this build', 'circle-exclamation'); });
onAction('set-clipboard', async el => { const res = await call('setClipboard', { seconds: Number(el.dataset.value) }); if (res.snapshot) S.snap = res.snapshot; render(); toast('Clipboard timer updated', 'check'); });
function setCpError(msg) { const el = document.getElementById('cp-error'); if (!el) return; el.textContent = msg || ''; el.style.display = msg ? 'block' : 'none'; }
function updateCpStrength() {
  const pw = document.getElementById('cp-new'); const box = document.getElementById('cp-strength');
  if (!pw || !box) return;
  const info = strengthInfo(pw.value);
  box.innerHTML = strengthBars(info.level, info.hex, pw.value ? info.label : 'New password strength');
}
document.addEventListener('input', e => {
  if (e.target.id === 'cp-new') updateCpStrength();
  if (e.target.id === 'cp-current' || e.target.id === 'cp-new' || e.target.id === 'cp-confirm') setCpError('');
});
onAction('change-password', async () => {
  const cur = (document.getElementById('cp-current') || {}).value || '';
  const nw = (document.getElementById('cp-new') || {}).value || '';
  const cf = (document.getElementById('cp-confirm') || {}).value || '';
  if (!cur) { setCpError('Enter your current master password.'); return; }
  if (nw.length < 10) { setCpError('The new password needs at least 10 characters.'); return; }
  if (strengthInfo(nw).level < 2) { setCpError('Use a mix of letters, numbers, or symbols so the password is at least Fair.'); return; }
  if (nw !== cf) { setCpError('The new passwords do not match.'); return; }
  const res = await call('changePassword', { current: cur, new: nw });
  if (res.snapshot) S.snap = res.snapshot;
  if (!res.ok) { setCpError(res.error || 'The current password is not correct.'); return; }
  S.changePasswordOpen = false;
  render();
  toast('Master password changed', 'check');
});
onAction('export-backup', async () => {
  const res = await call('exportBackup', {});
  if (res.snapshot) S.snap = res.snapshot;
  if (res.ok && res.saved) { render(); toast('Backup saved', 'check'); }
});

function updateEditorLogoPreview() {
  if (!S.modal || S.modal.type !== 'editor' || !S.editor) return;
  const holder = document.getElementById('ed-preview-icon');
  if (!holder) return;
  const it = S.editor.item;
  const urlsEl = document.getElementById('ed-urls');
  const baseEl = document.getElementById('ed-apiBaseURL');
  const temp = Object.assign({}, it, {
    urls: (urlsEl ? urlsEl.value : (S.editor.urlsText || '')).split('\n').map(s => s.trim()).filter(Boolean),
    apiBaseURL: baseEl ? baseEl.value : (it.apiBaseURL || '')
  });
  holder.innerHTML = itemLogoHTML(temp, 'ov-type-icon-lg');
}
document.addEventListener('input', e => {
  if (['ed-urls', 'ed-apiBaseURL', 'ed-title'].includes(e.target.id)) updateEditorLogoPreview();
});

/* =========================================================================
   After render hook
   ========================================================================= */
function afterRender() {
  if (typeof updateTOTPElements === 'function') updateTOTPElements();
  if (typeof window.__ovInk === 'function') window.__ovInk();
  if (S.page === 'generator') {
    if (!S.gen.result) queueGenerate(0);
  }
}

/* ---------- Settings > Browser (browser extension, BrowserBridge.swift) ---------- */
function settingsBrowserHTML() {
  const b = S.browserStatus;
  if (!b) return ocPageHead('Browser', 'Autofill, save, and passkeys in Chrome, Arc, Brave, Edge, and Chromium.') + ocSection('browser-host', 'Browser support', ocRow('Status', '', skelHTML(140)) + ocRow('Extension', '', skelHTML(96)));
  const rows = (b.browsers || []).map(x => {
    const state = x.installed ? (x.current ? badge('INSTALLED', 'green') : badge('UPDATE NEEDED', 'yellow')) : (x.detected ? ocValue('Not installed', { muted: true }) : ocValue('Browser not found', { muted: true }));
    return ocRow(x.name, x.installed ? 'The extension can start OpenPassword in this browser.' : (x.detected ? 'Click Install browser support to connect this browser.' : 'Not installed on this Mac.'), state);
  }).join('');
  const seen = b.lastSeenAt ? rel(b.lastSeenAt) : 'Never';
  return ocPageHead('Browser', 'Autofill in Safari, in apps, and in Chrome, Arc, Brave, Edge, and Chromium.', btn('Install browser support', { action: 'browser-install', variant: 'submit' }))
    + autofillSectionHTML()
    + ocSection('browser-host', 'Browsers', rows)
    + ocSection('browser-extension', 'Extension',
      ocRow('Extension last seen', 'The last request from the OpenPassword extension.', ocValue(seen, { muted: !b.lastSeenAt }))
      + ocRow('Extension ID', 'Only this extension may start the OpenPassword browser host.', ocValue(b.extensionID || '', { mono: true }))
      + ocRow('Pairing', 'A random secret in the vault folder, readable only by your user. The app keeps only its hash.', ocValue(b.paired ? 'Paired' : 'Not paired', { muted: !b.paired }))
      + ocRow('Host program', b.hostAvailable ? b.hostPath : 'The host program is missing from this build.', ocValue(b.hostAvailable ? 'Found' : 'Missing', { muted: !b.hostAvailable })))
    + ocSection('browser-safety', 'How it works',
      ocRow('Autofill', 'Fills only after you click, and only on the website the login is saved for. Every fill is in the activity log.', '')
      + ocRow('Passkeys', 'Creating and using a passkey needs Touch ID or your password in OpenPassword. Other passkeys still work in the browser.', ''));
}
/* macOS AutoFill (Safari and password fields in apps), AutoFillSupport.swift */
function autofillSectionHTML() {
  const a = S.autofillStatus;
  if (!a) return ocSection('autofill', 'Safari and apps', ocRow('Status', '', skelHTML(140)));
  if (!a.bundled) return ocSection('autofill', 'Safari and apps', ocRow('macOS AutoFill', 'Part of the signed OpenPassword app. This build does not include it.', ocValue('Not in this build', { muted: true })));
  const state = a.enabled ? badge('ON', 'green') : (a.canRequest ? btn('Turn on', { action: 'autofill-turn-on', variant: 'submit' }) : btn('Open System Settings', { action: 'autofill-open-settings' }));
  return ocSection('autofill', 'Safari and apps',
    ocRow('macOS AutoFill', a.enabled ? 'OpenPassword offers your logins above password fields in Safari and in apps.' : 'Turn on OpenPassword in System Settings > General > AutoFill & Passwords.', state)
    + ocRow('Suggest logins', 'macOS shows the login names for the website above the keyboard. Passwords stay in the vault until you pick one.', switchHTML('set-autofill-suggestions', {}, a.suggestions !== false, 'Suggest logins'))
    + ocRow('Checks', 'Fills only logins saved for the website macOS names. A different login needs one more click. Every fill is in the activity log.', ''));
}
async function loadAutofillStatus() {
  const res = await call('autofillStatus');
  if (res && res.ok) { S.autofillStatus = res.autofill; if (S.page === 'settings' && S.settingsTab === 'browser') render(); }
}
onAction('autofill-turn-on', async () => {
  const res = await call('autofillTurnOn');
  if (!res || res.ok === false) { toast((res && res.error) || 'Could not turn on AutoFill', 'circle-exclamation'); return; }
  S.autofillStatus = res.autofill;
  render();
  toast(res.enabled ? 'OpenPassword AutoFill is on' : (res.openedSettings ? 'Turn on OpenPassword in System Settings' : 'AutoFill was not turned on'), res.enabled ? 'check' : 'circle-info');
});
onAction('autofill-open-settings', async () => { await call('autofillOpenSettings'); });
onAction('set-autofill-suggestions', async () => {
  const next = !(S.autofillStatus && S.autofillStatus.suggestions !== false);
  const res = await call('setAutofillSuggestions', { enabled: next });
  if (res && res.autofill) S.autofillStatus = res.autofill;
  render();
  toast(next ? 'Logins are suggested in AutoFill' : 'Logins are no longer suggested', 'check');
});
async function loadBrowserStatus() {
  const res = await call('browserStatus');
  if (res && res.ok) { S.browserStatus = res.browser; if (S.page === 'settings' && S.settingsTab === 'browser') render(); }
}
onAction('browser-install', async () => {
  const res = await call('installBrowserSupport');
  if (!res || res.ok === false) { toast((res && res.error) || 'Could not install browser support', 'circle-exclamation'); return; }
  S.browserStatus = res.browser;
  render();
  toast(res.installed && res.installed.length ? `Installed for ${res.installed.length} browser${res.installed.length === 1 ? '' : 's'}` : 'No supported browser found', 'check');
});
