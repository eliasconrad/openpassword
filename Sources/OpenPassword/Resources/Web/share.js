/* Item sharing through an encrypted .opshare file and a separate share code. */

function shareModalHTML() {
  const sh = S.share || {};
  const item = (st() && st().items || []).find(i => i.id === sh.itemId);
  if (!item) return '';
  if (sh.code) {
    return modalShell(`
      ${modalHeadHTML('Share file saved', sh.fileName || '', 'share')}
      <div class="ov-modal-body">
        <p class="ov-sub" style="margin:0 0 10px">Send the file and this code through two different channels, for example the file by email and the code by Signal. The code is shown only now.</p>
        <div class="ov-inset" style="padding:14px 16px;text-align:center"><span class="ov-mono" style="font-size:13px;letter-spacing:.03em;user-select:all;word-break:break-all">${esc(sh.code)}</span></div>
        <p class="ov-sub" style="margin:10px 0 0">The recipient opens it in OpenPassword: Settings → Workspace → Open shared item. It expires in ${sh.days} day${sh.days === 1 ? '' : 's'}. A copy that was already imported cannot be taken back.</p>
      </div>
      <div class="ov-modal-foot">${btn('Copy code', { action: 'share-copy-code', variant: 'ghost' })}${btn('Done', { action: 'close-modal', variant: 'submit' })}</div>`, 'ov-modal-sm');
  }
  const files = (item.attachments || []).length;
  const dayOpts = [[1, '1 day'], [7, '7 days'], [30, '30 days']];
  return modalShell(`
    ${modalHeadHTML('Share ' + item.title, 'Creates an encrypted file. Only the share code opens it.', 'share')}
    <div class="ov-modal-body">
      <div class="ov-form-stack">
        <div class="oc-row-inline" style="display:flex;align-items:center;justify-content:space-between;gap:12px"><span>Expires after</span>${ocSelect('share-days', dayOpts, sh.days || 7, 'share-set-days')}</div>
        ${files ? `<div style="display:flex;align-items:center;justify-content:space-between;gap:12px"><span>Include ${files} file${files === 1 ? '' : 's'}</span>${switchHTML('share-toggle-files', {}, sh.includeFiles !== false, 'Include files')}</div>` : ''}
        <p class="ov-sub" style="margin:0">The share has the fields, notes and one-time code secret of this item. It does not have the password history or passkeys. The activity log records the share.</p>
      </div>
    </div>
    <div class="ov-modal-foot">${btn('Cancel', { action: 'close-modal', variant: 'ghost' })}${btn('Create share file', { action: 'share-create', variant: 'submit' })}</div>`, 'ov-modal-sm');
}
onAction('share-item', el => { S.share = { itemId: el.dataset.id, days: 7, includeFiles: true }; S.modal = { type: 'share' }; render(); });
onAction('share-set-days', el => { if (S.share) S.share.days = Number(el.dataset.value) || 7; render(); });
onAction('share-toggle-files', () => { if (S.share) S.share.includeFiles = S.share.includeFiles === false; render(); });
onAction('share-create', async () => {
  const sh = S.share;
  if (!sh) return;
  const res = await call('shareItem', { itemId: sh.itemId, days: sh.days || 7, includeFiles: sh.includeFiles !== false });
  if (res.snapshot) S.snap = res.snapshot;
  if (res.ok === false) { toast(res.error || 'Could not create the share', 'circle-exclamation'); return; }
  if (!res.saved) return;
  sh.code = res.code;
  sh.fileName = res.fileName;
  render();
});
onAction('share-copy-code', async () => { if (S.share && S.share.code) await copyViaBridge(S.share.code, 'share code', null); });

function shareImportModalHTML() {
  const si = S.shareImport || {};
  if (si.preview) {
    const p = si.preview;
    const vaultOpts = vaults().map(v => [v.id, v.name]);
    const target = si.vaultId || (vaults()[0] || {}).id;
    return modalShell(`
      ${modalHeadHTML(p.title, (p.typeTitle || '') + ' · shared by ' + (p.sharedBy || 'someone'), 'share')}
      <div class="ov-modal-body">
        <div class="ov-inset">
          ${p.username ? `<div class="ov-kv"><span>Username</span><span>${esc(p.username)}</span></div>` : ''}
          ${(p.urls || []).slice(0, 3).map(u => `<div class="ov-kv"><span>Website</span><span class="ov-mono">${esc(u)}</span></div>`).join('')}
          ${(p.files || []).length ? `<div class="ov-kv"><span>Files</span><span>${esc(p.files.join(', '))}</span></div>` : ''}
          <div class="ov-kv"><span>Expires</span><span>${esc(longDate(p.expiresAt))}</span></div>
        </div>
        <div style="display:flex;align-items:center;justify-content:space-between;gap:12px;margin-top:12px"><span>Save to vault</span>${ocSelect('share-vault', vaultOpts, target, 'share-import-vault')}</div>
      </div>
      <div class="ov-modal-foot">${btn('Cancel', { action: 'close-modal', variant: 'ghost' })}${btn('Save item', { action: 'share-import-accept', variant: 'submit' })}</div>`, 'ov-modal-sm');
  }
  return modalShell(`
    ${modalHeadHTML('Open shared item', si.fileName || '', 'share')}
    <div class="ov-modal-body">
      <div class="ov-field"><label for="si-code">Share code</label><input id="si-code" class="ov-input ov-mono" type="text" placeholder="S1-XXXX-XXXX-…" autocomplete="off" spellcheck="false"></div>
      <div id="si-error" class="ov-input-error" style="display:${si.error ? 'block' : 'none'};margin-top:6px">${esc(si.error || '')}</div>
    </div>
    <div class="ov-modal-foot">${btn('Cancel', { action: 'close-modal', variant: 'ghost' })}${btn('Open', { action: 'share-import-open', variant: 'submit' })}</div>`, 'ov-modal-sm');
}
onAction('share-import', async () => {
  const res = await call('chooseShareFile', {});
  if (res.snapshot) S.snap = res.snapshot;
  if (res.ok === false) { toast(res.error || 'Could not open the file', 'circle-exclamation'); return; }
  if (!res.chosen) return;
  S.shareImport = { fileName: res.fileName };
  S.modal = { type: 'shareImport' };
  render();
  setTimeout(() => { const i = document.getElementById('si-code'); if (i) i.focus(); }, 30);
});
onAction('share-import-open', async () => {
  const el = document.getElementById('si-code');
  const res = await call('openShare', { code: el ? el.value : '' });
  if (res.snapshot) S.snap = res.snapshot;
  if (!S.shareImport) return;
  if (res.ok === false) { S.shareImport.error = res.error || 'Could not open the share.'; render(); return; }
  S.shareImport.preview = res.preview;
  render();
});
onAction('share-import-vault', el => { if (S.shareImport) S.shareImport.vaultId = el.dataset.value; render(); });
onAction('share-import-accept', async () => {
  const si = S.shareImport;
  if (!si) return;
  const res = await call('acceptShare', { vaultId: si.vaultId || (vaults()[0] || {}).id });
  if (res.snapshot) S.snap = res.snapshot;
  if (res.ok === false) { toast(res.error || 'Could not save the item', 'circle-exclamation'); return; }
  S.shareImport = null;
  S.modal = null;
  S.page = 'items';
  S.selectedItemId = res.itemId;
  render();
  toast('Shared item saved', 'check');
});

/* Sync between Macs through a folder (iCloud Drive, Dropbox). Only encrypted files go there. */

function settingsSyncSectionHTML() {
  const sync = S.snap && S.snap.sync;
  if (!sync) {
    const where = S.snap && S.snap.syncSuggested ? 'iCloud Drive is on, so the folder picker opens there.' : 'Choose a folder that your other Macs also see, for example in iCloud Drive or Dropbox.';
    return ocSection('sync', 'Sync',
      ocRow('Sync between Macs', 'The vault and its files are copied to a folder in encrypted form. No server and no account. ' + where, btn('Turn on sync', { action: 'sync-enable' })));
  }
  const state = sync.error ? 'Paused: ' + sync.error
    : (sync.status || 'Up to date') + (sync.lastSyncedAt ? ' · ' + rel(sync.lastSyncedAt) : '');
  return ocSection('sync', 'Sync',
    ocRow('Sync folder', sync.folder, btn('Sync now', { action: 'sync-now', variant: 'ghost-muted' }) + btn('Turn off', { action: 'sync-disable', variant: 'ghost-muted' }))
    + ocRow('Status', 'Changes from this Mac are written within seconds. Changes from other Macs are read every 20 seconds while the vault is unlocked.', ocValue(state, { muted: !sync.error }))
    + ocRow('Other Mac', 'Install OpenPassword on the other Mac and choose "I use OpenPassword on another Mac". It asks for your master password and your Secret Key.', ''));
}

onAction('sync-enable', async () => {
  const res = await call('chooseSyncFolder');
  if (res.snapshot) S.snap = res.snapshot;
  if (res.ok === false) toast(res.error || 'Could not turn on sync', 'circle-exclamation');
  render();
});
onAction('sync-now', async () => {
  const res = await call('syncNow');
  if (res.snapshot) S.snap = res.snapshot;
  if (res.ok === false) toast(res.error || 'Sync failed', 'circle-exclamation'); else toast('Synced', 'check');
  render();
});
onAction('sync-disable', () => {
  openConfirm({ title: 'Turn off sync?', message: 'This Mac stops syncing. The encrypted copy in the folder stays, and other Macs keep using it.', confirmLabel: 'Turn off', onConfirm: async () => {
    const res = await call('disableSync');
    if (res.snapshot) S.snap = res.snapshot;
    render();
  } });
});
onAction('ob-adopt-sync', async () => {
  const res = await call('adoptSyncFolder');
  if (res.snapshot) S.snap = res.snapshot;
  if (res.ok === false) { toast(res.error || 'Could not open the sync folder', 'circle-exclamation'); return; }
  if (res.chosen) { S.onboarding = null; render(); }
});
