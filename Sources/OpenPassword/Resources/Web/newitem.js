/* New item flow, modelled on how 1Password works (our own code):
   1. "New Item" opens a category picker with search; arrows and Enter pick.
   2. Logins, passwords and Wi-Fi start with a strong generated password already filled in.
   3. "Generate" opens the generator inside the form: type, length, digits, symbols.
      Every change replaces the password at once; nothing extra to confirm. */

const PICKER_ORDER = ['login', 'password', 'apiKey', 'secureNote', 'creditCard', 'identity', 'sshKey', 'wifi', 'bankAccount', 'softwareLicense', 'server', 'database', 'document'];
const PICKER_DESC = {
  login: 'Website or app sign-in', password: 'A password without a website', apiKey: 'Token or key for a service',
  secureNote: 'Private text', creditCard: 'Card number and security code', identity: 'Name, address, phone',
  sshKey: 'Private and public key', wifi: 'Network name and password', bankAccount: 'IBAN, BIC and PIN',
  softwareLicense: 'License key and owner', server: 'Host, user and password', database: 'Connection details', document: 'Encrypted file'
};
const GENERATED_TYPES = new Set(['login', 'password', 'wifi', 'server', 'database']);

function openItemPicker() {
  S.picker = { query: '', index: 0 };
  S.modal = { type: 'itemPicker' };
  render();
  setTimeout(() => { const el = document.getElementById('ov-picker-search'); if (el) el.focus(); }, 30);
}
function pickerMatches() {
  const q = ((S.picker && S.picker.query) || '').trim().toLowerCase();
  return PICKER_ORDER.filter(t => TYPES[t] && (!q || TYPES[t].title.toLowerCase().includes(q) || (PICKER_DESC[t] || '').toLowerCase().includes(q)));
}
function pickerListHTML() {
  const list = pickerMatches();
  const idx = Math.min((S.picker && S.picker.index) || 0, Math.max(0, list.length - 1));
  if (!list.length) return `<div class="ov-picker-empty">No category matches.</div>`;
  return list.map((t, i) => `<button type="button" class="ov-picker-row ${i === idx ? 'active' : ''}" data-action="pick-item-type" data-type="${t}">
      ${typeIcon(t)}<span class="ov-picker-copy"><strong>${esc(TYPES[t].title)}</strong><span>${esc(PICKER_DESC[t] || '')}</span></span>
    </button>`).join('');
}
function itemPickerModalHTML() {
  return modalShell(`
    <div class="ov-picker-head">${icon('magnifying-glass', 15)}<input id="ov-picker-search" class="ov-picker-input" type="text" placeholder="What do you want to save?" value="${esc((S.picker && S.picker.query) || '')}" autocomplete="off" spellcheck="false"><kbd class="ov-kbd">esc</kbd></div>
    <div class="ov-modal-rule"></div>
    <div class="ov-picker-list ov-scroll" id="ov-picker-list">${pickerListHTML()}</div>`, 'ov-modal-picker');
}
function refreshPicker() {
  const box = document.getElementById('ov-picker-list');
  if (box) box.innerHTML = pickerListHTML();
  const active = box && box.querySelector('.ov-picker-row.active');
  if (active) active.scrollIntoView({ block: 'nearest' });
}
async function startNewItem(type) {
  S.picker = null;
  openNewEditor({ type });
  if (GENERATED_TYPES.has(type)) {
    S.editor.gen = { open: false, mode: 'random', length: 20, numbers: true, symbols: true, words: 4 };
    await regenEditorPassword();
  }
}
onAction('open-item-picker', () => openItemPicker());
onAction('pick-item-type', el => startNewItem(el.dataset.type || 'login'));
document.addEventListener('input', e => {
  if (e.target && e.target.id === 'ov-picker-search' && S.picker) { S.picker.query = e.target.value; S.picker.index = 0; refreshPicker(); }
});
document.addEventListener('keydown', e => {
  if (!S.picker || !S.modal || S.modal.type !== 'itemPicker') return;
  const list = pickerMatches();
  if (e.key === 'ArrowDown' || e.key === 'ArrowUp') {
    e.preventDefault();
    S.picker.index = (S.picker.index + (e.key === 'ArrowDown' ? 1 : -1) + list.length) % Math.max(1, list.length);
    refreshPicker();
  } else if (e.key === 'Enter' && list.length) {
    e.preventDefault();
    startNewItem(list[Math.min(S.picker.index, list.length - 1)]);
  }
});

/* ---- Generator inside the editor ---- */
function editorGen() {
  if (!S.editor.gen) S.editor.gen = { open: false, mode: 'random', length: 20, numbers: true, symbols: true, words: 4 };
  return S.editor.gen;
}
function editorGenOptions(g) {
  if (g.mode === 'memorable') return { mode: 'memorable', words: g.words, separator: 'hyphen', capitalize: true, fullWords: true };
  if (g.mode === 'pin') return { mode: 'pin', pinLength: Math.min(12, Math.max(4, g.pinLength || 6)) };
  return { mode: 'random', length: g.length, numbers: g.numbers, symbols: g.symbols, avoidAmbiguous: false };
}
let editorGenSeq = 0;
async function regenEditorPassword() {
  if (!S.editor) return;
  const g = editorGen();
  const seq = ++editorGenSeq;
  const res = await call('generate', { options: editorGenOptions(g) });
  if (seq !== editorGenSeq || !res || !res.ok || !S.editor) return;
  S.editor.item.password = res.value;
  g.strength = { label: res.strengthLabel, color: res.strengthColor, percent: res.strengthPercent };
  const input = document.getElementById('ed-password');
  if (input) { input.value = res.value; input.classList.remove('ov-gen-flash'); void input.offsetWidth; input.classList.add('ov-gen-flash'); }
  const meter = document.getElementById('ed-gen-strength');
  if (meter) meter.outerHTML = editorGenStrengthHTML(g);
  else if (!document.getElementById('ed-password')) render();
}
function editorGenStrengthHTML(g) {
  const s = g.strength;
  if (!s) return '<div id="ed-gen-strength"></div>';
  return `<div id="ed-gen-strength" class="ov-gen-strength"><span class="ov-gen-strength-bar"><span style="width:${Math.max(4, Math.min(100, Number(s.percent) || 0))}%;background:${esc(s.color || 'var(--v2-state-fg-success)')}"></span></span><span style="color:${esc(s.color || 'inherit')}">${esc(s.label || '')}</span></div>`;
}
function editorGenPanelHTML() {
  const g = editorGen();
  if (!g.open) return '';
  let controls;
  if (g.mode === 'memorable') {
    controls = `<div class="ov-gen-line"><span>Words</span><input id="ed-gen-range" type="range" min="3" max="10" value="${g.words}"><span class="ov-mono" id="ed-gen-count">${g.words}</span></div>`;
  } else if (g.mode === 'pin') {
    controls = `<div class="ov-gen-line"><span>Digits</span><input id="ed-gen-range" type="range" min="4" max="12" value="${g.pinLength || 6}"><span class="ov-mono" id="ed-gen-count">${g.pinLength || 6}</span></div>`;
  } else {
    controls = `<div class="ov-gen-line"><span>Characters</span><input id="ed-gen-range" type="range" min="8" max="64" value="${g.length}"><span class="ov-mono" id="ed-gen-count">${g.length}</span></div>
      <div class="ov-gen-toggles">${switchRowHTML({ title: 'Numbers', subtitle: '', action: 'ed-gen-toggle', data: { key: 'numbers' }, on: g.numbers })}${switchRowHTML({ title: 'Symbols', subtitle: '', action: 'ed-gen-toggle', data: { key: 'symbols' }, on: g.symbols })}</div>`;
  }
  return `<div class="ov-gen-panel" role="group" aria-label="Password generator">
    <div class="ov-gen-top">${segHTML([['random', 'Random'], ['memorable', 'Memorable'], ['pin', 'PIN']], g.mode, 'ed-gen-mode')}
      ${iconBtn('refresh', 'ed-gen-again', {}, { title: 'New password', size: 14 })}</div>
    ${controls}
    ${editorGenStrengthHTML(g)}
  </div>`;
}
onAction('editor-gen', async () => {
  editorCapture();
  const g = editorGen();
  g.open = !g.open;
  render();
  if (g.open) await regenEditorPassword();
});
onAction('ed-gen-mode', async el => { editorCapture(); editorGen().mode = el.dataset.value; render(); await regenEditorPassword(); });
onAction('ed-gen-toggle', async el => { editorCapture(); const g = editorGen(); g[el.dataset.key] = !g[el.dataset.key]; render(); await regenEditorPassword(); });
onAction('ed-gen-again', () => regenEditorPassword());
document.addEventListener('input', e => {
  if (!e.target || e.target.id !== 'ed-gen-range' || !S.editor) return;
  const g = editorGen();
  const v = Number(e.target.value);
  if (g.mode === 'memorable') g.words = v; else if (g.mode === 'pin') g.pinLength = v; else g.length = v;
  const count = document.getElementById('ed-gen-count');
  if (count) count.textContent = String(v);
  regenEditorPassword();
});

/* Typed editor text goes into S.editor at once, so no render can lose it. */
document.addEventListener('input', e => {
  const t = e.target;
  if (S.editor && t && t.id && t.id.startsWith('ed-') && t.id !== 'ed-gen-range' && t.closest('.ov-modal')) editorCapture();
}, true);
