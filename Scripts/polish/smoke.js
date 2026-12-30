/* Interaction smoke test for the render() part reuse and the keyboard layer.
   Run: AUDIT_JS=Scripts/polish/smoke.js Scripts/polish/run_audit.sh smoke demo
   (the runner prints a table only for audit reports; read docs/polish/runs/smoke-demo.json). */
(function () {
  const results = [];
  const wait = ms => new Promise(r => setTimeout(r, ms));
  const key = (k, o = {}) => document.dispatchEvent(new KeyboardEvent('keydown', Object.assign({ key: k, bubbles: true }, o)));
  const click = sel => { const el = typeof sel === 'string' ? document.querySelector(sel) : sel; if (!el) throw new Error('missing ' + sel); el.click(); };
  async function check(name, fn) {
    try { const ok = await fn(); results.push({ name, ok: ok !== false }); }
    catch (e) { results.push({ name, ok: false, error: String(e && e.message || e) }); }
  }
  (async () => {
    go('items', { mode: 'all' }); await wait(500);

    await check('sidebar and top bar are reused on a same-page render', () => {
      const a = document.querySelector('aside'), h = document.querySelector('[data-panel] > header');
      render();
      return a === document.querySelector('aside') && h === document.querySelector('[data-panel] > header');
    });
    await check('sidebar is rebuilt on navigation (active row moves)', async () => {
      go('generator'); await wait(50);
      const active = document.querySelector('aside a[data-page="generator"]');
      return !!active && active.className.includes('text-foreground');
    });
    await check('folder dropdown opens and an option applies and closes it', async () => {
      go('items', { mode: 'all' }); await wait(80);
      click('[data-dd="folder-filter"] .ov-dd-trigger'); await wait(80);
      const open = !!document.querySelector('[data-dd="folder-filter"].open');
      const opt = document.querySelector('[data-dd="folder-filter"] [data-action="set-folder-filter"][data-folder]:not([data-folder=""])');
      opt.click(); await wait(80);
      return open && !!S.folderFilter && !document.querySelector('[data-dd="folder-filter"].open');
    });
    await check('account menu opens from the sidebar and Escape closes it', async () => {
      go('home'); await wait(80);
      click('aside [data-action="account-menu"]'); await wait(80);
      const shown = !!document.querySelector('[data-account-menu]');
      key('Escape'); await wait(80);
      return shown && !document.querySelector('[data-account-menu]');
    });
    await check('palette: Cmd+K focuses, typing filters, Escape closes, reopens empty', async () => {
      key('k', { metaKey: true }); await wait(80);
      const input = document.getElementById('ov-palette-input');
      const focused = document.activeElement === input;
      input.value = 'git'; input.dispatchEvent(new Event('input', { bubbles: true })); await wait(80);
      const rows = document.querySelectorAll('#ov-palette-results [data-action]').length;
      render(); // a render while the palette is open must keep the typed query
      const kept = document.getElementById('ov-palette-input').value === 'git';
      key('Escape'); await wait(80);
      const closed = !document.querySelector('.ov-palette');
      key('k', { metaKey: true }); await wait(80);
      const empty = document.getElementById('ov-palette-input').value === '';
      key('Escape'); await wait(50);
      return focused && rows > 0 && kept && closed && empty;
    });
    await check('new item: picker, login editor, generator panel, slider changes password', async () => {
      go('items', { mode: 'all' }); await wait(50);
      key('n', { metaKey: true }); await wait(80);
      const picker = S.modal && S.modal.type === 'itemPicker';
      key('Enter'); await wait(400);
      const editor = S.modal && S.modal.type === 'editor' && S.editor.item.type === 'login' && (S.editor.item.password || '').length >= 16;
      click('[data-action="editor-gen"]'); await wait(400);
      const panel = !!document.querySelector('.ov-gen-panel');
      const before = document.getElementById('ed-password').value;
      const r = document.getElementById('ed-gen-range'); r.value = '32'; r.dispatchEvent(new Event('input', { bubbles: true })); await wait(400);
      const after = document.getElementById('ed-password').value;
      key('Escape'); await wait(80);
      return picker && editor && panel && after.length === 32 && after !== before && !S.modal;
    });
    await check('editor keeps typed text across an unrelated render', async () => {
      key('n', { metaKey: true }); await wait(80); key('Enter'); await wait(400);
      const t = document.getElementById('ed-title'); t.value = 'Typed title'; t.dispatchEvent(new Event('input', { bubbles: true }));
      render(); await wait(50);
      const kept = document.getElementById('ed-title').value === 'Typed title';
      key('Escape'); await wait(80);
      return kept;
    });
    await check('arrow keys move the item selection, Cmd+E edits it', async () => {
      go('items', { mode: 'all' }); await wait(80);
      const first = S.selectedItemId;
      key('ArrowDown'); await wait(50);
      const moved = S.selectedItemId && S.selectedItemId !== first;
      key('e', { metaKey: true }); await wait(400);
      const editing = S.modal && S.modal.type === 'editor' && S.editor.item.id === S.selectedItemId;
      key('Escape'); await wait(80);
      return moved && editing;
    });
    await check('slash focuses the item filter, Escape clears it', async () => {
      key('/'); await wait(50);
      const f = document.getElementById('ov-item-filter');
      const focused = document.activeElement === f;
      f.value = 'zz'; f.dispatchEvent(new Event('input', { bubbles: true })); await wait(250);
      key('Escape'); await wait(250);
      return focused && S.itemQuery === '' && document.getElementById('ov-item-filter').value === '';
    });
    await check('Cmd+digits navigate; Cmd+, opens Settings', async () => {
      document.activeElement && document.activeElement.blur();
      key('4', { metaKey: true }); await wait(50); const g = S.page === 'generator';
      key('6', { metaKey: true }); await wait(50); const a = S.page === 'agents';
      key(',', { metaKey: true }); await wait(50); const st = S.page === 'settings';
      return g && a && st;
    });
    await check('? opens the shortcut sheet and Escape closes it', async () => {
      key('?'); await wait(80); const open = S.modal && S.modal.type === 'shortcuts' && !!document.querySelector('.ov-keys');
      key('Escape'); await wait(80);
      return open && !S.modal;
    });
    await check('arrow keys switch the Audit filter', async () => {
      go('audit'); await wait(80);
      const before = S.auditFilter || 'all';
      key('ArrowRight'); await wait(80);
      return (S.auditFilter || 'all') !== before;
    });
    await check('sidebar group toggle expands API and keeps it after a render', async () => {
      go('home'); await wait(50);
      S.expanded.api = false; render();
      click('aside [data-action="toggle-group"][data-group="api"]'); await wait(80);
      render();
      return !!document.querySelector('aside a[data-page="tokens"]');
    });
    await check('ink dust canvas survives a same-page render', async () => {
      go('items', { mode: 'all' }); await wait(600);
      const c1 = document.querySelector('canvas.ov-ink');
      render(); await wait(100);
      const c2 = document.querySelector('canvas.ov-ink');
      return !!c1 && c1 === c2 && c2.isConnected;
    });
    await check('a settings switch shows the new state after a click', async () => {
      go('settings', { tab: 'privacy' }); await wait(300);
      const sw = () => document.querySelector('[data-action="set-usage-events"]');
      const before = sw().getAttribute('aria-checked') || sw().className;
      sw().click(); await wait(400);
      const after = sw().getAttribute('aria-checked') || sw().className;
      sw().click(); await wait(400);
      return before !== after;
    });
    await check('item list keeps its scroll on a same-page render', async () => {
      go('items', { mode: 'all' }); await wait(200);
      const l = document.querySelector('.ov-listcard-scroll'); l.scrollTop = 200; const top = l.scrollTop;
      render(); await wait(50);
      return top > 0 && document.querySelector('.ov-listcard-scroll').scrollTop === top;
    });
    await check('a row that now stands for a different item is replaced, not patched', async () => {
      go('items', { mode: 'all' }); await wait(100);
      const row = document.querySelector('.ov-listcard [data-action="select-item"]');
      const id = row.dataset.id;
      S.itemQuery = 'zz-no-match'; render(); S.itemQuery = ''; render();
      const first = document.querySelector('.ov-listcard [data-action="select-item"]');
      // Same id at the same place may be patched; a different id must be a new node.
      const list = filteredItems(); const other = list.find(i => i.id !== id);
      const el = document.querySelector(`.ov-listcard [data-action="select-item"][data-id="${CSS.escape(other.id)}"]`);
      return first.dataset.id === list[0].id && el !== row && row.dataset.id === id;
    });
    await check('morph: identity change replaces the node, same identity patches it', () => {
      const box = document.createElement('div');
      box.innerHTML = '<button data-action="delete-item" data-id="a" class="x">A</button>';
      const b1 = box.firstChild;
      morphChildren(box, '<button data-action="delete-item" data-id="a" class="y">A</button>');
      const patched = box.firstChild === b1 && b1.className === 'y';
      morphChildren(box, '<button data-action="delete-item" data-id="b" class="y">B</button>');
      return patched && box.firstChild !== b1 && b1.dataset.id === 'a' && box.firstChild.dataset.id === 'b';
    });
    await check('lock then unlock rebuilds the shell', async () => {
      const shellBefore = document.querySelector('[data-shell]');
      S.snap.phase = 'locked'; render();
      const auth = !document.querySelector('[data-shell]');
      S.snap.phase = 'unlocked'; render();
      return auth && !!document.querySelector('[data-shell]') && document.querySelector('[data-shell]') !== shellBefore;
    });

    call('debugReport', { text: JSON.stringify({ smoke: results, passed: results.filter(r => r.ok).length, total: results.length }, null, 2) });
  })();
})();
