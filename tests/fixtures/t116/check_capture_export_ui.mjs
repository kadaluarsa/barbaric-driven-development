#!/usr/bin/env node
/**
 * C4 browser capture & export UI verification harness (t116 frozen oracle).
 *
 * Verifies:
 *  - static hygiene: index.html includes #export-panel, #export-status, #btn-export-json, #btn-export-md,
 *    #btn-export-svg, and deferred /export.js; zero remote URLs, zero inline scripts, zero innerHTML/eval in export.js;
 *  - CanvasExport.buildSvg(): 1440x900 reference viewport, fitted viewBox enclosing negative (-200,-100) AND far
 *    (5200,4800) coordinates with output clamped <=4096 px, slice/view/rev/freshness banner labels, scrubbing of
 *    Bearer tokens / cookies / launch secrets / local absolute paths BEFORE rendering, XML-escaped hostile text;
 *  - default browser <canvas> rasterizer uses CSP-safe data:image/svg+xml;charset=utf-8, (NEVER blob: URLs) and
 *    handles Image load error cleanly;
 *  - SSE capture_requested reloads once when local state lags server revision, then POSTs /api/captures/<id>/upload
 *    with exact rendered_revision, rendered_hash, png_base64;
 *  - mismatch / missing-graph / oversize-raster / raster-exception paths POST explicit failed_reason (never false-ready);
 *  - read-only browser export buttons (#btn-export-json, #btn-export-md, #btn-export-svg) fetch GET /api/export?format=...
 *    respecting current view, trigger local Blob download, and handle non-2xx errors gracefully;
 *  - t115 initial R1 carryover: editor.js clears undoStack/redoStack when state.context changes (slice/branch/hop).
 */
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import vm from 'node:vm';

const publicDir = process.argv[2];
assert.ok(publicDir, 'usage: node check_capture_export_ui.mjs <canvas/public dir>');

const html = fs.readFileSync(path.join(publicDir, 'index.html'), 'utf8');
const expJs = fs.readFileSync(path.join(publicDir, 'export.js'), 'utf8');
const edJs = fs.readFileSync(path.join(publicDir, 'editor.js'), 'utf8');
const evJs = fs.readFileSync(path.join(publicDir, 'evidence.js'), 'utf8');
const revJs = fs.readFileSync(path.join(publicDir, 'review.js'), 'utf8');

assert.ok(!/https?:\/\//i.test(html), 'index.html must not reference remote URLs');
assert.ok(!/<script(?![^>]*\bsrc=)[^>]*>/i.test(html), 'index.html must not contain inline scripts');
assert.ok(/<script[^>]*\bsrc="\/export\.js"[^>]*\bdefer\b[^>]*>/i.test(html), 'index.html missing deferred /export.js');
assert.ok(!/\.innerHTML\s*=/.test(expJs), 'export.js must never assign innerHTML');
assert.ok(!/https?:\/\//i.test(expJs), 'export.js must not reference remote URLs');
assert.ok(!/\beval\s*\(/.test(expJs), 'export.js must not use eval');

const exportIds = ['export-panel', 'export-status', 'btn-export-json', 'btn-export-md', 'btn-export-svg'];
for (const id of exportIds) {
  assert.ok(html.includes(`id="${id}"`), `index.html missing #${id}`);
}

const requiredIds = [
  'canvas-header', 'context-meta', 'canvas-stage', 'graph-svg', 'tab-before', 'tab-after',
  'btn-zoom-in', 'btn-zoom-out', 'btn-fit',
  'inspector', 'inspector-body', 'inspector-sources', 'inspector-laws', 'inspector-threads', 'inspector-evidence',
  'review-drawer', 'drawer-orphans', 'drawer-findings', 'drawer-alerts',
  'composer-form', 'composer-kind', 'composer-input', 'composer-send', 'composer-status', 'stream-preview',
  'review-action', 'canvas-footer', 'agent-status', 'offline-banner',
  'editor-panel', 'reconciliation-banner', 'editor-status', 'btn-undo', 'btn-redo',
  'edit-node-title', 'edit-node-kind', 'edit-node-desc', 'btn-add-node', 'btn-save-node', 'btn-delete-node',
  'edit-edge-from', 'edit-edge-to', 'edit-edge-label', 'edit-edge-delivery', 'btn-add-edge',
  'edit-edge-select', 'btn-save-edge', 'btn-delete-edge',
  ...exportIds,
];

class FakeNode {
  constructor(tag, ns = null) {
    this.tagName = tag ? String(tag).toUpperCase() : '#TEXT';
    this.ns = ns;
    this.attrs = new Map();
    this.children = [];
    this.parentNode = null;
    this.listeners = new Map();
    this._text = '';
    this.value = '';
    this.hidden = false;
    this.disabled = false;
    this.download = '';
    this.href = '';
    this.width = 0;
    this.height = 0;
    this.clicked = false;
    const self = this;
    this.classList = {
      _set: new Set(),
      add(...xs) { xs.forEach((x) => this._set.add(x)); self.attrs.set('class', [...this._set].join(' ')); },
      remove(...xs) { xs.forEach((x) => this._set.delete(x)); self.attrs.set('class', [...this._set].join(' ')); },
      toggle(x, force) {
        const on = force === undefined ? !this._set.has(x) : Boolean(force);
        if (on) this._set.add(x); else this._set.delete(x);
        self.attrs.set('class', [...this._set].join(' '));
      },
      contains(x) { return this._set.has(x); },
    };
  }
  get id() { return this.attrs.get('id') || ''; }
  set id(v) { this.attrs.set('id', String(v)); }
  get className() { return this.attrs.get('class') || ''; }
  set className(v) {
    this.attrs.set('class', String(v));
    this.classList._set = new Set(String(v).split(/\s+/).filter(Boolean));
  }
  get textContent() {
    if (this.tagName === '#TEXT') return this._text;
    return this.children.map((c) => c.textContent).join('');
  }
  set textContent(v) {
    if (this.tagName === '#TEXT') { this._text = String(v ?? ''); return; }
    this.children = [];
    if (v !== '' && v !== null && v !== undefined) {
      const t = new FakeNode(null);
      t._text = String(v);
      this.appendChild(t);
    }
  }
  setAttribute(k, v) {
    const key = String(k);
    if (key.toLowerCase().startsWith('on')) throw new Error(`unsafe inline attr: ${key}`);
    this.attrs.set(key, String(v));
    if (key === 'class') this.className = String(v);
  }
  getAttribute(k) { return this.attrs.has(k) ? this.attrs.get(k) : null; }
  appendChild(child) { child.parentNode = this; this.children.push(child); return child; }
  remove() {
    if (this.parentNode) {
      this.parentNode.children = this.parentNode.children.filter((c) => c !== this);
      this.parentNode = null;
    }
  }
  replaceChildren(...nodes) {
    this.children = [];
    for (const n of nodes) {
      if (typeof n === 'string') {
        const t = new FakeNode(null);
        t._text = n;
        this.appendChild(t);
      } else if (n) {
        this.appendChild(n);
      }
    }
  }
  addEventListener(type, fn) {
    if (!this.listeners.has(type)) this.listeners.set(type, []);
    this.listeners.get(type).push(fn);
  }
  async dispatch(type, ev = {}) {
    ev.target = ev.target || this;
    ev.preventDefault = ev.preventDefault || (() => {});
    for (const fn of this.listeners.get(type) || []) {
      await fn(ev);
    }
  }
  click() {
    this.clicked = true;
  }
}

function makeHarness() {
  const byId = new Map();
  const body = new FakeNode('body');
  for (const id of requiredIds) {
    const tag = id === 'graph-svg' ? 'svg' : (id.startsWith('btn-') || id.startsWith('tab-') ? 'button' : 'div');
    const node = new FakeNode(tag);
    node.id = id;
    if (id === 'offline-banner') node.hidden = true;
    if (id === 'btn-undo' || id === 'btn-redo') node.disabled = true;
    byId.set(id, node);
  }
  const docListeners = new Map();
  const downloads = [];
  const rasterLog = [];
  let blobUrlSeq = 0;
  let imageFailNext = false;
  const fakePngB64 = Buffer.from('\x89PNG\r\n\x1a\nFAKE_CANVAS', 'latin1').toString('base64');

  const doc = {
    body,
    getElementById: (id) => byId.get(id) || null,
    createElement: (tag) => {
      const lower = String(tag).toLowerCase();
      const n = new FakeNode(tag);
      if (lower === 'a') {
        n.click = () => {
          n.clicked = true;
          downloads.push({ href: n.href, download: n.download });
        };
      }
      if (lower === 'canvas') {
        n.getContext = () => ({
          fillStyle: '',
          fillRect() {},
          drawImage(img, x, y, w, h) {
            rasterLog.push({ imgSrc: img._src, w, h });
          },
        });
        n.toDataURL = () => `data:image/png;base64,${fakePngB64}`;
      }
      return n;
    },
    createElementNS: (ns, tag) => new FakeNode(tag, ns),
    addEventListener: (type, fn) => {
      if (!docListeners.has(type)) docListeners.set(type, []);
      docListeners.get(type).push(fn);
    },
    async dispatch(type, ev = {}) {
      ev.preventDefault = ev.preventDefault || (() => {});
      for (const fn of docListeners.get(type) || []) await fn(ev);
    },
  };

  class FakeImage {
    constructor() {
      this._src = '';
      this.onload = null;
      this.onerror = null;
    }
    set src(val) {
      this._src = String(val);
      if (imageFailNext) {
        imageFailNext = false;
        if (this.onerror) this.onerror(new Error('svg image decode failed'));
      } else if (this.onload) {
        this.onload();
      }
    }
    get src() { return this._src; }
  }

  let rev = 1;
  let hash = 'h_rev1_abcdef0123456789';
  const serverState = {
    context: {
      repo_id: 'repo_1', repo_name: 'demo', branch: 'feature/canvas', hop: 'EXECUTE', stage: '05b', slice: 's1',
      graph_revision: rev, graph_hash: hash, feedback_revision: 0, feedback_hash: '',
      source_refs: [], laws: [], critique: [], evidence: { freshness: 'current' },
    },
    graph: {
      schema_version: 1,
      title: 'Capture Test Bearer secretTok999 /Users/alice/repo <script>alert(1)</script>',
      spec_ref: 'docs/cascade/05b-s1.md',
      source_tree_fingerprint: 'fp1',
      context: { revision: rev }, document_hash: hash,
      reconciliation: { status: 'agent_published', bdd_acceptance: false },
      views: {
        before: {
          nodes: [{ id: 'b1', title: 'Legacy', kind: 'service', x: 60, y: 80, description: 'old', source_refs: [], law_ids: [], ac_ids: [] }],
          edges: [],
        },
        after: {
          nodes: [
            { id: 'n1', title: 'API bdd_canvas_session=cookie999 <script>x</script>', kind: 'service', x: 60, y: 120, description: 'api', source_refs: [], law_ids: [], ac_ids: [] },
            { id: 'n2', title: 'Store & Cache', kind: 'store', x: 340, y: 120, description: 'db', source_refs: [], law_ids: [], ac_ids: [] },
          ],
          edges: [{ id: 'e1', from: 'n1', to: 'n2', label: 'writes launch=sec888 /tmp/leak.txt <img onerror=1>', delivery: 'direct' }],
        },
      },
    },
    feedback: { schema_version: 1, revision: 0, document_hash: '', threads: [], acknowledgments: [] },
    agent: { connected: false, pending_approvals: [] },
    delivery: { checkpoint_errors: [] },
    evidence: { freshness: 'current', gate_evidence: { freshness: 'current', receipt: null }, source_snapshot: { refs: [] }, collections: [], mirrored_events: [] },
    exportFailStatus: 0,
  };

  const fetchCalls = [];
  let esInstance = null;
  class FakeEventSource {
    constructor(url) {
      this.url = url;
      this.listeners = new Map();
      esInstance = this;
    }
    addEventListener(type, fn) {
      if (!this.listeners.has(type)) this.listeners.set(type, []);
      this.listeners.get(type).push(fn);
    }
    async emit(type, payload) {
      const ev = { data: JSON.stringify(payload) };
      for (const fn of this.listeners.get(type) || []) await fn(ev);
    }
    close() {}
  }

  let reqSeq = 0;
  const ctx = {
    window: null,
    document: doc,
    Image: FakeImage,
    location: { hash: '', pathname: '/', search: '' },
    history: { replaceState() {} },
    EventSource: FakeEventSource,
    URLSearchParams,
    Blob: class FakeBlob {
      constructor(parts, opts = {}) { this.parts = parts; this.type = opts.type || ''; }
    },
    URL: {
      createObjectURL: () => `blob:local-${++blobUrlSeq}`,
      revokeObjectURL: () => {},
    },
    crypto: { randomUUID: () => `uuid-${++reqSeq}-0000` },
    setTimeout: () => 1,
    clearTimeout: () => {},
    fetch: async (url, opts = {}) => {
      const method = (opts.method || 'GET').toUpperCase();
      const body = opts.body ? JSON.parse(opts.body) : null;
      fetchCalls.push({ method, url, body });
      if (url === '/api/context') return { ok: true, status: 200, json: async () => serverState.context };
      if (url === '/api/graph' && method === 'GET') {
        if (!serverState.graph) return { ok: false, status: 404, json: async () => ({ error: 'no graph' }) };
        return { ok: true, status: 200, json: async () => serverState.graph };
      }
      if (url === '/api/graph' && method === 'PUT') {
        rev += 1;
        hash = `h_rev${rev}_fedcba9876543210`;
        serverState.graph = {
          ...body.graph,
          context: { revision: rev },
          document_hash: hash,
          reconciliation: { status: 'human_proposed', bdd_acceptance: false },
        };
        serverState.context.graph_revision = rev;
        serverState.context.graph_hash = hash;
        return { ok: true, status: 200, json: async () => ({ revision: rev, document_hash: hash }) };
      }
      if (url === '/api/feedback') return { ok: true, status: 200, json: async () => serverState.feedback };
      if (url === '/api/agent') return { ok: true, status: 200, json: async () => serverState.agent };
      if (url === '/api/delivery') return { ok: true, status: 200, json: async () => serverState.delivery };
      if (url === '/api/evidence') return { ok: true, status: 200, json: async () => serverState.evidence };
      if (url.startsWith('/api/export')) {
        if (serverState.exportFailStatus) {
          return { ok: false, status: serverState.exportFailStatus, text: async () => '{"error":"export error"}' };
        }
        return { ok: true, status: 200, text: async () => `EXPORT_BODY:${url}` };
      }
      if (url.startsWith('/api/captures/') && url.endsWith('/upload') && method === 'POST') {
        return { ok: true, status: 200, json: async () => ({ status: body.failed_reason ? 'failed' : 'ready' }) };
      }
      return { ok: false, status: 404, json: async () => ({ error: 'not found' }) };
    },
  };
  ctx.window = ctx;
  vm.createContext(ctx);
  vm.runInContext(evJs, ctx, { filename: 'evidence.js' });
  vm.runInContext(edJs, ctx, { filename: 'editor.js' });
  vm.runInContext(expJs, ctx, { filename: 'export.js' });
  vm.runInContext(revJs, ctx, { filename: 'review.js' });
  return {
    ctx, doc, byId, serverState, fetchCalls, downloads, rasterLog, fakePngB64,
    setImageFailNext: (v) => { imageFailNext = v; },
    getEs: () => esInstance,
  };
}

(async () => {
  const h = makeHarness();
  await h.doc.dispatch('DOMContentLoaded');
  assert.ok(h.ctx.window.CanvasExport, 'window.CanvasExport must be exposed');

  // 1. SVG snapshot builder: 1440x900 reference viewport, secret/path scrubbing, XML escaping, fitted viewBox
  const snap = h.ctx.window.CanvasExport.buildSvg(
    { context: h.serverState.context, graph: h.serverState.graph, evidence: h.serverState.evidence, view: 'after' },
    'after',
  );
  assert.equal(snap.width, 1440, 'normal diagram should use 1440 reference width');
  assert.equal(snap.height, 900, 'normal diagram should use 900 reference height');
  assert.ok(snap.svg.startsWith('<svg '), 'must return valid SVG root');
  for (const leaked of ['secretTok999', 'cookie999', 'sec888', '/Users/alice/repo', '/tmp/leak.txt', '<script']) {
    assert.ok(!snap.svg.includes(leaked), `buildSvg leaked ${leaked}`);
  }
  assert.ok(snap.svg.includes('&lt;script&gt;'), 'escaped script text should remain inert text');
  assert.ok(snap.svg.includes('s1') && snap.svg.includes('after') && snap.svg.includes('rev 1') && snap.svg.includes('current'),
    'SVG header must label slice, view, revision, and evidence freshness');

  // Fitted viewBox enclosing BOTH negative coordinates (-200, -100) AND far coordinates (5200, 4800), output <= 4096
  const wideGraph = JSON.parse(JSON.stringify(h.serverState.graph));
  wideGraph.views.after.nodes.push(
    { id: 'n_neg', title: 'Neg', kind: 'service', x: -200, y: -100, description: '', source_refs: [], law_ids: [], ac_ids: [] },
    { id: 'n_far', title: 'Far', kind: 'service', x: 5200, y: 4800, description: '', source_refs: [], law_ids: [], ac_ids: [] },
  );
  const wideSnap = h.ctx.window.CanvasExport.buildSvg(
    { context: h.serverState.context, graph: wideGraph, evidence: h.serverState.evidence, view: 'after' },
    'after',
  );
  assert.ok(wideSnap.width <= 4096 && wideSnap.height <= 4096, `dimensions must clamp <=4096, got ${wideSnap.width}x${wideSnap.height}`);
  const vbMatch = wideSnap.svg.match(/viewBox="(-?\d+(?:\.\d+)?) (-?\d+(?:\.\d+)?) (\d+(?:\.\d+)?) (\d+(?:\.\d+)?)"/);
  assert.ok(vbMatch, 'SVG must carry fitted viewBox');
  const [vbX, vbY, vbW, vbH] = vbMatch.slice(1).map(Number);
  assert.ok(vbX <= -200 && vbY <= -100, `viewBox (${vbX},${vbY}) must include negative node (-200,-100)`);
  assert.ok(vbX + vbW >= 5360 && vbY + vbH >= 4848, `viewBox right/bottom (${vbX + vbW},${vbY + vbH}) must enclose n_far`);

  // 2. Default browser <canvas> rasterizer uses CSP-safe data:image/svg+xml (NEVER blob:)
  const uploads = () => h.fetchCalls.filter((c) => c.url.startsWith('/api/captures/') && c.url.endsWith('/upload'));
  await h.getEs().emit('capture_requested', {
    capture_id: 'cap_0123456789abcdef', view: 'after', revision: 1,
    document_hash: h.serverState.graph.document_hash,
  });
  assert.equal(uploads().length, 1, 'SSE capture_requested must POST upload using default rasterizer');
  assert.equal(uploads()[0].url, '/api/captures/cap_0123456789abcdef/upload');
  assert.equal(uploads()[0].body.rendered_revision, 1);
  assert.equal(uploads()[0].body.rendered_hash, h.serverState.graph.document_hash);
  assert.equal(uploads()[0].body.png_base64, h.fakePngB64);
  assert.equal(h.rasterLog.length, 1);
  assert.ok(h.rasterLog[0].imgSrc.startsWith('data:image/svg+xml;charset=utf-8,'),
    `default rasterizer must use CSP-safe data: URI, got ${h.rasterLog[0].imgSrc.slice(0, 40)}`);

  // 3. Default rasterizer Image onerror path reports explicit failed_reason
  h.setImageFailNext(true);
  await h.getEs().emit('capture_requested', {
    capture_id: 'cap_0000000000000001', view: 'after', revision: 1,
    document_hash: h.serverState.graph.document_hash,
  });
  assert.equal(uploads().length, 2);
  assert.ok(uploads()[1].body.failed_reason, 'default rasterizer Image error must report failed_reason');

  // 4. Reload-once-on-lag: server advances to rev 2 before SSE reload; capture_requested reloads and succeeds
  h.serverState.graph = { ...h.serverState.graph, context: { revision: 2 }, document_hash: 'h_rev2_lag' };
  await h.getEs().emit('capture_requested', {
    capture_id: 'cap_0000000000000002', view: 'after', revision: 2,
    document_hash: 'h_rev2_lag',
  });
  assert.equal(uploads().length, 3);
  assert.equal(uploads()[2].body.rendered_revision, 2);
  assert.equal(uploads()[2].body.rendered_hash, 'h_rev2_lag');
  assert.equal(uploads()[2].body.png_base64, h.fakePngB64);

  // 5. True revision/hash mismatch after reload reports explicit failed_reason without uploading PNG
  await h.getEs().emit('capture_requested', {
    capture_id: 'cap_1111111111111111', view: 'after', revision: 99,
    document_hash: 'h_rev99',
  });
  assert.equal(uploads().length, 4);
  assert.ok(uploads()[3].body.failed_reason, 'revision mismatch must report failed_reason');
  assert.equal(uploads()[3].body.png_base64, undefined);

  // 6. Oversize raster (>4096 px) via setRasterizer reports explicit failed_reason
  h.ctx.window.CanvasExport.setRasterizer(async () => ({ pngBase64: h.fakePngB64, width: 5000, height: 900 }));
  await h.getEs().emit('capture_requested', {
    capture_id: 'cap_2222222222222222', view: 'after', revision: 2,
    document_hash: 'h_rev2_lag',
  });
  assert.equal(uploads().length, 5);
  assert.ok(uploads()[4].body.failed_reason.includes('4096'), 'oversize raster must report failed_reason');

  // 7. Rasterizer exception reports explicit failed_reason cleanly
  h.ctx.window.CanvasExport.setRasterizer(async () => { throw new Error('canvas blocked'); });
  await h.getEs().emit('capture_requested', {
    capture_id: 'cap_3333333333333333', view: 'after', revision: 2,
    document_hash: 'h_rev2_lag',
  });
  assert.equal(uploads().length, 6);
  assert.ok(uploads()[5].body.failed_reason.includes('canvas blocked'));
  assert.ok(h.byId.get('export-status').textContent.toLowerCase().includes('failed'));
  h.ctx.window.CanvasExport.setRasterizer(null);

  // 8. Browser export buttons call read-only GET /api/export respecting active view
  await h.byId.get('btn-export-json').dispatch('click');
  await h.byId.get('btn-export-md').dispatch('click');
  await h.byId.get('tab-before').dispatch('click');
  await h.byId.get('btn-export-svg').dispatch('click');
  const exportGets = h.fetchCalls.filter((c) => c.url.startsWith('/api/export'));
  assert.equal(exportGets.length, 3);
  assert.ok(exportGets.every((c) => c.method === 'GET'), 'exports must be read-only GET requests');
  assert.equal(exportGets[0].url, '/api/export?format=json&view=after');
  assert.equal(exportGets[1].url, '/api/export?format=md&view=after');
  assert.equal(exportGets[2].url, '/api/export?format=svg&view=before');
  assert.equal(h.downloads.length, 3, 'each export click must trigger local Blob download');
  assert.ok(h.downloads[0].download.endsWith('.json'));
  assert.ok(h.downloads[1].download.endsWith('.md'));
  assert.ok(h.downloads[2].download.endsWith('.svg'));

  // 9. Export failure (HTTP 500) sets error status without throwing
  h.serverState.exportFailStatus = 500;
  await h.byId.get('btn-export-json').dispatch('click');
  assert.ok(h.byId.get('export-status').textContent.includes('500'), 'export error must surface status code');
  h.serverState.exportFailStatus = 0;

  // 10. Missing graph during capture reports failed_reason cleanly
  const savedGraph = h.serverState.graph;
  h.serverState.graph = null;
  await h.getEs().emit('graph_updated', {});
  await h.getEs().emit('capture_requested', {
    capture_id: 'cap_4444444444444444', view: 'after', revision: 2, document_hash: 'h_rev2_lag',
  });
  assert.equal(uploads().length, 7);
  assert.ok(uploads()[6].body.failed_reason);
  h.serverState.graph = savedGraph;
  await h.getEs().emit('graph_updated', {});

  // 11. t115 initial R1 carryover: editor.js clears undoStack/redoStack when state.context changes
  await h.byId.get('tab-after').dispatch('click');
  h.byId.get('edit-node-title').value = 'New Component';
  h.byId.get('edit-node-kind').value = 'service';
  h.byId.get('edit-node-desc').value = 'desc';
  await h.byId.get('btn-add-node').dispatch('click');
  assert.equal(h.byId.get('btn-undo').disabled, false, 'undo must be enabled after edit');
  h.serverState.context = { ...h.serverState.context, slice: 's2' };
  await h.getEs().emit('graph_updated', {});
  assert.equal(h.byId.get('btn-undo').disabled, true, 'undoStack must clear when slice/context changes');
  assert.equal(h.byId.get('btn-redo').disabled, true, 'redoStack must clear when slice/context changes');

  console.log('UI_CAPTURE_EXPORT_PASS');
})();
