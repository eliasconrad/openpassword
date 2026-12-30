/* Recovery code: lock-screen reset of a forgotten master password, and the Settings row.
   The code is shown once. The page keeps it only while its modal is open. */

function recoveryAuthHTML() {
  const needsSecret = !!(S.snap && S.snap.needsSecretKey);
  return `<div class="ov-auth">
    <div class="ov-auth-glow"></div>
    <div class="ov-auth-card">
      <div class="ov-brand ov-brand-logo">${typeof logoMark === 'function' ? logoMark(26) : icon('lock', 22)}</div>
      <h1>Reset master password</h1>
      <p class="ov-auth-sub">Enter the recovery code from your Emergency Kit and choose a new master password. The code works once. You get a new one after the reset.</p>
      <div class="ov-auth-form">
        <span class="ov-input-wrap">${icon('lock', 14)}<input id="rc-code" class="ov-input ov-input-lg ov-mono" type="text" placeholder="R1-XXXX-XXXX-XXXX-XXXX-XXXX-XXXX-XXXX-XXXX" autocomplete="off" spellcheck="false" autofocus></span>
        ${needsSecret ? `<span class="ov-input-wrap">${icon('lock', 14)}<input id="rc-secret" class="ov-input ov-input-lg ov-mono" type="text" placeholder="Secret Key OP-XXXXX-…" autocomplete="off" spellcheck="false"></span>` : ''}
        <span class="ov-input-wrap ov-has-trail">${icon('lock', 14)}<input id="rc-new" class="ov-input ov-input-lg" type="password" placeholder="New master password" autocomplete="new-password">${eyeButton('rc-new')}</span>
        <span class="ov-input-wrap">${icon('lock', 14)}<input id="rc-confirm" class="ov-input ov-input-lg" type="password" placeholder="Repeat the new password" autocomplete="new-password"></span>
        <div id="ov-auth-error" class="ov-input-error" style="display:none;margin-top:0"></div>
        ${btn('Reset and unlock', { action: 'recover-submit', variant: 'submit', size: 'large', cls: 'ov-btn-block' })}
        <div class="ov-inline" style="justify-content:center"><button type="button" class="ov-linkbtn ov-faint" style="font-size:12px" data-action="recover-cancel">Back to unlock</button></div>
      </div>
    </div>
  </div>`;
}
function recoveryLinkHTML() {
  if (!(S.snap && S.snap.recoveryEnabled)) return '';
  return `<div class="ov-inline" style="justify-content:center;margin-top:4px"><button type="button" class="ov-linkbtn ov-faint" style="font-size:12px" data-action="recover-open">Forgot master password?</button></div>`;
}
onAction('recover-open', () => { S.recoverMode = true; render(); });
onAction('recover-cancel', () => { S.recoverMode = false; render(); });
onAction('recover-submit', async () => {
  const v = id => { const el = document.getElementById(id); return el ? el.value : ''; };
  const code = v('rc-code').trim();
  const pw = v('rc-new');
  if (!code) { setAuthError('Enter your recovery code.'); return; }
  if (pw.length < 10) { setAuthError('Use at least 10 characters for the new master password.'); return; }
  if (strengthInfo(pw).level < 2) { setAuthError('Use a mix of letters, numbers, or symbols so the password is at least Fair.'); return; }
  if (pw !== v('rc-confirm')) { setAuthError('The two passwords do not match.'); return; }
  const res = await call('recoverAccount', { code, newPassword: pw, secretKey: v('rc-secret').trim() });
  if (res.snapshot) S.snap = res.snapshot;
  if (!res.ok) { setAuthError(res.error || 'Recovery failed.'); return; }
  S.recoverMode = false;
  S.page = 'home';
  S.recoveryCode = { code: res.code, reset: true };
  S.modal = { type: 'recoveryCode' };
  render();
  toast('Master password reset', 'check');
});

function recoveryCodeModalHTML() {
  const rc = S.recoveryCode || {};
  return modalShell(`
    ${modalHeadHTML(rc.reset ? 'Your new recovery code' : 'Your recovery code', 'Shown only now. Save or print it, and keep it apart from your Secret Key.', null)}
    <div class="ov-modal-body">
      <div class="ov-inset" style="padding:14px 16px;text-align:center"><span class="ov-mono" style="font-size:14px;letter-spacing:.04em;user-select:all">${esc(rc.code || '')}</span></div>
      <p class="ov-sub" style="margin:12px 0 0">With this code and your Secret Key you can set a new master password if you forget it. Anyone who has both can do that too, so keep the kit offline.${rc.reset ? ' The old code no longer works.' : ''}</p>
    </div>
    <div class="ov-modal-foot">
      ${btn('Copy', { action: 'recovery-code-copy', variant: 'ghost' })}
      ${btn('Save recovery code', { action: 'recovery-code-save', variant: 'submit' })}${btn('Done', { action: 'close-modal', variant: 'ghost' })}
    </div>`, 'ov-modal-sm');
}
onAction('recovery-code-copy', async () => { if (S.recoveryCode) await copyViaBridge(S.recoveryCode.code, 'recovery code', null); });
onAction('recovery-code-save', async () => {
  const res = await call('saveRecoverySheet', { recoveryCode: S.recoveryCode ? S.recoveryCode.code : '' });
  if (res.snapshot) S.snap = res.snapshot;
  if (res.ok && res.saved) { S.recoveryCode = null; S.modal = null; render(); toast('Recovery code saved', 'download'); }
  else if (res.ok === false) toast(res.error || 'Could not save the recovery code', 'circle-exclamation');
});

function settingsRecoveryRowHTML() {
  const on = !!(S.snap && S.snap.recoveryEnabled);
  const row = ocRow('Recovery code', on ? 'Set. It resets a forgotten master password together with your Secret Key. Making a new one replaces the old one.' : 'Not set. Without it, a forgotten master password means the vault is lost.',
    S.recoveryFormOpen ? '' : (on ? btn('Remove', { action: 'recovery-form', variant: 'ghost-muted', data: { mode: 'remove' } }) + btn('Make new code', { action: 'recovery-form', data: { mode: 'create' } }) : btn('Create', { action: 'recovery-form', variant: 'submit', data: { mode: 'create' } })));
  if (!S.recoveryFormOpen) return row;
  const remove = S.recoveryFormOpen === 'remove';
  return row + ocBlockRow(`<div class="ov-form-stack">
      <div class="ov-field"><label for="rcf-password">Master password</label><input id="rcf-password" class="ov-input" type="password" placeholder="Confirm with your master password" autocomplete="current-password"></div>
      <div id="rcf-error" class="ov-input-error" style="display:none;margin-top:0"></div>
      <div class="flex justify-end gap-2">${btn('Cancel', { action: 'recovery-form', variant: 'ghost', data: { mode: '' } })}${btn(remove ? 'Remove code' : 'Create code', { action: 'recovery-form-submit', variant: remove ? 'danger' : 'submit' })}</div>
    </div>`);
}
onAction('recovery-form', el => { S.recoveryFormOpen = el.dataset.mode || null; render(); if (S.recoveryFormOpen) setTimeout(() => { const i = document.getElementById('rcf-password'); if (i) i.focus(); }, 20); });
onAction('recovery-form-submit', async () => {
  const el = document.getElementById('rcf-password');
  const pw = el ? el.value : '';
  const remove = S.recoveryFormOpen === 'remove';
  const res = await call(remove ? 'removeRecoveryCode' : 'createRecoveryCode', { password: pw });
  if (res.snapshot) S.snap = res.snapshot;
  if (!res.ok) { const e = document.getElementById('rcf-error'); if (e) { e.textContent = res.error || 'Could not change the recovery code.'; e.style.display = 'block'; } return; }
  S.recoveryFormOpen = null;
  if (!remove) { S.recoveryCode = { code: res.code, reset: false }; S.modal = { type: 'recoveryCode' }; }
  render();
});
