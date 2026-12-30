// Finds elements inside the extension's closed shadow root through CDP (pierce) and clicks them.
export async function shadowBoxes(page, cls, target) {
  const cdp = target ? await target.createCDPSession() : await page.createCDPSession();
  const { root } = await cdp.send('DOM.getDocument', { depth: -1, pierce: true });
  const out = [];
  const walk = n => {
    if (!n) return;
    const attrs = n.attributes || [];
    const ci = attrs.indexOf('class');
    if (ci >= 0 && attrs[ci + 1].split(' ').includes(cls)) out.push(n);
    (n.children || []).forEach(walk); (n.shadowRoots || []).forEach(walk); if (n.contentDocument) walk(n.contentDocument);
  };
  walk(root);
  const res = [];
  for (const n of out) {
    try {
      const { model } = await cdp.send('DOM.getBoxModel', { backendNodeId: n.backendNodeId });
      const q = model.content; const text = await textOf(cdp, n);
      res.push({ x: (q[0] + q[2]) / 2, y: (q[1] + q[5]) / 2, w: model.width, h: model.height, text });
    } catch (_) { /* hidden */ }
  }
  await cdp.detach();
  return res;
}
async function textOf(cdp, n) {
  const { object } = await cdp.send('DOM.resolveNode', { backendNodeId: n.backendNodeId });
  const { result } = await cdp.send('Runtime.callFunctionOn', { objectId: object.objectId, functionDeclaration: 'function(){return this.innerText||this.textContent||""}', returnByValue: true });
  return result.value;
}
export async function clickRow(page, sleep, text) {
  const rows = await shadowBoxes(page, 'row');
  const row = rows.find(r => r.text.includes(text));
  if (!row) return { ok: false, rows: rows.map(r => r.text) };
  await sleep(600); // menu rows ignore clicks in the first 400 ms
  await page.mouse.click(row.x, row.y);
  return { ok: true };
}
