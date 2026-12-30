/* Splits render() time into its parts for a few screens. Injected like audit.js. */
(function () {
  const t = (fn, n = 40) => { const s = performance.now(); for (let i = 0; i < n; i++) fn(); return Math.round((performance.now() - s) / n * 1000) / 1000; };
  const out = [];
  const screens = [['trash', () => go('items', { mode: 'trash' })], ['items', () => go('items', { mode: 'all' })], ['settings-security', () => go('settings', { tab: 'security' })], ['home', () => go('home')], ['audit', () => go('audit')]];
  let i = 0;
  function step() {
    if (i >= screens.length) { call('debugReport', { text: JSON.stringify(out, null, 2) }); return; }
    screens[i][1]();
    setTimeout(() => {
      const app = document.getElementById('app');
      const html = app.innerHTML;
      out.push({ name: screens[i][0],
        render: t(() => render()),
        pageHTML: t(() => pageHTML()),
        sidebarHTML: t(() => sidebarHTML()),
        topbar: t(() => topbarHTML(pageTitle())),
        innerHTMLOnly: t(() => { app.innerHTML = html; }),
        layoutAfter: t(() => { app.innerHTML = html; void app.offsetHeight; }),
        placeAccountMenu: t(() => placeAccountMenu()),
      });
      render();
      i++; step();
    }, 900);
  }
  step();
})();
