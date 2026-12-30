/* Polish audit. Injected into a DEBUG build with OPENPASSWORD_DEBUG_JS by
   Scripts/polish/run_audit.sh. For every screen it:
   1. times render() (median of 9 runs, ms),
   2. scores the polish rubric from the live DOM,
   3. shows the screen for STEP ms so the shell script can take a screenshot.
   The report goes to OPENPASSWORD_DEBUG_OUT through the debug-only "debugReport" action. */
(function () {
  const STEP = 1600;
  const SCREENS = [
    ['home', () => go('home')],
    ['items', () => go('items', { mode: 'all' })],
    ['items-search-none', () => { go('items', { mode: 'all' }); S.itemQuery = 'zzzz-no-match'; render(); }],
    ['favorites', () => go('items', { mode: 'favorites' })],
    ['trash', () => go('items', { mode: 'trash' })],
    ['generator', () => go('generator')],
    ['watchtower', () => go('watchtower')],
    ['agents', () => go('agents')],
    ['tokens', () => go('tokens')],
    ['activity', () => go('activity')],
    ['rules', () => go('rules')],
    ['mcp', () => go('mcp')],
    ['audit', () => go('audit')],
    ['settings-workspace', () => go('settings', { tab: 'workspace' })],
    ['settings-security', () => go('settings', { tab: 'security' })],
    ['settings-privacy', () => go('settings', { tab: 'privacy' })],
    ['settings-browser', () => go('settings', { tab: 'browser' })],
    ['settings-account', () => go('settings', { tab: 'account' })],
    ['palette', () => { go('home'); document.dispatchEvent(new KeyboardEvent('keydown', { key: 'k', metaKey: true, bubbles: true })); }],
    ['new-item-picker', () => { go('items', { mode: 'all' }); openItemPicker(); }],
    ['shortcut-sheet', () => { go('home'); S.modal = { type: 'shortcuts' }; render(); }],
    ['cmd-held', () => { go('items', { mode: 'all' }); document.body.classList.add('ov-cmd-held'); }],
  ];

  function visible(el) {
    const r = el.getBoundingClientRect();
    return r.width > 0 && r.height > 0;
  }
  function textNodes(root) {
    const out = [];
    const w = document.createTreeWalker(root, NodeFilter.SHOW_TEXT);
    let n; while ((n = w.nextNode())) { const t = n.nodeValue.trim(); if (t) out.push({ t, el: n.parentElement }); }
    return out;
  }
  function rubric() {
    const app = document.getElementById('app');
    const main = document.querySelector('main[data-page-shell]');
    const first = main && main.firstElementChild;
    const anim = first ? getComputedStyle(first).animationName : 'none';
    const overlayOpen = !!document.querySelector('.ov-modal, .ov-palette');
    const transition = overlayOpen ? getComputedStyle(document.querySelector('.ov-modal, .ov-palette')).animationName !== 'none'
      : (!!main && main.hasAttribute('data-page-enter') && anim !== 'none');
    // Empty states: a plain table row or a card without an icon and a next step.
    const empties = Array.from(app.querySelectorAll('.ov-dt-empty td, .ov-empty')).filter(visible);
    const plainEmpty = empties.filter(e => !e.querySelector('svg') || !e.querySelector('button, a')).length;
    // Loading: bare "Loading" text with no skeleton or spinner next to it.
    const plainLoading = textNodes(app).filter(x => /^(Loading|Scanning|Checking)/.test(x.t) && visible(x.el) && !x.el.closest('[data-loading]')).length;
    // Shortcut hints shown on screen (kbd chips or aria-keyshortcuts).
    // Only hints inside the page or the open overlay count; the sidebar search chip is on every screen.
    const scope = Array.from(app.querySelectorAll('main, .ov-modal, .ov-palette, header'));
    const hints = scope.reduce((n, el) => n + Array.from(el.querySelectorAll('kbd, [aria-keyshortcuts]')).filter(visible).length, 0);
    // Smart default: focus lands somewhere useful when the screen opens with an input.
    const inputs = Array.from(app.querySelectorAll('main input[type=text], main input[type=search], .ov-modal input[type=text], .ov-palette input')).filter(visible);
    const focusOK = !inputs.length || (document.activeElement && document.activeElement !== document.body) || !overlayOpen;
    // A screen needs a shortcut hint when it has a search field or a primary page action.
    const needsHint = Array.from(app.querySelectorAll('main input[type=text], main input[type=search], .ov-modal input[type=text], .ov-palette input, main .ov-chead-actions button, main .ov-head-actions button, .ov-modal-foot .ov-submit')).some(visible);
    const hintsOK = !needsHint || hints > 0;
    const score = (transition ? 1 : 0) + (plainEmpty === 0 ? 1 : 0) + (plainLoading === 0 ? 1 : 0) + (hintsOK ? 1 : 0) + (focusOK ? 1 : 0);
    return { transition, plainEmpty, plainLoading, hints, needsHint, hintsOK, focusOK, score, nodes: app.getElementsByTagName('*').length };
  }
  function timeRender() {
    const runs = [];
    // WebKit rounds performance.now() to 1 ms, so time batches of 10 renders and take the median batch.
    for (let b = 0; b < 7; b++) { const t = performance.now(); for (let i = 0; i < 10; i++) render(); runs.push((performance.now() - t) / 10); }
    runs.sort((a, b) => a - b);
    return Math.round(runs[3] * 100) / 100;
  }

  // Navigation cost: open the screen from Home (sidebar, top bar and page all change).
  function timeNav(open) {
    const runs = [];
    for (let b = 0; b < 5; b++) {
      let total = 0;
      for (let i = 0; i < 4; i++) { go('home'); const t = performance.now(); open(); total += performance.now() - t; }
      runs.push(total / 4);
    }
    runs.sort((a, b) => a - b);
    open();
    return Math.round(runs[2] * 100) / 100;
  }
  const report = { at: new Date().toISOString(), step: STEP, demo: !!(S.snap && S.snap.state && (S.snap.state.items || []).length), screens: [] };
  let i = 0;
  function next() {
    if (i >= SCREENS.length) {
      S.commandOpen = false; if (S.modal) closeModal();
      call('debugReport', { text: JSON.stringify(report, null, 2) });
      return;
    }
    const [name, open] = SCREENS[i];
    S.commandOpen = false; S.modal = null; S.picker = null; document.body.classList.remove('ov-cmd-held');
    // Leave the page first, so every screen is opened the way a user reaches it.
    S.page = '__audit'; S.lastRenderPage = '__audit';
    open();
    setTimeout(() => {
      // The screenshot is taken in the middle of this window; render timing runs after it.
      const r = rubric();
      call('debugReport', { step: true, text: name });
      setTimeout(() => {
        const ms = S.modal || S.commandOpen ? null : timeRender();
        const nav = S.modal || S.commandOpen ? null : timeNav(open);
        report.screens.push(Object.assign({ name, renderMs: ms, navMs: nav }, r));
        i++;
        next();
      }, STEP - 400);
    }, 400);
  }
  next();
})();
