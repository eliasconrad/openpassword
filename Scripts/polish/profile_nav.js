/* Splits navigation cost (Home -> screen) into parts. */
(function () {
  const out = [];
  const T = (fn, n = 20) => { const s = performance.now(); for (let i = 0; i < n; i++) fn(); return Math.round((performance.now() - s) / n * 100) / 100; };
  const shots = [['settings-workspace', () => go('settings', { tab: 'workspace' })], ['watchtower', () => go('watchtower')], ['rules', () => go('rules')]];
  setTimeout(() => {
    for (const [name, open] of shots) {
      go('home'); const homeSide = document.querySelector('aside').outerHTML; const homeMainHTML = document.querySelector('main').innerHTML; const homeTop = document.querySelector('[data-panel] > header').outerHTML;
      open(); const side = document.querySelector('aside').outerHTML; const mainHTML = document.querySelector('main').innerHTML; const top = document.querySelector('[data-panel] > header').outerHTML;
      const app = document.getElementById('app'); const whole = app.innerHTML;
      const r = { name };
      r.goFull = T(() => { go('home'); const t = performance.now(); open(); r._ = (r._ || 0) + performance.now() - t; }) ; r.goOnly = Math.round(r._ / 20 * 100) / 100; delete r._;
      r.sideSwap = T(() => { document.querySelector('aside').outerHTML = homeSide; void app.offsetHeight; document.querySelector('aside').outerHTML = side; void app.offsetHeight; }) / 2;
      r.topSwap = T(() => { document.querySelector('[data-panel] > header').outerHTML = homeTop; void app.offsetHeight; document.querySelector('[data-panel] > header').outerHTML = top; void app.offsetHeight; }) / 2;
      r.mainSwap = T(() => { document.querySelector('main').innerHTML = homeMainHTML; void app.offsetHeight; document.querySelector('main').innerHTML = mainHTML; void app.offsetHeight; }) / 2;
      r.wholeSwap = T(() => { app.innerHTML = whole; void app.offsetHeight; });
      r.pageHTML = T(() => pageHTML()); r.sidebarHTML = T(() => sidebarHTML()); r.track = T(() => track('view:x'));
      out.push(r);
    }
    render();
    call('debugReport', { text: JSON.stringify(out, null, 2) });
  }, 800);
})();
