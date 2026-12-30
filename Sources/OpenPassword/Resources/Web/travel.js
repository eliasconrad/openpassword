/* Vaults (create, rename, delete) and Travel Mode. */

function settingsVaultsSectionHTML() {
  const travel = st() && st().travelMode;
  const rows = vaults().map(v => {
    const count = (st().items || []).filter(i => i.vaultID === v.id).length;
    const actions = (travel ? '' : `<label class="ov-inline" style="gap:8px;margin-right:6px;font-size:12px;color:var(--oc-text-secondary)">Safe for travel${switchHTML('vault-travel-safe', { id: v.id }, v.safeForTravel === true, 'Safe for travel')}</label>`)
      + btn('Rename', { action: 'vault-rename', data: { id: v.id }, variant: 'ghost-muted' })
      + btn('Delete', { action: 'vault-delete', data: { id: v.id }, variant: 'ghost-muted' });
    return ocRow(v.name, `${count} item${count === 1 ? '' : 's'}${v.safeForTravel ? ' · safe for travel' : ''}`, actions);
  }).join('');
  return ocSection('vaults', 'Vaults', rows + (travel ? '' : ocRow('New vault', 'Keep work, family, or agent secrets apart. Each vault has its own encryption key.', btn('New vault', { action: 'vault-new' }))));
}

function settingsTravelSectionHTML() {
  const travel = st() && st().travelMode;
  if (travel) {
    return ocSection('travel', 'Travel Mode',
      ocRow('Travel Mode is on', `${travel.hiddenVaultNames.join(', ')} (${travel.hiddenItemCount} items) are not on this Mac. Sync is paused.`, btn('Turn off', { action: 'travel-off', variant: 'submit' })));
  }
  const safe = vaults().filter(v => v.safeForTravel === true).length;
  return ocSection('travel', 'Travel Mode',
    ocRow('Travel Mode', 'Before a border crossing, take every vault that is not marked safe for travel off this Mac. They go into one encrypted archive that you keep somewhere else. Encrypted backups you made earlier are not changed.',
      btn('Turn on', { action: 'travel-on', disabled: safe === 0 }))
    + (safe === 0 ? ocRow('', 'Mark at least one vault as safe for travel above.', '') : ''));
}

function travelModalHTML() {
  const t = S.travel || {};
  if (t.mode === 'code') {
    return modalShell(`
      ${modalHeadHTML('Travel Mode is on', t.fileName || '', 'lock')}
      <div class="ov-modal-body">
        <p class="ov-sub" style="margin:0 0 10px">Write down this travel code, or keep it in a vault that is safe for travel. Without it and the archive, the hidden vaults cannot come back. It is shown only now.</p>
        <div class="ov-inset" style="padding:14px 16px;text-align:center"><span class="ov-mono" style="font-size:13px;letter-spacing:.03em;user-select:all;word-break:break-all">${esc(t.code)}</span></div>
        <p class="ov-sub" style="margin:10px 0 0">Move the archive file off this Mac now, and delete it from this Mac.</p>
      </div>
      <div class="ov-modal-foot">${btn('Copy code', { action: 'travel-copy-code', variant: 'ghost' })}${btn('Done', { action: 'close-modal', variant: 'submit' })}</div>`, 'ov-modal-sm');
  }
  if (t.mode === 'off') {
    return modalShell(`
      ${modalHeadHTML('Bring the vaults back', 'Enter the travel code, then choose the archive file.', 'lock')}
      <div class="ov-modal-body"><div class="ov-form-stack">
        <span class="ov-input-wrap">${icon('lock', 14)}<input id="tr-code" class="ov-input ov-input-lg ov-mono" type="text" placeholder="T1-XXXX-XXXX-…" autocomplete="off" spellcheck="false" autofocus></span>
        ${t.error ? `<p class="ov-input-error" style="margin:0">${esc(t.error)}</p>` : ''}
      </div></div>
      <div class="ov-modal-foot">${btn('Cancel', { action: 'close-modal', variant: 'ghost' })}${btn('Choose archive', { action: 'travel-off-go', variant: 'submit' })}</div>`, 'ov-modal-sm');
  }
  const hidden = vaults().filter(v => v.safeForTravel !== true).map(v => v.name);
  return modalShell(`
    ${modalHeadHTML('Turn on Travel Mode', 'These vaults leave this Mac: ' + hidden.join(', '), 'lock')}
    <div class="ov-modal-body"><div class="ov-form-stack">
      <p class="ov-sub" style="margin:0">Agent leases end. Sync must be off. Enter your master password to continue.</p>
      <span class="ov-input-wrap ov-has-trail">${icon('lock', 14)}<input id="tr-pw" class="ov-input ov-input-lg" type="password" placeholder="Master password" autocomplete="current-password" autofocus>${eyeButton('tr-pw')}</span>
      ${t.error ? `<p class="ov-input-error" style="margin:0">${esc(t.error)}</p>` : ''}
    </div></div>
    <div class="ov-modal-foot">${btn('Cancel', { action: 'close-modal', variant: 'ghost' })}${btn('Save archive and turn on', { action: 'travel-on-go', variant: 'submit' })}</div>`, 'ov-modal-sm');
}

function vaultNameModalHTML() {
  const v = S.vaultEdit || {};
  return modalShell(`
    ${modalHeadHTML(v.id ? 'Rename vault' : 'New vault', '', 'lock')}
    <div class="ov-modal-body"><div class="ov-form-stack">
      <span class="ov-input-wrap"><input id="vault-name" class="ov-input ov-input-lg" type="text" placeholder="Vault name" maxlength="60" value="${esc(v.name || '')}" autofocus></span>
      ${v.error ? `<p class="ov-input-error" style="margin:0">${esc(v.error)}</p>` : ''}
    </div></div>
    <div class="ov-modal-foot">${btn('Cancel', { action: 'close-modal', variant: 'ghost' })}${btn(v.id ? 'Save' : 'Create vault', { action: 'vault-name-save', variant: 'submit' })}</div>`, 'ov-modal-sm');
}

async function travelCall(action, payload) {
  const res = await call(action, payload);
  if (res.snapshot) S.snap = res.snapshot;
  return res;
}

onAction('vault-new', () => { S.vaultEdit = {}; S.modal = { type: 'vaultName' }; render(); });
onAction('vault-rename', el => { const v = vaults().find(x => x.id === el.dataset.id); S.vaultEdit = { id: el.dataset.id, name: v ? v.name : '' }; S.modal = { type: 'vaultName' }; render(); });
onAction('vault-name-save', async () => {
  const v = S.vaultEdit || {};
  const name = (document.getElementById('vault-name') || {}).value || '';
  const res = await travelCall(v.id ? 'renameVault' : 'addVault', { id: v.id, name });
  if (res.ok === false) { v.error = res.error; render(); return; }
  S.modal = null; S.vaultEdit = null; render();
  toast(v.id ? 'Vault renamed' : 'Vault created', 'check');
});
onAction('vault-delete', el => {
  const id = el.dataset.id;
  const v = vaults().find(x => x.id === id);
  openConfirm({ title: 'Delete ' + (v ? v.name : 'vault') + '?', message: 'Only an empty vault can be deleted. Its encryption key is removed.', confirmLabel: 'Delete vault', danger: true, onConfirm: async () => {
    const res = await travelCall('deleteVault', { id });
    if (res.ok === false) toast(res.error || 'Could not delete the vault', 'circle-exclamation'); else toast('Vault deleted', 'trash');
  } });
});
onAction('vault-travel-safe', async el => {
  const v = vaults().find(x => x.id === el.dataset.id);
  await travelCall('setVaultTravelSafe', { id: el.dataset.id, on: !(v && v.safeForTravel === true) });
  render();
});
onAction('travel-on', () => { S.travel = {}; S.modal = { type: 'travel' }; render(); });
onAction('travel-on-go', async () => {
  const pw = (document.getElementById('tr-pw') || {}).value || '';
  const res = await travelCall('enableTravelMode', { password: pw });
  if (res.ok === false) { S.travel = { error: res.error }; render(); return; }
  if (!res.saved) return;
  S.travel = { mode: 'code', code: res.code, fileName: res.fileName };
  render();
});
onAction('travel-copy-code', async () => { if (S.travel && S.travel.code) await copyViaBridge(S.travel.code, 'travel code', null); });
onAction('travel-off', () => { S.travel = { mode: 'off' }; S.modal = { type: 'travel' }; render(); });
onAction('travel-off-go', async () => {
  const code = (document.getElementById('tr-code') || {}).value || '';
  const res = await travelCall('disableTravelMode', { code });
  if (res.ok === false) { S.travel = { mode: 'off', error: res.error }; render(); return; }
  if (!res.opened) return;
  S.modal = null; S.travel = null; render();
  toast('Your vaults are back', 'check');
});
