'use strict';
/* OpenPassword content script (isolated world, every frame).
   - Finds login, sign-up and one-time-code fields and shows an inline OpenPassword button.
   - Fills only after a trusted click; values come from the app via the background worker,
     which matches this frame's own URL. Nothing is filled on a page the item is not saved for.
   - Offers to save or update a login after a form submit.
   - Relays WebAuthn requests from webauthn-main.js (MAIN world) to the background worker. */
(() => {
  if (window.__openPasswordContent) return;
  window.__openPasswordContent = true;

  const send = msg => new Promise(resolve => {
    try { chrome.runtime.sendMessage(msg, r => { void chrome.runtime.lastError; resolve(r || { ok: false, code: 'host', error: 'No answer from OpenPassword.' }); }); }
    catch (_) { resolve({ ok: false, code: 'host', error: 'The extension was reloaded. Reload this page.' }); }
  });

  /* ---------- WebAuthn relay ---------- */

  window.addEventListener('message', event => {
    if (event.source !== window) return;
    const data = event.data;
    if (!data || data.__op !== 'webauthn-req' || typeof data.id !== 'string') return;
    const type = data.kind === 'create' ? 'op:passkeyCreate' : data.kind === 'get' ? 'op:passkeyGet' : null;
    if (!type) return;
    send({ type, options: data.options }).then(result => {
      window.postMessage({ __op: 'webauthn-res', id: data.id, result }, location.origin === 'null' ? '*' : location.origin);
    });
  });

  /* ---------- field detection ---------- */

  const USER_HINT = /user|email|e-mail|login|account|identifier|phone|handle/i;
  const OTP_HINT = /one.?time|otp|totp|2fa|mfa|two.?factor|verification.?code|security.?code|auth.?code|passcode|token/i;
  const SIGNUP_HINT = /sign.?up|register|registration|create.?(an.?)?account|join|new.?password|confirm.?password|choose.?password/i;
  const SUBMIT_HINT = /log.?in|sign.?in|continue|next|submit|register|sign.?up|create|join|verify|save|update|change/i;

  const textOf = el => [el.name, el.id, el.getAttribute('autocomplete'), el.getAttribute('placeholder'), el.getAttribute('aria-label'), el.className && String(el.className)].filter(Boolean).join(' ');
  const ac = el => String(el.getAttribute('autocomplete') || '').toLowerCase();

  function visible(el) {
    if (!el.isConnected || el.disabled || el.readOnly) return false;
    const r = el.getBoundingClientRect();
    if (r.width < 24 || r.height < 12) return false;
    const s = getComputedStyle(el);
    return s.visibility !== 'hidden' && s.display !== 'none' && Number(s.opacity) > 0.05;
  }

  function inputs(root) {
    return [...root.querySelectorAll('input')].filter(el => visible(el));
  }

  function isTextLike(el) {
    const t = (el.type || 'text').toLowerCase();
    return t === 'text' || t === 'email' || t === 'tel' || t === 'number' || t === '';
  }

  function isOTP(el) {
    if (!isTextLike(el)) return false;
    if (ac(el) === 'one-time-code') return true;
    const max = Number(el.maxLength);
    return OTP_HINT.test(textOf(el)) && (!(max > 0) || (max >= 4 && max <= 10) || max === 1);
  }

  function isUsername(el) {
    if (!isTextLike(el) || isOTP(el)) return false;
    const a = ac(el);
    if (a.includes('username') || a.includes('email') || a.includes('webauthn')) return true;
    if ((el.type || '').toLowerCase() === 'email') return true;
    return USER_HINT.test(textOf(el)) && !/search|query|coupon|promo/i.test(textOf(el));
  }

  function scope(el) { return el.form || el.closest('form') || el.ownerDocument.body; }

  function isNewPassword(el, root) {
    if (ac(el) === 'new-password') return true;
    if (ac(el) === 'current-password') return false;
    const pw = inputs(root).filter(i => i.type === 'password');
    if (pw.length >= 2) return true;
    const label = textOf(el) + ' ' + (root.getAttribute && (root.getAttribute('action') || root.id || '') || '');
    return SIGNUP_HINT.test(label) || SIGNUP_HINT.test(((root.innerText || '').slice(0, 600)));
  }

  /** Describes the login form around a field. */
  function analyze(field) {
    const root = scope(field);
    const all = inputs(root);
    const passwords = all.filter(i => i.type === 'password');
    const before = passwords.length ? all.slice(0, all.indexOf(passwords[0])) : all;
    const username = field.type !== 'password' && isUsername(field) ? field : [...before].reverse().find(isUsername) || null;
    const signup = passwords.some(p => isNewPassword(p, root));
    const current = passwords.find(p => ac(p) === 'current-password') || (signup ? null : passwords[0]) || null;
    const fresh = passwords.filter(p => p !== current && isNewPassword(p, root));
    const otp = all.filter(isOTP);
    return { root, username, passwords, current, fresh, otp, signup };
  }

  /* Cards and addresses: autocomplete tokens first, then common names. */
  const CARD_AC = { 'cc-number': 'number', 'cc-name': 'name', 'cc-exp': 'exp', 'cc-exp-month': 'month', 'cc-exp-year': 'year', 'cc-csc': 'cvc', 'cc-given-name': 'name', 'cc-family-name': 'name' };
  const CARD_HINTS = [[/card.?num|cc.?num|cardnumber|credit.?card|kartennummer/i, 'number'], [/cvc|cvv|csc|security.?code|prüfnummer/i, 'cvc'],
    [/exp.*(month|mm)|card.?month/i, 'month'], [/exp.*(year|yy)|card.?year/i, 'year'], [/expir|exp.?date|mm.?\/?.?yy|ablauf/i, 'exp'], [/name.?on.?card|card.?holder|cc.?name/i, 'name']];
  const ID_AC = { 'name': 'name', 'given-name': 'given', 'family-name': 'family', 'email': 'email', 'tel': 'phone', 'tel-national': 'phone',
    'street-address': 'address', 'address-line1': 'address' };
  function cardRole(el) {
    if (!(el instanceof HTMLInputElement || el instanceof HTMLSelectElement)) return null;
    const tokens = ac(el).split(/\s+/);
    for (const t of tokens) if (CARD_AC[t]) return CARD_AC[t];
    const text = textOf(el);
    for (const [re, role] of CARD_HINTS) if (re.test(text)) return role;
    return null;
  }
  function idRole(el) {
    if (!(el instanceof HTMLInputElement || el instanceof HTMLTextAreaElement)) return null;
    for (const t of ac(el).split(/\s+/)) if (ID_AC[t]) return ID_AC[t];
    return null;
  }
  /** Visible to the user: rendered, not faded or clipped away, and not covered at its centre
      once scrolled into view. Hidden fields are never filled. */
  function reallyVisible(el) {
    if (!visible(el)) return false;
    if (typeof el.checkVisibility === 'function' && !el.checkVisibility({ opacityProperty: true, visibilityProperty: true, contentVisibilityAuto: true })) return false;
    let r = el.getBoundingClientRect();
    let opacity = 1;
    let rect = { left: r.left, top: r.top, right: r.right, bottom: r.bottom };
    // Walk the flattened tree (slots and shadow hosts too), as the renderer paints it.
    for (let a = el; a && a !== document.documentElement; a = flatParent(a)) {
      const st = getComputedStyle(a);
      opacity *= Number(st.opacity);
      if (st.clipPath !== 'none' || (st.clip && st.clip !== 'auto')) return false;
      if (st.filter !== 'none' || (st.maskImage && st.maskImage !== 'none') || (st.webkitMaskImage && st.webkitMaskImage !== 'none')) return false;
      if (a !== el && st.overflow !== 'visible') {
        const ar = a.getBoundingClientRect();
        rect = { left: Math.max(rect.left, ar.left), top: Math.max(rect.top, ar.top), right: Math.min(rect.right, ar.right), bottom: Math.min(rect.bottom, ar.bottom) };
      }
    }
    if (opacity < 0.5) return false;
    // Most of the field must remain after every clipping ancestor.
    const area = Math.max(0, rect.right - rect.left) * Math.max(0, rect.bottom - rect.top);
    if (area < 0.6 * r.width * r.height) return false;
    // Off-screen: bring it into view, then check that nothing covers it.
    if (r.top < 0 || r.left < 0 || r.bottom > innerHeight || r.right > innerWidth) {
      el.scrollIntoView({ block: 'nearest', inline: 'nearest' });
      r = el.getBoundingClientRect();
    }
    const cx = r.left + r.width / 2, cy = r.top + r.height / 2;
    if (cx < 0 || cy < 0 || cx >= innerWidth || cy >= innerHeight) return false;
    const root = el.getRootNode();
    const top = (root && root.elementFromPoint ? root : document).elementFromPoint(cx, cy);
    if (!top) return false;
    return top === el || el.contains(top) || (top.tagName === 'LABEL' && top.control === el);
  }

  function flatParent(a) {
    if (a.assignedSlot) return a.assignedSlot;
    if (a.parentElement) return a.parentElement;
    const root = a.getRootNode();
    return root instanceof ShadowRoot ? root.host : null;
  }

  /** Paint-level check by the browser (IntersectionObserver v2): keeps only fields that are
      really visible, not covered or faded by anything. Without v2 support, all pass. */
  function paintVisible(list) {
    if (!IO_V2 || !list.length) return Promise.resolve(list);
    // Our own overlay counts as covering every field for Chrome's occlusion check, so it
    // is taken out of the page while the browser checks.
    const host = ui && ui.host;
    if (host) host.style.setProperty('display', 'none', 'important');
    return new Promise(resolve => {
      const seen = new Map();
      let finished = false;
      const finish = () => {
        if (finished) return;
        finished = true;
        io.disconnect();
        if (host) host.style.removeProperty('display');
        resolve(list.filter(f => seen.get(f.el) === true));
      };
      // The first report can come before the browser has painted: keep the latest value.
      const io = new IntersectionObserver(entries => {
        for (const e of entries) seen.set(e.target, e.isVisible);
        if (list.every(f => seen.get(f.el) === true)) finish();
      }, { trackVisibility: true, delay: 100, threshold: [0] });
      list.forEach(f => io.observe(f.el));
      setTimeout(finish, 700);
    });
  }


  const ROLE_LABELS = { name: 'name', given: 'name', family: 'name', email: 'email', phone: 'phone', address: 'address' };
  /** What an address fill would write into this form, for the menu row ("name, email, phone"). */
  function identityPreview(snapshot) {
    const kinds = [...new Set(snapshot.map(f => ROLE_LABELS[f.role]))];
    return kinds.length ? 'Fills ' + kinds.join(', ') : '';
  }

  function fieldsIn(root, roleOf) {
    return [...root.querySelectorAll('input, select, textarea')].filter(el => roleOf(el) && reallyVisible(el)).map(el => ({ el, role: roleOf(el) }));
  }

  function kindOf(el) {
    if (!(el instanceof HTMLInputElement) || !visible(el)) return null;
    if (el.type === 'password') return isNewPassword(el, scope(el)) ? 'new-password' : 'password';
    if (isOTP(el)) return 'otp';
    if (cardRole(el) && (cardRole(el) !== 'name' || fieldsIn(scope(el), cardRole).some(f => f.role === 'number'))) return 'card';
    // Address forms (checkout, sign-up details) without a password field.
    if (idRole(el) && !inputs(scope(el)).some(i => i.type === 'password') && fieldsIn(scope(el), idRole).length >= 2) return 'identity';
    if (isUsername(el)) {
      const root = scope(el);
      const hasPw = inputs(root).some(i => i.type === 'password');
      // Multi-step logins show the username first; require a login-like field without a password.
      if (hasPw || ac(el).includes('username') || ac(el).includes('email') || (el.type || '').toLowerCase() === 'email' || /log.?in|sign.?in|user|email/i.test(textOf(el))) return 'username';
    }
    return null;
  }

  /* ---------- value setting ---------- */

  const nativeSetter = Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value').set;
  function setValue(el, value) {
    el.focus({ preventScroll: true });
    nativeSetter.call(el, value);
    el.dispatchEvent(new InputEvent('input', { bubbles: true, composed: true, inputType: 'insertReplacementText', data: value }));
    el.dispatchEvent(new Event('change', { bubbles: true }));
  }

  function fillOTP(fields, code) {
    const singles = fields.filter(f => Number(f.maxLength) === 1);
    if (singles.length >= code.length) { [...code].forEach((ch, i) => setValue(singles[i], ch)); return; }
    if (fields[0]) setValue(fields[0], code);
  }

  function setAny(el, value) {
    if (value == null || value === '') return;
    if (el instanceof HTMLSelectElement) {
      const v = String(value).toLowerCase();
      const opt = [...el.options].find(o => o.value.toLowerCase() === v || o.text.trim().toLowerCase() === v
        || Number(o.value) === Number(value) || o.value.endsWith(String(value).slice(-2)) && String(value).length === 4 && o.value.length === 2);
      if (!opt) return;
      el.focus({ preventScroll: true });
      el.value = opt.value;
      el.dispatchEvent(new Event('input', { bubbles: true }));
      el.dispatchEvent(new Event('change', { bubbles: true }));
      return;
    }
    if (el instanceof HTMLTextAreaElement) {
      el.focus({ preventScroll: true });
      Object.getOwnPropertyDescriptor(HTMLTextAreaElement.prototype, 'value').set.call(el, value);
      el.dispatchEvent(new InputEvent('input', { bubbles: true, composed: true, inputType: 'insertReplacementText', data: value }));
      el.dispatchEvent(new Event('change', { bubbles: true }));
      return;
    }
    setValue(el, value);
  }

  /** The fields shown to the user when the menu opened, still in place and still visible. */
  async function stillApproved(snapshot, roleOf) {
    const now = snapshot.filter(f => f.el.isConnected && roleOf(f.el) === f.role && reallyVisible(f.el));
    return paintVisible(now);
  }

  async function fillCard(snapshot, card) {
    const year2 = String(card.expYear || '').slice(-2);
    for (const { el, role } of await stillApproved(snapshot, cardRole)) {
      if (role === 'number') setAny(el, card.number);
      else if (role === 'name') setAny(el, card.name);
      else if (role === 'cvc') setAny(el, card.cvc);
      else if (role === 'month') setAny(el, card.expMonth);
      else if (role === 'year') setAny(el, el instanceof HTMLSelectElement || Number(el.maxLength) !== 2 ? card.expYear : year2);
      else if (role === 'exp') {
        const max = Number(el.maxLength);
        const long = el.placeholder && /yyyy/i.test(el.placeholder);
        setAny(el, card.expMonth && card.expYear ? `${card.expMonth}/${long || max >= 7 ? card.expYear : year2}` : card.expiry);
      }
    }
  }

  async function fillIdentity(snapshot, id) {
    for (const { el, role } of await stillApproved(snapshot, idRole)) setAny(el, id[role] || '');
  }

  /* ---------- inline UI (closed shadow root) ---------- */

  const CSS = `
    :host { all: initial; }
    * { box-sizing: border-box; font-family: Inter, -apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif; }
    .btn { position: fixed; width: 22px; height: 22px; border-radius: 6px; border: 0; padding: 0; cursor: pointer;
      background: linear-gradient(180deg, #5a78ff, #3b5cf6); box-shadow: 0 1px 2px rgba(0,0,0,.35), inset 0 1px 0 rgba(255,255,255,.18);
      display: none; align-items: center; justify-content: center; z-index: 2147483647; }
    .btn svg { width: 12px; height: 12px; }
    .menu { position: fixed; min-width: 260px; max-width: 340px; max-height: 320px; overflow: auto; z-index: 2147483647;
      background: #141414; color: #ededed; border: 0.5px solid #2e2e2e; border-radius: 10px; padding: 4px;
      box-shadow: 0 12px 32px rgba(0,0,0,.45), 0 0 0 0.5px rgba(255,255,255,.04) inset; display: none; font-size: 13px; line-height: 18px; }
    .head { display: flex; align-items: center; gap: 6px; padding: 6px 8px 4px; color: #8f8f8f; font-size: 11px; letter-spacing: .02em; text-transform: uppercase; }
    .row { display: flex; align-items: center; gap: 10px; width: 100%; padding: 7px 8px; border: 0; background: transparent; color: inherit; text-align: left; border-radius: 6px; cursor: pointer; font-size: 13px; }
    .row:hover, .row:focus-visible, .row.sel { background: #1f1f1f; outline: none; }
    .row.sel { box-shadow: inset 0 0 0 0.5px #3b5cf6; }
    .foot { border-top: 0.5px solid #262626; margin-top: 4px; padding-top: 4px; }
    .row.small { padding: 5px 8px; color: #8f8f8f; font-size: 12px; }
    .warn { color: #f5a524; }
    .tile { flex: none; width: 24px; height: 24px; border-radius: 6px; background: #232323; color: #cfcfcf; display: grid; place-items: center; font-weight: 600; font-size: 12px; }
    .tile.accent { background: linear-gradient(180deg, #5a78ff, #3b5cf6); color: #fff; }
    .txt { min-width: 0; display: flex; flex-direction: column; }
    .t1 { white-space: nowrap; overflow: hidden; text-overflow: ellipsis; color: #ededed; font-weight: 500; }
    .t2 { white-space: nowrap; overflow: hidden; text-overflow: ellipsis; color: #8f8f8f; font-size: 12px; }
    .note { padding: 8px; color: #a0a0a0; font-size: 12px; }
    .bar { position: fixed; top: 16px; right: 16px; width: 340px; z-index: 2147483647; background: #141414; color: #ededed;
      border: 0.5px solid #2e2e2e; border-radius: 12px; padding: 14px; box-shadow: 0 16px 40px rgba(0,0,0,.5); font-size: 13px; line-height: 18px; }
    .bar h1 { margin: 0 0 2px; font-size: 13px; font-weight: 600; display: flex; align-items: center; gap: 8px; }
    .bar p { margin: 0 0 12px; color: #a0a0a0; font-size: 12px; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
    .actions { display: flex; justify-content: flex-end; gap: 8px; }
    .b { height: 28px; padding: 0 12px; border-radius: 7px; border: 0.5px solid #333; background: #1c1c1c; color: #ededed; font-size: 12px; font-weight: 500; cursor: pointer; }
    .b.primary { border: 0; color: #fff; background: linear-gradient(180deg, #5a78ff, #3b5cf6); box-shadow: inset 0 1px 0 rgba(255,255,255,.18); }
    .b:focus-visible, .btn:focus-visible { outline: 2px solid #5a78ff; outline-offset: 2px; }
  `;
  const KEY_SVG = '<svg viewBox="0 0 16 16" fill="none" aria-hidden="true"><circle cx="5.5" cy="8" r="3" stroke="#fff" stroke-width="1.6"/><path d="M8.5 8h6M12.5 8v2.5M14.5 8v1.8" stroke="#fff" stroke-width="1.6" stroke-linecap="round"/></svg>';

  let ui = null;
  function getUI() {
    if (ui) return ui;
    const host = document.createElement('openpassword-ui');
    // Inline !important beats page styles, so the page cannot make the UI invisible
    // (opacity, filters, transforms) to trick a click on it.
    host.setAttribute('style', 'all: initial !important; position: fixed !important; inset: 0 auto auto 0 !important; width: 0 !important; height: 0 !important; opacity: 1 !important; visibility: visible !important; filter: none !important; transform: none !important; clip-path: none !important; mix-blend-mode: normal !important; pointer-events: auto !important; z-index: 2147483647 !important; overflow: visible !important; margin: 0 !important; padding: 0 !important; border: 0 !important; background: none !important;');
    const shadow = host.attachShadow({ mode: 'closed' });
    shadow.innerHTML = `<style>${CSS}</style><button class="btn" type="button" aria-label="OpenPassword" title="OpenPassword">${KEY_SVG}</button><div class="menu" role="menu"></div><div class="bar" hidden></div>`;
    (document.documentElement || document.body).appendChild(host);
    // The top layer is above every page element, also above page overlays.
    try { host.popover = 'manual'; host.showPopover(); } catch (_) { /* older Chromium */ }
    ui = { host, shadow, btn: shadow.querySelector('.btn'), menu: shadow.querySelector('.menu'), bar: shadow.querySelector('.bar') };
    ui.btn.addEventListener('mousedown', e => e.preventDefault());
    ui.btn.addEventListener('click', e => { if (trustedClick(e, false)) toggleMenu(); });
    ui.menu.addEventListener('mousedown', e => e.preventDefault());
    return ui;
  }

  const esc = s => String(s == null ? '' : s).replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));

  let active = null; // { field, kind }
  let menuOpen = false;
  let menuShownAt = 0;
  let menuVisibleSince = 0;
  let lastMenuPos = '';
  const IO_V2 = typeof IntersectionObserverEntry !== 'undefined' && 'isVisible' in IntersectionObserverEntry.prototype;
  let visObserver = null;

  // Restarts the click delay: called whenever the menu content or position changes, and
  // moves our UI to the top of the top layer again.
  function markShown() {
    menuShownAt = performance.now();
    menuVisibleSince = 0;
    // A row we preselected counts as chosen once the menu has been seen; a row the user
    // chose before the menu moved or changed must be chosen again.
    selectedAt = preselected ? menuShownAt + 400 : 0;
    if (ui) {
      try { ui.host.hidePopover(); ui.host.showPopover(); } catch (_) { /* no popover support */ }
      if (IO_V2) {
        if (visObserver) visObserver.disconnect();
        visObserver = new IntersectionObserver(entries => {
          for (const entry of entries) menuVisibleSince = entry.isVisible ? (menuVisibleSince || performance.now()) : 0;
        }, { trackVisibility: true, delay: 100, threshold: [1] });
        visObserver.observe(ui.menu);
      }
    }
  }

  // Another popover or modal dialog on top of ours: close the menu.
  document.addEventListener('toggle', e => {
    if (menuOpen && ui && e.target !== ui.host && e.newState === 'open') closeMenu();
  }, true);

  // A click counts only when the user made it, our UI was really on top at that point,
  // and (for menu rows) the menu was visible long enough to be seen.
  /** The menu has been on screen, fully visible and on top, for at least 400 ms. */
  function menuSeen() {
    if (!ui) return false;
    if (performance.now() - menuShownAt < 400) return false;
    // Where the browser can tell, the menu must have been fully visible (not covered,
    // not faded) for 400 ms.
    if (IO_V2 && (!menuVisibleSince || performance.now() - menuVisibleSince < 400)) return false;
    return hostIntact();
  }

  function hostIntact() {
    if (typeof ui.host.checkVisibility === 'function' && !ui.host.checkVisibility({ opacityProperty: true, visibilityProperty: true })) return false;
    const st = getComputedStyle(ui.host);
    return st.opacity === '1' && st.visibility === 'visible' && st.filter === 'none' && st.transform === 'none';
  }

  function trustedClick(e, isMenuRow) {
    if (!e.isTrusted || !ui) return false;
    if (isMenuRow && !menuSeen()) return false;
    if (!hostIntact()) return false;
    return document.elementFromPoint(e.clientX, e.clientY) === ui.host;
  }

  function place() {
    if (!active || !ui) return;
    const r = active.field.getBoundingClientRect();
    if (r.bottom < 0 || r.top > innerHeight) { ui.btn.style.display = 'none'; return; }
    ui.btn.style.display = 'flex';
    ui.btn.style.top = `${Math.round(r.top + (r.height - 22) / 2)}px`;
    ui.btn.style.left = `${Math.round(r.right - 22 - 6)}px`;
    if (menuOpen) {
      const top = `${Math.round(r.bottom + 4)}px`;
      const left = `${Math.round(Math.max(8, Math.min(r.left, innerWidth - 348)))}px`;
      ui.menu.style.top = top;
      ui.menu.style.left = left;
      if (top + left !== lastMenuPos) { lastMenuPos = top + left; markShown(); }
    }
  }

  let hiddenHere = false;
  function showFor(field, kind) {
    if (hiddenHere) return;
    getUI();
    if (!active || active.field !== field) closeMenu();
    active = { field, kind };
    place();
  }

  function hideAll() {
    if (!ui) return;
    ui.btn.style.display = 'none';
    closeMenu();
    active = null;
  }

  function closeMenu() {
    menuOpen = false;
    if (visObserver) { visObserver.disconnect(); visObserver = null; }
    menuVisibleSince = 0;
    if (ui) { ui.menu.style.display = 'none'; ui.menu.innerHTML = ''; }
    menuRows = [];
    selected = -1;
    preselected = false;
  }

  let menuRows = []; // [{ el, action }]
  let selected = -1;
  let selectedAt = 0;
  let menuOpenedBy = 'user'; // 'user' (click, key) or 'auto' (next step of a sign-in)
  let preselected = false;   // first row chosen by us, not by an arrow key
  function select(index) {
    if (!menuRows.length) return;
    selected = (index + menuRows.length) % menuRows.length;
    menuRows.forEach((r, i) => r.el.classList.toggle('sel', i === selected));
    menuRows[selected].el.scrollIntoView({ block: 'nearest' });
  }

  function row(tile, t1, t2, onClick, accent) {
    const b = document.createElement('button');
    b.type = 'button';
    b.className = 'row';
    b.setAttribute('role', 'menuitem');
    b.innerHTML = `<span class="tile${accent ? ' accent' : ''}">${esc(tile)}</span><span class="txt"><span class="t1">${esc(t1)}</span>${t2 ? `<span class="t2">${esc(t2)}</span>` : ''}</span>`;
    b.addEventListener('click', e => { if (trustedClick(e, true)) onClick(); });
    menuRows.push({ el: b, action: onClick });
    return b;
  }

  function footer(menu) {
    const f = document.createElement('div');
    f.className = 'foot';
    const hide = row('', 'Hide OpenPassword on this site', '', async () => { await send({ type: 'op:hideSite' }); hiddenHere = true; hideAll(); });
    hide.classList.add('small');
    hide.querySelector('.tile').remove();
    f.appendChild(hide);
    menu.appendChild(f);
  }

  function note(text) {
    const d = document.createElement('div');
    d.className = 'note';
    d.textContent = text;
    return d;
  }

  function resetMenu(menu) {
    menuRows = [];
    selected = -1;
    menu.innerHTML = '<div class="head">OpenPassword</div>';
  }

  async function toggleMenu() {
    if (menuOpen) { closeMenu(); return; }
    if (!active) return;
    menuOpen = true;
    lastMenuPos = '';
    const { menu } = getUI();
    resetMenu(menu);
    menu.appendChild(note('Looking in OpenPassword…'));
    menu.style.display = 'block';
    place();
    const ctx = active;
    const wallet = ctx.kind === 'card' || ctx.kind === 'identity';
    const [res, recentRes] = await Promise.all([
      wallet ? send({ type: 'op:wallet', kind: ctx.kind }) : send({ type: 'op:matches' }),
      wallet ? Promise.resolve(null) : send({ type: 'op:recent' }),
    ]);
    if (!menuOpen || active !== ctx) return;
    resetMenu(menu);
    if (!res.ok) {
      if (res.code === 'locked') {
        menu.appendChild(row('•', 'Unlock OpenPassword', 'Opens the app to unlock', async () => { await send({ type: 'op:unlock' }); closeMenu(); }, true));
      } else {
        const n = note(res.error || 'OpenPassword is not available.');
        if (res.code === 'insecure') n.classList.add('warn');
        menu.appendChild(n);
      }
      footer(menu);
      markShown();
      return;
    }
    if (wallet) {
      const items = res.items || [];
      if (!items.length) menu.appendChild(note(ctx.kind === 'card' ? 'No cards saved in OpenPassword.' : 'No identities saved in OpenPassword.'));
      // The fields that will be filled are fixed now, when the user sees the menu.
      const snapshot = fieldsIn(scope(ctx.field), ctx.kind === 'card' ? cardRole : idRole);
      for (const item of items.slice(0, 8)) {
        const initial = (item.title || '?').trim().charAt(0).toUpperCase();
        const sub = ctx.kind === 'identity' ? [item.subtitle, identityPreview(snapshot)].filter(Boolean).join(' · ') : (item.subtitle || 'Card');
        menu.appendChild(row(initial, item.title, sub, () => fillWallet(item, ctx, snapshot)));
      }
    } else {
      if (ctx.kind === 'new-password') {
        menu.appendChild(row('+', 'Use a strong password', 'Generated by OpenPassword', () => useGenerated(ctx), true));
      }
      let items = (res.items || []).filter(i => ctx.kind === 'otp' ? i.hasTOTP : true);
      // Multi-step sign-in: the login chosen on the last step comes first.
      const recent = recentRes && recentRes.recent;
      if (recent && ctx.kind !== 'new-password') {
        const hit = items.find(i => i.id === recent.itemId);
        if (hit) {
          items = [hit, ...items.filter(i => i !== hit)];
        }
      }
      if (!items.length && ctx.kind !== 'new-password') menu.appendChild(note(ctx.kind === 'otp' ? 'No one-time codes saved for this site.' : 'No logins saved for this site.'));
      items.slice(0, 8).forEach((item, index) => {
        const initial = (item.title || '?').trim().charAt(0).toUpperCase();
        const isRecent = recent && item.id === recent.itemId;
        const sub = ctx.kind === 'otp' ? 'Fill one-time code' : (isRecent ? `Continue as ${item.username || item.title}` : (item.username || item.url || ''));
        menu.appendChild(row(initial, item.title, sub, () => fillItem(item.id, ctx, item.title), isRecent && index === 0));
      });
    }
    footer(menu);
    // A row is preselected only for a login menu the user opened. Cards, addresses and menus
    // that opened by themselves need an explicit arrow-key choice before Enter.
    const opened = menuOpenedBy;
    menuOpenedBy = 'user';
    preselected = !wallet && opened === 'user' && menuRows.length > 1;
    if (preselected) select(0);
    markShown();
    place();
  }

  async function fillWallet(item, ctx, snapshot) {
    closeMenu();
    const res = await send({ type: 'op:fillWallet', itemId: item.id });
    if (!res.ok) { flash(res.error || 'Could not fill.'); return; }
    if (res.card) await fillCard(snapshot, res.card);
    if (res.identity) await fillIdentity(snapshot, res.identity);
  }

  async function fillItem(itemId, ctx, title) {
    closeMenu();
    const form = analyze(ctx.field);
    const wantsOTP = ctx.kind === 'otp';
    const fields = wantsOTP ? ['totp'] : ['username', 'password'];
    const res = await send({ type: 'op:fill', itemId, fields, title: title || '' });
    if (!res.ok) { flash(res.error || 'Could not fill.'); return; }
    if (wantsOTP) { if (res.totp) fillOTP(form.otp.length ? form.otp : [ctx.field], res.totp); return; }
    if (res.username && form.username) setValue(form.username, res.username);
    const pwField = form.current || (ctx.kind === 'password' ? ctx.field : null);
    if (res.password && pwField) setValue(pwField, res.password);
    if (!form.username && !pwField && res.username && ctx.kind === 'username') setValue(ctx.field, res.username);
    lastFilled = { username: res.username || '', at: Date.now() };
  }

  async function useGenerated(ctx) {
    closeMenu();
    const res = await send({ type: 'op:generate' });
    if (!res.ok || !res.password) { flash(res.error || 'Could not generate a password.'); return; }
    const form = analyze(ctx.field);
    const targets = form.fresh.length ? form.fresh : [ctx.field];
    for (const f of targets) setValue(f, res.password);
  }

  function flash(text) {
    const { menu } = getUI();
    menu.innerHTML = '';
    menu.appendChild(note(text));
    menu.style.display = 'block';
    menuOpen = true;
    place();
    setTimeout(() => { if (menu.firstChild && menu.firstChild.textContent === text) closeMenu(); }, 2600);
  }

  document.addEventListener('focusin', e => {
    const el = e.composedPath ? e.composedPath()[0] : e.target;
    if (ui && el === ui.host) return;
    const kind = kindOf(el);
    if (!kind) { hideAll(); return; }
    const isNew = !active || active.field !== el;
    showFor(el, kind);
    // Next step of a multi-step sign-in (password or code page): offer the same login at once.
    if (isNew && !hiddenHere && (kind === 'password' || kind === 'otp') && !el.value) {
      send({ type: 'op:recent' }).then(r => { if (r && r.recent && active && active.field === el && !menuOpen && !el.value) { menuOpenedBy = 'auto'; toggleMenu(); } });
    }
  }, true);

  document.addEventListener('click', e => {
    if (!e.isTrusted || !active) return;
    const el = e.composedPath ? e.composedPath()[0] : e.target;
    if (el === active.field && !active.field.value && !menuOpen) toggleMenu();
    else if (ui && e.target !== ui.host && el !== active.field) closeMenu();
  }, true);

  // Keyboard: Down opens the menu, Up/Down move, Enter fills, Escape closes. Only real key
  // presses count, and only once the menu has been on screen long enough to be seen.
  document.addEventListener('keydown', e => {
    if (!e.isTrusted || !active) return;
    const el = e.composedPath ? e.composedPath()[0] : e.target;
    if (el !== active.field) return;
    if (e.repeat) { if (menuOpen && (e.key === 'Enter' || e.key.startsWith('Arrow'))) { e.preventDefault(); e.stopPropagation(); } return; }
    if (!menuOpen) {
      if (e.key === 'ArrowDown' && !e.altKey && !e.metaKey) { e.preventDefault(); e.stopPropagation(); menuOpenedBy = 'user'; toggleMenu(); }
      return;
    }
    if (e.key === 'Escape') { e.preventDefault(); e.stopPropagation(); closeMenu(); return; }
    if (e.key === 'ArrowDown' || e.key === 'ArrowUp') {
      e.preventDefault(); e.stopPropagation();
      if (selected < 0) select(e.key === 'ArrowDown' ? 0 : -1); else select(selected + (e.key === 'ArrowDown' ? 1 : -1));
      preselected = false;
      selectedAt = performance.now();
      return;
    }
    if (e.key === 'Enter' && selected >= 0 && menuRows[selected]) {
      e.preventDefault(); e.stopPropagation();
      // Same checks as a click: the menu was seen long enough and is really on top, and the
      // selection was made while it was visible.
      if (!menuSeen() || selectedAt < menuShownAt + 400) return;
      menuRows[selected].action();
    }
  }, true);
  addEventListener('scroll', place, true);
  addEventListener('resize', place);

  /* ---------- save after submit ---------- */

  let lastFilled = null;
  let lastCapture = { key: '', at: 0 };
  // Multi-step sign-in: remember the username typed on the previous step (this frame only).
  let rememberedUser = '';

  function capture(root) {
    const all = inputs(root.tagName ? root : document.body);
    const pws = all.filter(i => i.type === 'password' && i.value);
    const user = all.find(i => isUsername(i) && i.value);
    if (user) rememberedUser = user.value;
    if (!pws.length) return;
    const form = analyze(pws[0]);
    const password = (form.fresh.find(f => f.value) || form.current || pws[pws.length - 1]).value;
    const username = (form.username && form.username.value) || rememberedUser || (lastFilled && lastFilled.username) || '';
    const key = username + '\u0000' + password;
    if (lastCapture.key === key && Date.now() - lastCapture.at < 4000) return;
    lastCapture = { key, at: Date.now() };
    send({ type: 'op:capture', username, password });
  }

  document.addEventListener('submit', e => { if (e.isTrusted) capture(e.target); }, true);
  document.addEventListener('click', e => {
    if (!e.isTrusted) return;
    const btn = e.target && e.target.closest && e.target.closest('button, input[type=submit], input[type=button], [role=button]');
    if (!btn) return;
    const label = (btn.innerText || btn.value || btn.getAttribute('aria-label') || '').trim();
    if (btn.type === 'submit' || SUBMIT_HINT.test(label)) capture(btn.form || btn.closest('form') || document.body);
  }, true);
  document.addEventListener('keydown', e => {
    if (!e.isTrusted || e.key !== 'Enter') return;
    const el = e.target;
    if (el instanceof HTMLInputElement && (el.type === 'password' || isUsername(el))) capture(el.form || el.closest('form') || document.body);
  }, true);

  function showSavePrompt(p) {
    if (window.top !== window || !p) return;
    const { bar } = getUI();
    const update = p.action === 'update';
    bar.innerHTML = `<h1><span class="tile accent">${KEY_SVG}</span>${update ? 'Update password in OpenPassword?' : 'Save login to OpenPassword?'}</h1>
      <p>${esc(update ? p.title : p.host)}${p.username ? ' · ' + esc(p.username) : ''}</p>
      <div class="actions"><button class="b" data-a="no" type="button">Not now</button><button class="b primary" data-a="yes" type="button">${update ? 'Update password' : 'Save'}</button></div>`;
    bar.hidden = false;
    bar.querySelector('[data-a=no]').addEventListener('click', e => { if (!e.isTrusted) return; bar.hidden = true; send({ type: 'op:saveDismiss' }); });
    bar.querySelector('[data-a=yes]').addEventListener('click', async e => {
      if (!trustedClick(e, false)) return;
      const res = await send({ type: 'op:saveConfirm' });
      bar.innerHTML = `<h1>${res.ok ? (update ? 'Password updated' : 'Saved to OpenPassword') : esc(res.error || 'Could not save.')}</h1>`;
      setTimeout(() => { bar.hidden = true; }, 1800);
    });
  }

  chrome.runtime.onMessage.addListener((msg, _sender, sendResponse) => {
    if (!msg || typeof msg.type !== 'string') return;
    if (msg.type === 'op:showSave') { showSavePrompt(msg.prompt); sendResponse({ ok: true }); return; }
    if (msg.type === 'op:fillFromPopup' && window.top === window) {
      const pw = inputs(document).find(i => i.type === 'password');
      const user = inputs(document).find(isUsername);
      const field = pw || user;
      if (!field) { sendResponse({ ok: false, error: 'No login form on this page.' }); return; }
      fillItem(msg.itemId, { field, kind: field.type === 'password' ? 'password' : 'username' }).then(() => sendResponse({ ok: true }));
      return true;
    }
  });

  send({ type: 'op:hidden' }).then(r => { if (r && r.hidden) { hiddenHere = true; hideAll(); } });
  const boot = () => { if (window.top === window) send({ type: 'op:pendingSave' }).then(r => r && r.prompt && showSavePrompt(r.prompt)); };
  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', boot, { once: true }); else boot();
})();
