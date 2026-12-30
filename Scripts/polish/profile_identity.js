/* Same-process A/B: navigation and re-render cost with the morph identity check on and off. */
(function () {
  const real = dataIdentity;
  const screens = [() => go('items', { mode: 'all' }), () => go('watchtower'), () => go('settings', { tab: 'workspace' }), () => go('rules'), () => go('activity'), () => go('generator')];
  function navPass() { let t = 0; for (const open of screens) { go('home'); const s = performance.now(); open(); t += performance.now() - s; } return t; }
  function rePass() { let t = 0; for (const open of screens) { open(); const s = performance.now(); for (let i = 0; i < 5; i++) render(); t += (performance.now() - s) / 5; } return t; }
  setTimeout(() => {
    const res = { on: { nav: [], re: [] }, off: { nav: [], re: [] } };
    for (let r = 0; r < 12; r++) {
      for (const mode of (r % 2 ? ['on', 'off'] : ['off', 'on'])) {
        window.dataIdentity = mode === 'on' ? real : () => '';
        dataIdentity = window.dataIdentity;
        res[mode].nav.push(navPass()); res[mode].re.push(rePass());
      }
    }
    dataIdentity = real;
    const med = a => { const b = a.slice().sort((x, y) => x - y); return Math.round(b[b.length >> 1] * 100) / 100; };
    call('debugReport', { text: JSON.stringify({ navOn: med(res.on.nav), navOff: med(res.off.nav), reOn: med(res.on.re), reOff: med(res.off.re) }) });
  }, 800);
})();
