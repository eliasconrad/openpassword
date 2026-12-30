'use strict';
/* OpenPassword approval prompt. Native code renders a request with __opApproval.render(),
   and receives decisions through the "approval" message handler. No secret is stored here;
   a typed master password is sent once to native code and the field is cleared. */
(function () {
  const VB = window.__OV_VIEWBOXES || {};
  const root = document.getElementById('approval');
  let req = null;
  let busy = false;
  let error = '';
  let usePassword = false;
  let collapsed = false;

  const esc = s => String(s == null ? '' : s).replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
  const icon = (name, size = 16) => `<svg width="${size}" height="${size}" viewBox="${VB['opencode-v2-icon-' + name] || '0 0 16 16'}" fill="none" aria-hidden="true"><use href="#opencode-v2-icon-${name}"></use></svg>`;
  const touchIcon = size => `<svg width="${size}" height="${size}" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.5" stroke-linecap="round" aria-hidden="true"><path d="M6.5 5.5A8 8 0 0 1 20 11.5v1.5M4.2 9A8 8 0 0 0 4 11.5V14M8 19.5a12 12 0 0 0 1.5-6V11.5a2.5 2.5 0 0 1 5 0v1.5M12 11.5v2a15 15 0 0 1-1.8 7.2M15.8 20a19 19 0 0 0 .9-4.5M8 11.5a4 4 0 0 1 8 0"/></svg>`;
  const send = msg => { try { window.webkit.messageHandlers.approval.postMessage(msg); } catch (_) {} };

  // One OpenCode blue glow for every request; risk is carried by tags and callouts, not the hero.
  const TONES = {};
  const ACTIONS = { reveal: 'Reveal secret values', use: 'Use a secret', create: 'Create an item', update: 'Update an item', rotate: 'Rotate a secret', trash: 'Move an item to Trash', rule: 'Continue after a rule check', 'passkey-create': 'Save a passkey for this website', 'passkey-use': 'Sign in with a passkey', 'browser-pair': 'Connect a browser for autofill', 'card-fill': 'Fill a payment card' };

  function durationText(m) {
    if (m >= 60) { const h = Math.round((m / 60) * 10) / 10; return `${h} hour${m >= 120 ? 's' : ''}`; }
    return `${m} minutes`;
  }
  function targetText(r) {
    const item = (r.itemTitle || '').trim(), vault = (r.vaultName || '').trim();
    if (!vault) return item || 'Your vault';
    if (!item || item === 'All vaults') return vault;
    return `${item} · ${vault}`;
  }
  function needsPassword() { return usePassword || !req.biometricAvailable; }

  function logoHTML(r) {
    if (r.logo) return `<img class="op-logo" src="${esc(r.logo)}" alt="">`;
    return `<span class="op-logo op-monogram" aria-hidden="true">${esc((r.agentName || 'A').trim().charAt(0).toUpperCase())}</span>`;
  }

  function render() {
    if (!req) { root.innerHTML = ''; return; }
    const r = req;
    const reveal = r.kind === 'reveal';
    const rows = [
      ['Action', esc(ACTIONS[r.kind] || 'Access the vault')],
      ['Target', esc(targetText(r))],
      [String(r.kind || '').startsWith('passkey-') ? 'Requested by' : 'Agent token', esc(r.tokenName)],
    ];
    if (r.clientName && r.clientName.toLowerCase() !== 'mcp client') rows.push(['Client', `${esc(r.clientName)} <span data-component="tag">self-reported</span>`]);
    if (r.tool) rows.push(['Tool', `<span class="op-mono">${esc(r.tool)}</span>`]);
    if (r.detail) rows.push(['Details', esc(r.detail).replace(/\n/g, '<br>')]);
    if (r.ruleName) rows.push(['Rule', esc(r.ruleName)]);

    const tags = [];
    if (reveal) tags.push('<span data-component="tag" data-variant="danger">High risk · secret values</span>');
    if (r.kind === 'rule') tags.push('<span data-component="tag">Rule requires approval</span>');

    const pw = needsPassword();
    const auth = pw
      ? `<div class="op-auth">
          <div class="op-auth-label"><span>Enter your master password to approve</span>${r.biometricAvailable ? '<button type="button" class="op-link" data-op="touchid">Use Touch ID</button>' : ''}</div>
          <div data-component="text-input-v2" data-appearance="large" data-leading-icon ${error ? 'data-invalid' : ''}>
            <div data-slot="text-input-v2-value"><span data-slot="text-input-v2-leading-icon">${icon('lock', 14)}</span>
            <input data-slot="text-input-v2-input" id="op-password" type="password" placeholder="Master password" autocomplete="off" spellcheck="false" ${busy ? 'disabled' : ''}></div>
          </div>
        </div>`
      : `<div class="op-touchid"><span class="op-touchid-icon">${touchIcon(16)}</span><span>Confirm with Touch ID or your Mac password, or <button type="button" class="op-link" data-op="password">use your master password</button></span></div>`;

    const durations = (r.options || []).map(m => `<button type="button" data-component="button-v2" data-size="large" data-variant="neutral" data-op="approve" data-duration="${m}" ${busy ? 'disabled' : ''}>${icon('clock', 14)}<span>${esc(durationText(m))}</span></button>`).join('');

    const shownId = root.getAttribute('data-shown');
    root.innerHTML = `<div data-component="dialog-v2" ${shownId === r.id ? 'data-settled ' : ''}data-fit data-kind="${esc(r.kind)}" style="--op-tone:${TONES[r.kind] || 'var(--v2-blue-600)'}">
      <div data-slot="dialog-container" class="console-dialog-front">
        <div data-slot="dialog-content">
          <header class="op-hero">
            <span class="op-eyebrow">${icon('lock', 12)}OpenPassword approval</span>
            <span class="op-logo-wrap">${logoHTML(r)}</span>
            <p class="op-caption" title="${esc(r.agentName)} requests approval for an action on ${esc((r.itemTitle || '').trim() || 'your vault')}"><strong>${esc(r.agentName)}</strong> requests approval for an action on <strong>${esc((r.itemTitle || '').trim() || 'your vault')}</strong></p>
            ${tags.length ? `<div class="op-tags">${tags.join('')}</div>` : ''}
          </header>
          <div data-slot="dialog-body">
            <div class="op-section">
              <section class="activity-card-inset op-details" ${collapsed ? 'data-collapsed' : ''}>
                <button type="button" class="op-details-toggle" data-op="toggle" aria-expanded="${!collapsed}"><span>Request details</span>${icon('chevron-down', 16)}</button>
                <dl class="activity-facts">${rows.map(([k, v]) => `<div><dt>${k}</dt><dd>${v}</dd></div>`).join('')}</dl>
                ${r.reason ? `<div class="op-reason"><div class="op-reason-head"><span>Agent's reasoning</span><span data-component="tag" data-variant="subtle">AI generated</span></div><p class="op-reason-text">“${esc(r.reason)}”</p></div>` : ''}
              </section>
            </div>
          </div>
          <div class="op-fixed">
            <div class="op-section op-callouts">
              <div class="op-callout" data-tone="warning">${icon('warning', 16)}<span>AI-generated reasoning can be wrong. Check what this agent will do before you approve.</span></div>
              ${r.riskText ? `<div class="op-callout" data-tone="${reveal || r.kind === 'trash' ? 'danger' : 'info'}">${icon(reveal ? 'warning' : 'shield', 16)}<span>${esc(r.riskText)}</span></div>` : ''}
            </div>
            <div class="op-section">${auth}${error ? `<div class="op-error" role="alert" style="margin-top:8px">${icon('circle-exclamation', 14)}<span>${esc(error)}</span></div>` : ''}</div>
          </div>
          <div data-slot="dialog-footer">
            <button type="button" data-component="button-v2" data-size="large" data-variant="ghost-muted" data-op="deny" ${busy ? 'disabled' : ''}><span>Deny</span></button>
            <span class="op-footer-spacer"></span>
            ${durations}
            <button type="button" data-component="button-v2" data-size="large" data-variant="submit" data-op="approve" ${busy ? 'disabled' : ''}>${pw ? icon('lock', 14) : touchIcon(14)}<span>${busy ? 'Approving…' : reveal ? 'Approve and reveal' : 'Approve'}</span></button>
          </div>
          <div class="op-footnote">Requests deny automatically after 120 seconds. Every decision is recorded in Agent activity and Audit. Secret values are never logged.</div>
        </div>
      </div>
    </div>`;
    root.setAttribute('data-shown', r.id);
    const field = document.getElementById('op-password');
    if (field && !busy) field.focus();
    reportSize();
  }

  function reportSize() {
    // Report the natural height; the body scrolls when the screen is smaller.
    requestAnimationFrame(() => {
      const part = sel => { const el = root.querySelector(sel); return el ? el.getBoundingClientRect().height : 0; };
      const body = root.querySelector('[data-slot=dialog-body]');
      const fixed = part('.op-hero') + part('.op-fixed') + part('[data-slot=dialog-footer]') + part('.op-footnote');
      send({ op: 'size', height: Math.ceil(fixed + (body ? body.scrollHeight : 0) + 40) });
    });
  }

  function shake() {
    const dialog = root.querySelector('[data-component=dialog-v2]');
    if (!dialog) return;
    dialog.removeAttribute('data-shaking');
    void dialog.offsetWidth;
    dialog.setAttribute('data-shaking', '');
    setTimeout(() => dialog.removeAttribute('data-shaking'), 400);
  }

  function approve(duration) {
    if (busy || !req) return;
    let password = null;
    if (needsPassword()) {
      const field = document.getElementById('op-password');
      password = field ? field.value.trim() : '';
      if (field) field.value = '';
      if (!password) { error = 'Enter your master password to approve.'; render(); shake(); return; }
    }
    send({ op: 'approve', id: req.id, duration: duration || null, password });
  }

  document.addEventListener('click', e => {
    const el = e.target.closest('[data-op]');
    if (!el || el.disabled) return;
    const op = el.dataset.op;
    if (op === 'approve') approve(el.dataset.duration ? Number(el.dataset.duration) : null);
    else if (op === 'deny') { if (!busy && req) send({ op: 'deny', id: req.id }); }
    else if (op === 'password') { usePassword = true; error = ''; render(); }
    else if (op === 'touchid') { usePassword = false; error = ''; render(); }
    else if (op === 'toggle') { collapsed = !collapsed; render(); }
  });
  document.addEventListener('keydown', e => {
    if (e.repeat) { if (e.key === 'Enter') e.preventDefault(); return; }
    // Enter on a focused button keeps that button's own action (Deny stays Deny).
    if (e.key === 'Enter' && e.target.closest && e.target.closest('button,[data-op]')) return;
    if (e.key === 'Enter' && !e.isComposing) { e.preventDefault(); approve(null); }
    else if (e.key === 'Escape') { e.preventDefault(); if (!busy && req) send({ op: 'deny', id: req.id }); }
  });

  window.__opApproval = {
    render(r) { req = r; busy = false; error = ''; usePassword = !r.biometricAvailable; collapsed = false; render(); },
    busy(on) { busy = !!on; render(); },
    error(message) { busy = false; error = message || 'Could not complete the request.'; render(); shake(); },
  };
  send({ op: 'ready' });
})();
