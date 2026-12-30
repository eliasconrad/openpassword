/* "Invisible ink" over hidden secrets, after Telegram's spoiler effect
   (InvisibleInkDustView: birth rate 0.35 per pt^2 per s, 1 s life, twinkling alpha).
   The bullets stay in the DOM for layout and screen readers; the canvas draws dust over
   them. One animation loop serves every field and stops when none is on screen. */
(function () {
  const reduce = window.matchMedia('(prefers-reduced-motion: reduce)');
  const fields = new Map(); // element -> { canvas, ctx, particles, w, h, last }
  let frame = 0;

  function twinkle(life) {
    if (life < 0.25) return 0;
    if (life < 0.5) return (life - 0.25) * 4;
    if (life < 0.75) return 1 - (life - 0.5) * 4;
    return 0;
  }

  function attach(el) {
    if (fields.has(el)) {
      // A patched element keeps its canvas; a rebuilt one lost it and gets a new field.
      if (el.contains(fields.get(el).canvas)) return;
      fields.delete(el);
    }
    // Cover only the masked characters, not the whole row.
    const range = document.createRange();
    range.selectNodeContents(el);
    const rect = range.getBoundingClientRect();
    if (rect.width < 4 || rect.height < 4) return;
    const dpr = window.devicePixelRatio || 1;
    const canvas = document.createElement('canvas');
    canvas.className = 'ov-ink';
    canvas.setAttribute('aria-hidden', 'true');
    const w = Math.ceil(rect.width), h = Math.ceil(rect.height);
    canvas.width = w * dpr; canvas.height = h * dpr;
    canvas.style.width = w + 'px'; canvas.style.height = h + 'px';
    el.classList.add('ov-inked');
    el.appendChild(canvas);
    const ctx = canvas.getContext('2d');
    ctx.scale(dpr, dpr);
    const state = { canvas, ctx, particles: [], w, h, last: performance.now(), carry: 0 };
    // Start with a full field so the dust is there at once, at random life phases.
    const count = Math.round(w * h * 0.35);
    for (let i = 0; i < count; i++) state.particles.push(spawn(state, Math.random()));
    fields.set(el, state);
    if (reduce.matches) draw(state, 0); else if (!frame) frame = requestAnimationFrame(tick);
  }

  function spawn(state, life) {
    const angle = Math.random() * Math.PI * 2, speed = Math.random() * 20;
    return { x: Math.random() * state.w, y: Math.random() * state.h, vx: Math.cos(angle) * speed, vy: Math.sin(angle) * speed, life: life || 0 };
  }

  function draw(state, dt) {
    const { ctx, w, h } = state;
    ctx.clearRect(0, 0, w, h);
    const alive = [];
    for (const p of state.particles) {
      p.life += dt;
      if (p.life >= 1) continue;
      p.x += p.vx * dt; p.y += p.vy * dt;
      if (p.x < 0 || p.x > w || p.y < 0 || p.y > h) continue;
      const a = reduce.matches ? 0.55 : twinkle(p.life);
      if (a > 0) { ctx.globalAlpha = a; ctx.fillStyle = '#d6d6d6'; ctx.fillRect(p.x, p.y, 1, 1); }
      alive.push(p);
    }
    state.particles = alive;
    state.carry += w * h * 0.35 * dt;
    while (state.carry >= 1) { state.particles.push(spawn(state, 0)); state.carry -= 1; }
    ctx.globalAlpha = 1;
  }

  function tick(now) {
    frame = 0;
    for (const [el, state] of fields) {
      if (!el.isConnected) { fields.delete(el); continue; }
      const dt = Math.min(0.05, (now - state.last) / 1000);
      state.last = now;
      draw(state, dt);
    }
    if (fields.size && !reduce.matches) frame = requestAnimationFrame(tick);
  }

  window.__ovInk = function () {
    for (const el of fields.keys()) if (!el.isConnected) fields.delete(el);
    document.querySelectorAll('.ov-fieldrow-value.ov-secret').forEach(attach);
  };
})();
