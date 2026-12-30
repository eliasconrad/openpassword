/* Keyboard layer. Every shortcut here is also shown where it acts: chips on buttons and
   fields, ⌘-digits on the sidebar while ⌘ is held, and the sheet behind "?". */

const SHORTCUT_GROUPS = [
  ['Everywhere', [
    ['⌘K', 'Search items and actions'], ['⌘N', 'New item, token, or rule on that page'], ['/', 'Filter or search'],
    ['⌘1 … ⌘8', 'Go to a sidebar page'], ['⌘,', 'Settings'], ['⇧⌘L', 'Lock the vault'], ['?', 'Show this sheet']
  ]],
  ['Items', [
    ['↑ ↓', 'Move through the list'], ['⌘E', 'Edit the selected item'], ['⇧⌘C', 'Copy its password'], ['esc', 'Clear the filter']
  ]],
  ['Pages', [
    ['⌘R', 'Run again: new password, agent scan, breach check'], ['← →', 'Activity and Audit: switch the filter']
  ]]
];
const NAV_KEYS = {
  '1': ['home', {}], '2': ['items', { mode: 'all' }], '3': ['items', { mode: 'favorites' }], '4': ['generator', {}],
  '5': ['watchtower', {}], '6': ['agents', {}], '7': ['tokens', {}], '8': ['items', { mode: 'trash' }], ',': ['settings', {}]
};

function shortcutsModalHTML() {
  const groups = SHORTCUT_GROUPS.map(([title, rows]) => `<div class="ov-keys-group"><h3>${esc(title)}</h3>${rows.map(([k, label]) =>
    `<div class="ov-keys-row"><span>${esc(label)}</span><span class="ov-keys-combo">${k.split(' ').map(part => part === '…' ? '<span class="ov-faint">…</span>' : kbdHTML(part)).join('')}</span></div>`).join('')}</div>`).join('');
  return modalShell(`${modalHeadHTML('Keyboard shortcuts', 'Hold ⌘ anywhere to see the page numbers in the sidebar.', 'ov-icon-wand', '#a2bcff')}
    <div class="ov-modal-body ov-scroll"><div class="ov-keys">${groups}</div></div>`, 'ov-modal-md');
}

function canShortcut() {
  return S.snap && S.snap.phase === 'unlocked' && !S.onboarding && !S.modal && !S.commandOpen;
}
function typingIn() {
  const a = document.activeElement;
  return a && (a.tagName === 'INPUT' || a.tagName === 'TEXTAREA' || a.isContentEditable) ? a : null;
}
function moveItemSelection(step) {
  const list = filteredItems();
  if (!list.length) return;
  const at = list.findIndex(i => i.id === S.selectedItemId);
  const next = list[Math.max(0, Math.min(list.length - 1, at < 0 ? 0 : at + step))];
  if (!next || next.id === S.selectedItemId) return;
  S.selectedItemId = next.id;
  refreshItemsBody();
  const row = document.querySelector(`.ov-listcard [data-action="select-item"][data-id="${CSS.escape(next.id)}"]`);
  if (row) row.scrollIntoView({ block: 'nearest' });
}
function cycleFilter(selector, step) {
  const chips = Array.from(document.querySelectorAll(selector));
  if (chips.length < 2) return;
  const at = chips.findIndex(c => c.classList.contains('selected'));
  const next = chips[(at + step + chips.length) % chips.length];
  if (next) next.click();
}

let cmdHoldTimer = null;
function setCmdHeld(on) {
  clearTimeout(cmdHoldTimer);
  if (!on) { document.body.classList.remove('ov-cmd-held'); return; }
  // A short wait, so a normal ⌘C or ⌘V does not flash the chips.
  cmdHoldTimer = setTimeout(() => { if (canShortcut()) document.body.classList.add('ov-cmd-held'); }, 450);
}
window.addEventListener('blur', () => setCmdHeld(false));
document.addEventListener('keyup', e => { if (e.key === 'Meta' || !e.metaKey) setCmdHeld(false); });

document.addEventListener('keydown', e => {
  if (e.key === 'Meta') { setCmdHeld(true); return; }
  if (e.metaKey) setCmdHeld(false);
  const typing = typingIn();

  // Clear the item filter with esc, from inside the field.
  if (e.key === 'Escape' && typing && typing.id === 'ov-item-filter' && typing.value) {
    e.preventDefault(); typing.value = ''; S.itemQuery = ''; updateItemsFilter(); return;
  }
  if (!canShortcut()) {
    if (e.key === '?' && !typing && S.modal && S.modal.type === 'shortcuts') { closeModal(); }
    return;
  }
  const mod = e.metaKey || e.ctrlKey;
  if (e.key === 'Escape' && !typing && S.page === 'watchtower' && S.watchFilter) { go('watchtower'); return; }

  if (mod && !e.shiftKey && !e.altKey && NAV_KEYS[e.key]) {
    e.preventDefault();
    const [page, opts] = NAV_KEYS[e.key];
    track('shortcut:nav-' + (e.key === ',' ? 'settings' : e.key));
    go(page, opts);
    return;
  }
  if (mod && !e.shiftKey && e.key.toLowerCase() === 'n') {
    e.preventDefault();
    track('shortcut:new');
    if (S.page === 'tokens') ACTIONS['open-new-token'] && ACTIONS['open-new-token'](document.body, e);
    else if (S.page === 'rules') openRuleModal(null);
    else openItemPicker();
    return;
  }
  if (mod && !e.shiftKey && e.key.toLowerCase() === 'r') {
    if (S.page === 'agents') { e.preventDefault(); track('shortcut:agents-rescan'); ACTIONS['agents-rescan'](); return; }
    if (S.page === 'generator') { e.preventDefault(); track('shortcut:gen-regen'); queueGenerate(0); return; }
    if (S.page === 'watchtower' && !S.watchFilter && !S.breachBusy && ACTIONS['check-breaches']) { e.preventDefault(); track('shortcut:check-breaches'); ACTIONS['check-breaches'](document.body, e); return; }
  }
  if (S.page === 'items' && S.mode !== 'trash' && S.selectedItemId) {
    if (mod && !e.shiftKey && e.key.toLowerCase() === 'e') { e.preventDefault(); track('shortcut:edit-item'); openEditorFor(S.selectedItemId); return; }
    if (mod && e.shiftKey && e.key.toLowerCase() === 'c') {
      const b = document.querySelector('[data-action="copy-item"][data-key="password"]');
      if (b) { e.preventDefault(); track('shortcut:copy-password'); b.click(); }
      return;
    }
  }
  if (S.page === 'items' && (e.key === 'ArrowDown' || e.key === 'ArrowUp') && !mod && (!typing || typing.id === 'ov-item-filter')) {
    e.preventDefault(); moveItemSelection(e.key === 'ArrowDown' ? 1 : -1); return;
  }
  if (typing || mod || e.altKey) return;
  if (e.key === '/') {
    e.preventDefault();
    const f = document.getElementById('ov-item-filter');
    if (f) { f.focus(); f.select(); return; }
    S.commandOpen = true; S.commandQuery = ''; S.commandActive = 0; render();
    setTimeout(() => { const i = document.getElementById('ov-palette-input'); if (i) i.focus(); }, 20);
    return;
  }
  if (e.key === '?') { e.preventDefault(); track('shortcut:help'); S.modal = { type: 'shortcuts' }; render(); return; }
  if ((e.key === 'ArrowLeft' || e.key === 'ArrowRight') && (S.page === 'activity' || S.page === 'audit')) {
    e.preventDefault();
    cycleFilter(`main .ov-chead-actions [data-action="${S.page}-filter"]`, e.key === 'ArrowRight' ? 1 : -1);
  }
});

onAction('clear-item-filter', () => {
  S.itemQuery = '';
  const f = document.getElementById('ov-item-filter');
  if (f) { f.value = ''; f.focus(); }
  render();
});
