/* Agents: AI apps and command-line agents on this Mac, what each one can reach, and
   how to connect or cut it off. Discovery runs in Swift (AgentDiscovery.swift) and is
   read-only: OpenPassword never edits another app's configuration. Connecting creates a
   scoped token and shows the exact setup for that agent. */

S.agentScan = S.agentScan || null;
let agentScanBusy = false;

async function loadAgents(force = false) {
  if (agentScanBusy || (S.agentScan && !force)) return;
  agentScanBusy = true;
  const res = await call('agentsScan');
  agentScanBusy = false;
  if (res && res.ok) { S.agentScan = { agents: res.agents || [], bridgePath: res.bridgePath || 'openpassword-mcp', at: Date.now() }; if (S.page === 'agents') render(); }
}

/* A token belongs to the agent with the longest name inside the token name, so a
   "Claude Code" token is not also counted for the Claude app. */
function agentOwnerOf(token) {
  const name = String(token.name || '').toLowerCase();
  const agents = (S.agentScan && S.agentScan.agents) || [];
  let best = null;
  for (const a of agents) if (name.includes(a.name.toLowerCase()) && (!best || a.name.length > best.name.length)) best = a;
  return best;
}
function agentTokensFor(agent) {
  return tokens().filter(t => { const owner = agentOwnerOf(t); return owner && owner.id === agent.id; });
}
function agentLiveTokens(agent) {
  return agentTokensFor(agent).filter(t => t.enabled !== false && !(t.expiresAt && Number(t.expiresAt) <= Date.now()));
}
function agentLastUse(agent) {
  const ev = auditEvents().find(e => e.actorKind === 'agent' && [e.actor, e.clientName].some(n => { const o = agentOwnerOf({ name: n }); return o && o.id === agent.id; }));
  return ev ? ev.date : null;
}

function agentLogoHTML(agent) {
  if (agent.icon && /^data:image\/png;base64,/.test(agent.icon)) return `<img class="ov-agent-logo" src="${esc(agent.icon)}" alt="" width="28" height="28">`;
  return `<span class="ov-agent-logo ov-agent-logo-cli" aria-hidden="true">${icon('terminal', 14)}</span>`;
}

function agentStatusHTML(agent, live) {
  if (live.length && agent.connected) return dtStatus('success', 'Connected');
  if (live.length) return dtStatus('warning', 'Token ready');
  if (agent.connected) return dtStatus('warning', 'Config found, no token');
  if (agent.installed) return dtStatus('neutral', 'No access');
  return dtStatus('neutral', 'Not installed');
}

function agentsPageHTML() {
  if (!S.agentScan) loadAgents();
  const scan = S.agentScan;
  const list = scan ? scan.agents.slice().sort((a, b) => (b.installed - a.installed) || a.name.localeCompare(b.name)) : [];
  const installed = list.filter(a => a.installed);
  const missing = list.filter(a => !a.installed);
  const matched = new Set();
  const row = agent => {
    const all = agentTokensFor(agent);
    all.forEach(t => matched.add(t.id));
    const live = agentLiveTokens(agent);
    const last = agentLastUse(agent);
    const access = live.length ? live.map(t => `<span data-component="tag" ${t.template === 'full' ? 'data-variant="danger"' : ''}>${esc(tokenTemplateMeta(t).label)}</span>`).join(' ') : '<span class="ov-faint">None</span>';
    const actions = live.length
      ? `${btn('Activity', { variant: 'ghost', size: 'small', action: 'agent-activity', data: { name: agent.name } })}${btn('Revoke', { variant: 'ghost-danger', size: 'small', action: 'agent-revoke', data: { id: agent.id } })}`
      : (agent.installed ? btn('Connect', { size: 'small', icon: 'plus', action: 'agent-connect', data: { id: agent.id } }) : '');
    return { cells: [
      `<span class="ov-inline" style="gap:10px">${agentLogoHTML(agent)}${dtTwoLine(esc(agent.name), esc(agent.kind === 'app' ? 'App' : agent.kind === 'cli' ? 'Command line' : 'Not found on this Mac'))}</span>`,
      agentStatusHTML(agent, live),
      access,
      esc(last ? rel(last) : 'Never'),
      `<span class="ov-inline" style="gap:6px;justify-content:flex-end">${actions}</span>`
    ] };
  };
  const cols = [{ label: 'Agent' }, { label: 'Status', min: '8rem' }, { label: 'Access' }, { label: 'Last access' }, { label: '', end: true }];
  const installedRows = installed.map(row);
  const others = tokens().filter(t => !list.some(a => agentTokensFor(a).some(x => x.id === t.id)));
  const otherRows = others.map(t => ({ cells: [
    dtTwoLine(esc(t.name), `<span class="ov-mono">${esc(t.prefix)}…</span>`),
    (t.enabled === false || (t.expiresAt && Number(t.expiresAt) <= Date.now())) ? dtStatus('danger', 'Inactive') : dtStatus('success', 'Active'),
    `<span data-component="tag">${esc(tokenTemplateMeta(t).label)}</span>`,
    esc(t.lastUsedAt ? rel(t.lastUsedAt) : 'Never'),
    btn('Revoke', { variant: 'ghost-danger', size: 'small', action: 'revoke-token', data: { id: t.id } })
  ] }));
  const running = S.snap.server && S.snap.server.running;
  const side = `<div class="ov-cpanel">
      <div class="ov-cpanel-row">
        <span class="ov-cpanel-icon" data-on="${!!running}">${icon('brain', 16)}</span>
        <div class="ov-cpanel-copy"><strong>How agents get in</strong><span>Only through a token you create. Without one, an agent gets nothing.</span></div>
      </div>
      <dl class="activity-facts ov-cpanel-facts">
        <div><dt>Found on this Mac</dt><dd>${installed.length}</dd></div>
        <div><dt>With access</dt><dd>${installed.filter(a => agentLiveTokens(a).length).length}</dd></div>
        <div><dt>Secret values</dt><dd>Never sent by default</dd></div>
        <div><dt>Risky actions</dt><dd>Need Touch ID or password</dd></div>
      </dl>
      <div class="ov-cpanel-foot">${detailBtn('Rules', { page: 'rules' }, { action: 'nav' })}${detailBtn('Activity', { page: 'activity' }, { action: 'nav' })}</div>
    </div>`;
  return `<div class="ov-page ov-page-console">
    ${consoleHeadHTML('Agents', 'AI apps and command-line agents on this Mac, and what each one can reach in your vault.', btn('Scan again', { icon: 'refresh', action: 'agents-rescan', kbd: '⌘R' }))}
    <div class="ov-csplit">
      <div class="ov-csplit-main ov-stack">
        ${scan ? dtHTML(cols, installedRows, { empty: { icon: 'brain', title: 'No AI agents found', text: 'OpenPassword looks for Claude, Codex, Cursor, VS Code, and others. Install one, then scan again.', action: btn('Scan again', { icon: 'refresh', action: 'agents-rescan' }) } }) : dtHTML(cols, [0, 1, 2, 3].map(i => ({ cells: [`<span class="ov-inline" style="gap:10px"><span class="ov-skel" data-loading style="width:28px;height:28px;border-radius:7px"></span>${skelHTML(90 + (i % 2) * 30)}</span>`, skelHTML(70), skelHTML(60), skelHTML(44), ''] })), {})}
        ${otherRows.length ? `<h2 class="ov-section-title" style="margin-top:8px">Other tokens</h2>${dtHTML(cols, otherRows, {})}` : ''}
        ${missing.length ? `<p class="ov-faint" style="font-size:12px;margin:4px 2px">Also supported: ${missing.map(a => esc(a.name)).join(', ')}.</p>` : ''}
      </div>
      <aside class="ov-csplit-side">${side}</aside>
    </div>
  </div>`;
}

/* Setup text for the token dialog, per agent. */
function agentSetupText(setup, secret) {
  const bridge = (S.agentScan && S.agentScan.bridgePath) || 'openpassword-mcp';
  const env = { OPENPASSWORD_TOKEN: secret };
  switch (setup) {
    case 'claudeCode':
      return `claude mcp add --scope user openpassword -e OPENPASSWORD_TOKEN=${secret} -- "${bridge}"`;
    case 'codex':
      return `[mcp_servers.openpassword]\ncommand = "${bridge}"\nenv = { OPENPASSWORD_TOKEN = "${secret}" }`;
    case 'openCode':
      return JSON.stringify({ mcp: { openpassword: { type: 'local', command: [bridge], environment: env } } }, null, 2);
    case 'vsCode':
      return JSON.stringify({ servers: { openpassword: { type: 'stdio', command: bridge, env } } }, null, 2);
    default:
      return JSON.stringify({ mcpServers: { openpassword: { command: bridge, env } } }, null, 2);
  }
}

onAction('agents-rescan', () => { S.agentScan = null; render(); loadAgents(true); });
onAction('agent-activity', () => { S.activityFilter = 'agents'; go('activity'); });
onAction('agent-connect', el => {
  const agent = (S.agentScan && S.agentScan.agents || []).find(a => a.id === el.dataset.id);
  if (!agent) return;
  S.tokenDraft = { name: agent.name, vaultIds: [], template: 'useOnly', expiresInHours: 720, allowWhileLocked: false, maxLeaseMinutes: 60, error: null, agentSetup: agent.setup, agentHint: agent.configHint, agentName: agent.name };
  S.modal = { type: 'tokenNew' };
  render();
});
onAction('agent-revoke', el => {
  const agent = (S.agentScan && S.agentScan.agents || []).find(a => a.id === el.dataset.id);
  if (!agent) return;
  const live = agentLiveTokens(agent);
  openConfirm({
    title: `Revoke ${agent.name}`,
    message: `${agent.name} loses access at once. ${live.length} token${live.length === 1 ? '' : 's'} will be revoked and open leases end. You can connect it again later.`,
    confirmLabel: 'Revoke access', danger: true,
    onConfirm: async () => {
      for (const t of live) { const res = await call('revokeToken', { id: t.id }); if (res && res.snapshot) S.snap = res.snapshot; }
      toast(`${agent.name} has no access now`, 'circle-check');
      render();
    }
  });
});
