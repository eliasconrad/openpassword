/* OpenPassword onboarding.
   Seven steps, rendered only when the step changes so animations run once:
   welcome -> why -> master password -> creating -> Secret Key -> quick unlock -> ready.
   Steps 0-3 run before the vault exists (phase "setup"); 4-6 run unlocked. */

const OB_STEPS = ['welcome', 'why', 'password', 'creating', 'secret', 'unlock', 'ready'];
let obRendered = null;

function logoMark(size = 28, cls = '') {
  return `<svg class="ob-mark ${cls}" width="${size}" height="${size}" viewBox="0 0 64 64" fill="none" aria-hidden="true"><path class="ob-mark-shackle" d="M19 28V12h26v7" stroke="currentColor" stroke-width="6"/><path class="ob-mark-body" fill="currentColor" fill-rule="evenodd" d="M15 27h34a5 5 0 0 1 5 5v21a5 5 0 0 1-5 5H15a5 5 0 0 1-5-5V32a5 5 0 0 1 5-5Zm14 8v15h6V35h-6Z"/><rect class="ob-mark-caret" x="29" y="35" width="6" height="15" fill="#3b5cf6"/></svg>`;
}

function obActive() { return !!S.onboarding; }

function obStart() { S.onboarding = { step: 0, pw: '', confirm: '', saved: false, quick: false }; }

function obGo(step) {
  S.onboarding.step = step;
  track('onboarding:' + OB_STEPS[step]);
  renderOnboarding(true);
}

function obProgress(step) {
  return `<div class="ob-progress" aria-label="Step ${step + 1} of ${OB_STEPS.length}">${OB_STEPS.map((_, i) => `<i class="${i < step ? 'done' : i === step ? 'now' : ''}"></i>`).join('')}</div>`;
}

function obButton(label, action, opts = {}) {
  return `<button type="button" id="${opts.id || ''}" class="ob-btn ${opts.primary ? 'ob-btn-primary' : 'ob-btn-ghost'}" data-action="${action}"${opts.disabled ? ' disabled' : ''}>${esc(label)}${opts.primary ? `<span class="ob-btn-arrow">${icon('chevron-right', 14)}</span>` : ''}</button>`;
}

/* ---------- Steps ---------- */

function obWelcome() {
  return `<div class="ob-stage ob-center">
    <div class="ob-hero-mark" data-ob-in>${logoMark(112, 'ob-mark-hero')}<span class="ob-hero-ring"></span><span class="ob-hero-ring r2"></span></div>
    <h1 class="ob-title" data-ob-in>Your secrets. Your Mac.<br><span class="ob-grad">Your agents on a leash.</span></h1>
    <p class="ob-sub" data-ob-in>An open-source password manager for people and the AI agents that work for them. Local first, no account, and every access is on the record.</p>
    <div class="ob-actions" data-ob-in>${obButton('Get started', 'ob-next', { primary: true, id: 'ob-start' })}${obButton('I use OpenPassword on another Mac', 'ob-adopt-sync')}</div>
    <div class="ob-chips" data-ob-in><span>Open source · AGPL-3.0</span><span>No account</span><span>Works offline</span><span>Free</span></div>
  </div>`;
}

function obWhy() {
  const cards = [
    ['two', 'Two secrets, not one', 'Your vault key comes from your master password and a random Secret Key made on this Mac. A stolen vault file is useless without both.',
      `<div class="ob-viz ob-viz-keys"><span class="ob-k1">••••••••</span><span class="ob-plus">+</span><span class="ob-k2">OP-7F3A…</span><span class="ob-eq">=</span><span class="ob-lockchip">${logoMark(16)}</span></div>`],
    ['lease', 'Agents use secrets without seeing them', 'An agent gets a short lease. OpenPassword puts the secret into the command it runs. The model never reads the value.',
      `<div class="ob-viz ob-viz-term"><div><span class="ob-prompt">$</span> openpassword run -- deploy</div><div class="ob-dim">STRIPE_KEY=<span class="ob-dots">••••••••••••</span></div><div class="ob-ok">✓ deployed · secret never shown</div></div>`],
    ['ask', 'You approve what matters', 'Rules decide: allow, ask, or deny. A risky request waits for your Touch ID or your password, on any screen.',
      `<div class="ob-viz ob-viz-ask"><div class="ob-ask-card"><b>Claude</b> wants to rotate <b>AWS prod</b></div><span class="ob-finger">${icon('lock', 18)}</span></div>`],
    ['log', 'Every access is on the record', 'Who used which secret, when, and why. The activity log is a hash chain, so a change to old entries is visible.',
      `<div class="ob-viz ob-viz-chain"><i></i><i></i><i></i><i></i><i></i></div>`]
  ];
  return `<div class="ob-stage">
    <div class="ob-eyebrow" data-ob-in>Why OpenPassword</div>
    <h1 class="ob-title ob-title-sm" data-ob-in>Security you can read, check, and run yourself.</h1>
    <div class="ob-grid">${cards.map(([k, t, d, viz]) => `<div class="ob-card ob-card-${k}" data-ob-in>${viz}<h3>${esc(t)}</h3><p>${esc(d)}</p></div>`).join('')}</div>
    <div class="ob-actions ob-actions-row" data-ob-in>${obButton('Back', 'ob-back')}${obButton('Create my vault', 'ob-next', { primary: true })}</div>
  </div>`;
}

function obPassword() {
  return `<div class="ob-stage ob-narrow">
    <div class="ob-eyebrow" data-ob-in>Step 1 of 3</div>
    <h1 class="ob-title ob-title-sm" data-ob-in>Create your master password</h1>
    <p class="ob-sub" data-ob-in>It is the one password you remember. It never leaves this Mac, and nobody can reset it, not even us.</p>
    <div class="ob-field" data-ob-in>
      <div class="ob-input-wrap"><input id="ob-pw" class="ob-input" type="password" placeholder="Master password" autocomplete="new-password" spellcheck="false"><button type="button" class="ob-input-btn" data-action="ob-toggle-pw" title="Show password" aria-label="Show password">${icon('eye', 15)}</button></div>
      <div class="ob-meter" id="ob-meter">${'<i></i>'.repeat(24)}</div>
      <div class="ob-meter-row"><span id="ob-strength">Type a password</span><span id="ob-bits" class="ob-dim"></span></div>
      <button type="button" class="ob-suggest" data-action="ob-suggest">${icon('refresh', 13)}<span>Suggest a memorable passphrase</span></button>
    </div>
    <div class="ob-field" data-ob-in><input id="ob-confirm" class="ob-input" type="password" placeholder="Repeat the master password" autocomplete="new-password" spellcheck="false"></div>
    <ul class="ob-checks" data-ob-in>
      <li id="ob-c-len">At least 10 characters</li>
      <li id="ob-c-str">Strength Fair or better</li>
      <li id="ob-c-match">Both passwords match</li>
    </ul>
    <div class="ob-crack ob-dim" id="ob-crack" data-ob-in>With a stolen vault file, an attacker also needs your Secret Key. Without it, guessing your password does not help.</div>
    <label class="ob-demo" data-ob-in>${switchHTML('ob-toggle-demo', {}, !!S.setupDemo, 'Load sample items')}<span>Add sample items so you can explore first</span></label>
    <div id="ob-error" class="ob-error" role="alert"></div>
    <div class="ob-actions ob-actions-row" data-ob-in>${obButton('Back', 'ob-back')}${obButton('Create encrypted vault', 'ob-create', { primary: true, id: 'ob-create', disabled: true })}</div>
  </div>`;
}

function obCreating() {
  const stages = ['Generating your Secret Key', 'Deriving the master key · PBKDF2 600,000 rounds', 'Wrapping a random root key', 'Encrypting your vaults · AES-256-GCM'];
  return `<div class="ob-stage ob-center">
    <div class="ob-forge" data-ob-in>${logoMark(72, 'ob-mark-forge')}<span class="ob-forge-orbit"></span></div>
    <h1 class="ob-title ob-title-sm" data-ob-in>Building your vault</h1>
    <div class="ob-hex" id="ob-hex" data-ob-in></div>
    <ol class="ob-stages" id="ob-stages">${stages.map((s, i) => `<li data-i="${i}"><span class="ob-stage-dot"></span>${esc(s)}</li>`).join('')}</ol>
  </div>`;
}

function obSecret() {
  const key = (S.recovery && S.recovery.secretKey) || '';
  const groups = key.split('-');
  return `<div class="ob-stage ob-narrow">
    <div class="ob-eyebrow" data-ob-in>Step 2 of 3</div>
    <h1 class="ob-title ob-title-sm" data-ob-in>This is your Secret Key</h1>
    <p class="ob-sub" data-ob-in>It was made on this Mac and is kept in your Keychain. You need it, with your master password, to open your vault on a new Mac. Save a copy now.</p>
    <div class="ob-key" id="ob-key" data-ob-in data-key="${esc(key)}">${groups.map(g => `<span class="ob-key-group">${esc(g.replace(/./g, '·'))}</span>`).join('<span class="ob-key-sep">-</span>')}</div>
    <div class="ob-actions ob-actions-row ob-actions-left" data-ob-in>${btn('Save Emergency Kit', { action: 'ob-save-sheet', icon: 'download' })}${btn('Copy', { action: 'ob-copy-key', icon: 'copy', variant: 'ghost-muted' })}</div>
    <label class="ob-confirm-check" data-ob-in><input type="checkbox" id="ob-saved" ${S.onboarding.saved ? 'checked' : ''}><span>I saved my Secret Key somewhere safe</span></label>
    <div class="ob-actions ob-actions-row" data-ob-in><span></span>${obButton('Continue', 'ob-next', { primary: true, id: 'ob-secret-next', disabled: !S.onboarding.saved })}</div>
  </div>`;
}

function obUnlock() {
  const snap = S.snap || {};
  const touch = !!snap.touchIDHardware;
  const possible = !!snap.biometricHardware;
  const on = !!(st() && settings().biometricUnlockEnabled);
  const title = !possible ? 'Quick unlock is not available' : touch ? 'Unlock with Touch ID' : 'Unlock with your Mac password';
  const body = possible
    ? `Open your vault in one touch${touch ? '' : ' with the password you use for this Mac'}. A new Mac still needs your master password and Secret Key.`
    : 'This Mac has no Touch ID and no login password, so quick unlock is not available. You unlock with your master password.';
  return `<div class="ob-stage ob-center">
    <div class="ob-eyebrow" data-ob-in>Step 3 of 3</div>
    <div class="ob-touch ${on ? 'on' : ''}" data-ob-in><span class="ob-touch-ring"></span><span class="ob-touch-ring r2"></span><span class="ob-touch-ring r3"></span><span class="ob-touch-core">${on ? icon('check', 30) : touch ? obFingerprint() : icon('lock', 28)}</span></div>
    <h1 class="ob-title ob-title-sm" data-ob-in>${esc(on ? 'Quick unlock is on' : title)}</h1>
    <p class="ob-sub" data-ob-in>${esc(body)}</p>
    <div class="ob-actions" data-ob-in>${on ? obButton('Continue', 'ob-next', { primary: true }) : possible ? obButton(touch ? 'Turn on Touch ID' : 'Turn on quick unlock', 'ob-enable-quick', { primary: true }) + obButton('Not now', 'ob-next') : obButton('Continue', 'ob-next', { primary: true })}</div>
  </div>`;
}

function obFingerprint() {
  return `<svg width="34" height="34" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.5" stroke-linecap="round" aria-hidden="true"><path d="M7.5 4.6A8 8 0 0 1 20 11c0 1.3-.1 2.6-.4 3.8"/><path d="M4 9a8 8 0 0 1 1.2-2.6"/><path d="M4 13v-1"/><path d="M8 18.7A12 12 0 0 0 9 12a3 3 0 0 1 6 0c0 2.3-.3 4.5-1 6.6"/><path d="M12 12c0 3-.6 5.8-1.7 8.3"/><path d="M5.6 16.5A11 11 0 0 0 6 12a6 6 0 0 1 9.7-4.7"/><path d="M17.8 17.4c.3-1 .5-2 .6-3"/></svg>`;
}

function obReady() {
  const opts = [
    ['download', 'Import your passwords', 'From 1Password, Bitwarden, or a CSV file. You see a preview first.', 'ob-import'],
    ['server', 'Connect an agent', 'Give Claude Code, Cursor, or a CI job its own token and rules.', 'ob-agent'],
    ['plus', 'Add your first item', 'A login, an API key, a card, or a secure note.', 'ob-first-item']
  ];
  return `<div class="ob-stage ob-center">
    <div class="ob-done" data-ob-in>${logoMark(64, 'ob-mark-done')}<span class="ob-burst"></span></div>
    <h1 class="ob-title" data-ob-in>Your vault is ready.</h1>
    <p class="ob-sub" data-ob-in>Encrypted on this Mac with keys only you hold. Here is where to go next.</p>
    <div class="ob-next-grid">${opts.map(([ic, t, d, a]) => `<button type="button" class="ob-next-card" data-action="${a}" data-ob-in><span class="ob-next-icon">${icon(ic, 16)}</span><strong>${esc(t)}</strong><span>${esc(d)}</span></button>`).join('')}</div>
    <div class="ob-actions" data-ob-in>${obButton('Open my vault', 'ob-finish', { primary: true })}</div>
  </div>`;
}

/* ---------- Render ---------- */

function renderOnboarding(force = false) {
  const o = S.onboarding;
  const key = o.step + ':' + (o.step === 5 ? String(!!(st() && settings().biometricUnlockEnabled)) : '');
  if (!force && obRendered === key && document.querySelector('.ob')) return;
  obRendered = key;
  const step = OB_STEPS[o.step];
  const body = step === 'welcome' ? obWelcome() : step === 'why' ? obWhy() : step === 'password' ? obPassword()
    : step === 'creating' ? obCreating() : step === 'secret' ? obSecret() : step === 'unlock' ? obUnlock() : obReady();
  document.getElementById('app').innerHTML = `<div class="ob ob-step-${step}">
    <div class="ob-bg"><span class="ob-aurora a1"></span><span class="ob-aurora a2"></span><span class="ob-aurora a3"></span><span class="ob-grid-dots"></span></div>
    <header class="ob-top"><div class="ob-brand">${logoMark(20)}<span>OpenPassword</span></div>${obProgress(o.step)}</header>
    ${body}
  </div>`;
  document.querySelectorAll('.ob [data-ob-in]').forEach((el, i) => el.style.setProperty('--d', (i * 70) + 'ms'));
  if (step === 'password') {
    const pw = document.getElementById('ob-pw');
    if (pw) { pw.value = o.pw || ''; document.getElementById('ob-confirm').value = o.confirm || ''; obUpdatePassword(); setTimeout(() => pw.focus(), 380); }
  }
  if (step === 'welcome') setTimeout(() => { const b = document.getElementById('ob-start'); if (b) b.focus(); }, 600);
  if (step === 'creating') obRunCreate();
  if (step === 'secret') obRevealKey();
}

/* ---------- Master password ---------- */

function obUpdatePassword() {
  const o = S.onboarding;
  const pw = (document.getElementById('ob-pw') || {}).value || '';
  const cf = (document.getElementById('ob-confirm') || {}).value || '';
  o.pw = pw; o.confirm = cf;
  const info = strengthInfo(pw);
  let pool = 0;
  if (/[a-z]/.test(pw)) pool += 26;
  if (/[A-Z]/.test(pw)) pool += 26;
  if (/[0-9]/.test(pw)) pool += 10;
  if (/[^A-Za-z0-9]/.test(pw)) pool += 33;
  const bits = pw ? Math.round(pw.length * Math.log2(Math.max(pool, 26))) : 0;
  const filled = Math.min(24, Math.round(bits / 4));
  const meter = document.getElementById('ob-meter');
  if (meter) [...meter.children].forEach((bar, i) => { bar.className = i < filled ? 'on' : ''; bar.style.setProperty('--c', info.hex); bar.style.transitionDelay = (i * 12) + 'ms'; });
  const label = document.getElementById('ob-strength');
  if (label) { label.textContent = pw ? info.label : 'Type a password'; label.style.color = pw ? info.hex : ''; }
  const bitsEl = document.getElementById('ob-bits');
  if (bitsEl) bitsEl.textContent = pw ? `about ${bits} bits` : '';
  const okLen = pw.length >= 10, okStr = info.level >= 2, okMatch = !!pw && pw === cf;
  const set = (id, ok) => { const el = document.getElementById(id); if (el) el.classList.toggle('ok', ok); };
  set('ob-c-len', okLen); set('ob-c-str', okStr); set('ob-c-match', okMatch);
  const create = document.getElementById('ob-create');
  if (create) create.disabled = !(okLen && okStr && okMatch);
  const err = document.getElementById('ob-error');
  if (err) err.textContent = '';
}

async function obSuggest() {
  const res = await call('generate', { options: { mode: 'memorable', words: 5, separator: 'hyphen', capitalize: true, fullWords: true } });
  if (!res || !res.value) return;
  const pw = document.getElementById('ob-pw');
  const cf = document.getElementById('ob-confirm');
  pw.type = 'text';
  pw.value = res.value; cf.value = '';
  pw.classList.remove('ob-flash'); void pw.offsetWidth; pw.classList.add('ob-flash');
  obUpdatePassword();
  cf.focus();
  track('onboarding:suggest-passphrase');
}

/* ---------- Creating ---------- */

async function obRunCreate() {
  const o = S.onboarding;
  const hex = document.getElementById('ob-hex');
  const chars = '0123456789abcdef';
  const scramble = setInterval(() => {
    if (!hex) return;
    let s = '';
    for (let i = 0; i < 48; i++) s += chars[Math.floor(Math.random() * 16)];
    hex.textContent = s.replace(/(.{8})/g, '$1 ').trim();
  }, 55);
  const items = [...document.querySelectorAll('#ob-stages li')];
  const started = Date.now();
  let idx = 0;
  const tick = setInterval(() => {
    if (idx > 0 && items[idx - 1]) items[idx - 1].classList.replace('now', 'done');
    if (items[idx]) items[idx].classList.add('now');
    idx++;
    if (idx > items.length) clearInterval(tick);
  }, 620);
  const res = await call('createVault', { password: o.pw, demo: !!S.setupDemo });
  const wait = Math.max(0, 2700 - (Date.now() - started));
  await new Promise(r => setTimeout(r, wait));
  clearInterval(scramble); clearInterval(tick);
  if (!res.ok) {
    o.error = res.error || 'Could not create the vault.';
    S.onboarding.step = 2; renderOnboarding(true);
    const err = document.getElementById('ob-error'); if (err) err.textContent = o.error;
    return;
  }
  items.forEach(li => { li.classList.remove('now'); li.classList.add('done'); });
  if (hex) hex.textContent = 'vault sealed';
  o.pw = ''; o.confirm = '';
  S.snap = res.snapshot;
  S.page = 'home';
  S.recovery = { secretKey: res.secretKey || '', vaultId: res.vaultId || '', firstRun: true, biometric: false, error: '' };
  setTimeout(() => obGo(4), 450);
}

/* ---------- Secret Key ---------- */

function obRevealKey() {
  const box = document.getElementById('ob-key');
  if (!box) return;
  const key = box.dataset.key || '';
  const groups = [...box.querySelectorAll('.ob-key-group')];
  const parts = key.split('-');
  const alphabet = 'ABCDEFGHJKLMNPQRSTVWXYZ23456789';
  const reduce = window.matchMedia && window.matchMedia('(prefers-reduced-motion: reduce)').matches;
  groups.forEach((g, gi) => {
    const target = parts[gi] || '';
    if (reduce) { g.textContent = target; return; }
    let frame = 0;
    const startAt = 500 + gi * 160;
    setTimeout(() => {
      const timer = setInterval(() => {
        frame++;
        const settled = Math.floor(frame / 2);
        let s = '';
        for (let i = 0; i < target.length; i++) s += i < settled ? target[i] : alphabet[Math.floor(Math.random() * alphabet.length)];
        g.textContent = s;
        if (settled >= target.length) { clearInterval(timer); g.classList.add('set'); }
      }, 34);
    }, startAt);
  });
}

/* ---------- Actions ---------- */

onAction('ob-next', () => obGo(Math.min(OB_STEPS.length - 1, S.onboarding.step + 1)));
onAction('ob-back', () => obGo(Math.max(0, S.onboarding.step - 1)));
onAction('ob-toggle-pw', () => { const pw = document.getElementById('ob-pw'); if (pw) pw.type = pw.type === 'password' ? 'text' : 'password'; });
onAction('ob-suggest', () => obSuggest());
onAction('ob-toggle-demo', el => { S.setupDemo = !S.setupDemo; const on = !!S.setupDemo; el.toggleAttribute('data-checked', on); el.setAttribute('aria-checked', String(on)); el.querySelectorAll('[data-slot]').forEach(x => x.toggleAttribute('data-checked', on)); });
onAction('ob-create', () => { const b = document.getElementById('ob-create'); if (b && !b.disabled) obGo(3); });
onAction('ob-save-sheet', async () => {
  const res = await call('saveRecoverySheet');
  if (res.ok && res.saved) { S.onboarding.saved = true; const c = document.getElementById('ob-saved'); if (c) c.checked = true; const n = document.getElementById('ob-secret-next'); if (n) n.disabled = false; toast('Emergency Kit saved', 'download'); }
  else if (res.ok === false) toast(res.error || 'Could not save the Emergency Kit', 'circle-exclamation');
});
onAction('ob-copy-key', async () => { if (S.recovery && S.recovery.secretKey) await copyViaBridge(S.recovery.secretKey, 'Secret Key', null); });
onAction('ob-enable-quick', async () => {
  const res = await call('enableBiometric');
  if (res.snapshot) S.snap = res.snapshot;
  if (res.ok) { renderOnboarding(true); toast('Quick unlock is on', 'check'); }
  else toast(res.error || 'Quick unlock was not turned on', 'circle-exclamation');
});
function obFinish(after) {
  S.onboarding = null; S.recovery = null; obRendered = null;
  track('onboarding:finished');
  render({ resetScroll: true });
  if (after) after();
  toast('Welcome to OpenPassword', 'check');
}
onAction('ob-finish', () => obFinish());
onAction('ob-import', () => obFinish(() => ACTIONS['import-choose'] && ACTIONS['import-choose']()));
onAction('ob-agent', () => obFinish(() => go('tokens')));
onAction('ob-first-item', () => obFinish(() => typeof openNewEditor === 'function' && openNewEditor()));

document.addEventListener('input', e => {
  if (!obActive()) return;
  if (e.target.id === 'ob-pw' || e.target.id === 'ob-confirm') obUpdatePassword();
});
document.addEventListener('change', e => {
  if (!obActive() || e.target.id !== 'ob-saved') return;
  S.onboarding.saved = e.target.checked;
  const n = document.getElementById('ob-secret-next'); if (n) n.disabled = !e.target.checked;
});
document.addEventListener('keydown', e => {
  if (!obActive() || e.key !== 'Enter') return;
  const id = document.activeElement && document.activeElement.id;
  if (id === 'ob-pw') { e.preventDefault(); const c = document.getElementById('ob-confirm'); if (c) c.focus(); }
  else if (id === 'ob-confirm') { e.preventDefault(); ACTIONS['ob-create'](); }
});
