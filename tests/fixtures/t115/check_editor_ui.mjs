#!/usr/bin/env node
/**
 * C3 interactive browser graph editor verification harness (t115 frozen oracle).
 *
 * Enforces strict CanvasStore contracts on mock PUT /api/graph (GRAPH_KEYS/NODE_KEYS/EDGE_KEYS,
 * expected_context, finite coordinates, unique client_request_id, 403 on human reconcile=true) and verifies:
 *  - static hygiene: index.html includes editor controls & <script src="/editor.js" defer>, zero remote URLs,
 *    zero inline scripts, zero innerHTML assignments in editor.js;
 *  - add/rename/move (4 arrow keys + pointer drag + zero-delta no-op) / edge add/delete / node delete pruning
 *    BOTH incoming & outgoing incident edges in BOTH before & after views;
 *  - undo/redo (buttons, Ctrl+Z, Meta+Z, Ctrl+Y, Ctrl+Shift+Z, ignored when target is INPUT/TEXTAREA) persist
 *    NEW higher canonical revisions and clear redoStack on new forward edits;
 *  - HTTP 409 reloads server snapshot while preserving undoStack; offline failure sets #offline-banner and keeps draft;
 *  - reconciliation banners (human_proposed, unresolved_disagreement, reconciled) with hostile HTML inertness;
 *  - graphStatus 404/500 pre-graph resilience with editor.js loaded;
 *  - t113 R10 (setView retains shared node ID, clears absent node ID, loadSnapshot clears deleted selection) &
 *    t113 R5 (non-2xx /api/feedback fallback, SSE reload rejection catch, reconnect timer deduplication).
 */
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import vm from 'node:vm';

const publicDir = process.argv[2];
assert.ok(publicDir, 'usage: node check_editor_ui.mjs <canvas/public dir>');

const html = fs.readFileSync(path.join(publicDir, 'index.html'), 'utf8');
const edJs = fs.readFileSync(path.join(publicDir, 'editor.js'), 'utf8');
const evJs = fs.readFileSync(path.join(publicDir, 'evidence.js'), 'utf8');
const revJs = fs.readFileSync(path.join(publicDir, 'review.js'), 'utf8');

assert.ok(!/https?:\/\//i.test(html), 'index.html must not reference remote URLs');
assert.ok(!/<script(?![^>]*\bsrc=)[^>]*>/i.test(html), 'index.html must not contain inline scripts');
assert.ok(/<script[^>]*\bsrc="\/editor\.js"[^>]*\bdefer\b[^>]*>/i.test(html), 'index.html missing deferred /editor.js script');
assert.ok(!/\.innerHTML\s*=/.test(edJs), 'editor.js must never assign innerHTML');
assert.ok(!/https?:\/\//i.test(edJs), 'editor.js must not reference remote URLs');

const editorIds = [
  'editor-panel', 'reconciliation-banner', 'editor-status', 'btn-undo', 'btn-redo',
  'edit-node-title', 'edit-node-kind', 'edit-node-desc', 'btn-add-node', 'btn-save-node', 'btn-delete-node',
  'edit-edge-from', 'edit-edge-to', 'edit-edge-label', 'edit-edge-delivery', 'btn-add-edge',
  'edit-edge-select', 'btn-save-edge', 'btn-delete-edge',
];
for (const id of editorIds) {
  assert.ok(html.includes(`id="${id}"`), `index.html missing #${id}`);
}

const requiredIds = [
  'canvas-header', 'context-meta', 'canvas-stage', 'graph-svg', 'tab-before', 'tab-after',
  'btn-zoom-in', 'btn-zoom-out', 'btn-fit',
  'inspector', 'inspector-body', 'inspector-sources', 'inspector-laws', 'inspector-threads', 'inspector-evidence',
  'review-drawer', 'drawer-orphans', 'drawer-findings', 'drawer-alerts',
  'composer-form', 'composer-kind', 'composer-input', 'composer-send', 'composer-status', 'stream-preview',
  'review-action', 'canvas-footer', 'agent-status', 'offline-banner',
  ...editorIds,
];

const GRAPH_KEYS = ['schema_version', 'title', 'spec_ref', 'source_tree_fingerprint', 'views'].sort();
const NODE_KEYS = ['id', 'title', 'kind', 'x', 'y', 'description', 'source_refs', 'law_ids', 'ac_ids'].sort();
const EDGE_KEYS = ['id', 'from', 'to', 'label', 'delivery'].sort();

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
  async dispatchEvent(ev) {
    ev.target = ev.target || this;
    ev.currentTarget = this;
    ev.preventDefault = ev.preventDefault || (() => {});
    for (const fn of (this.listeners.get(ev.type) || [])) await fn(ev);
  }
  walk(fn) { fn(this); for (const c of this.children) c.walk(fn); }
}

function makeSample() {
  return {
    context: {
      schema_version: 1, repo_id: 'r1', repo_name: 'bdd-pack', branch: 'feature/canvas',
      hop: 'EXECUTE', stage: '05b', slice: 't115-canvas-editor', head_sha: 'abc1234',
      source_tree_fingerprint: 't2:fp1', graph_revision: 1, graph_hash: 'h1',
      feedback_revision: 0, feedback_hash: '', orphan_temp_files: [],
      disk_status: 'clean', evidence_freshness: 'stale',
      reconciliation: { status: 'agent_published', bdd_acceptance: false },
      capabilities: { mode: 'connected', connected: true, auto_delivery: true },
      laws: [{ id: 'D1', law: 'prompt hook cap' }],
      critique: [],
      source_refs: [],
    },
    graph: {
      schema_version: 1, document_hash: 'h1',
      context: { revision: 1, stage: '05b', slice: 't115-canvas-editor' },
      mutation_ids: [{ id: 'init', payload_hash: 'x', result: { revision: 1 } }],
      reconciliation: { status: 'agent_published', bdd_acceptance: false, summary: '' },
      title: 'Editor C3', spec_ref: 'docs/cascade/05b-t115-canvas-editor.md',
      source_tree_fingerprint: 't2:fp1',
      views: {
        before: {
          nodes: [
            { id: 'n1', title: 'API', kind: 'service', x: 60, y: 80, description: 'shared in both', source_refs: [], law_ids: ['D1'], ac_ids: [] },
            { id: 'b1', title: 'Old View', kind: 'service', x: 40, y: 200, description: 'before only', source_refs: [], law_ids: [], ac_ids: [] },
          ],
          edges: [],
        },
        after: {
          nodes: [
            { id: 'n1', title: 'API', kind: 'service', x: 60, y: 80, description: 'HTTP API', source_refs: [], law_ids: ['D1'], ac_ids: ['AC-09'] },
            { id: 'n2', title: 'Store', kind: 'store', x: 300, y: 80, description: 'Canonical store', source_refs: [], law_ids: [], ac_ids: [] },
          ],
          edges: [
            { id: 'e1', from: 'n1', to: 'n2', label: 'writes', delivery: 'direct' },
          ],
        },
      },
    },
    feedback: { schema_version: 1, revision: 0, document_hash: '', threads: [], acknowledgments: [] },
    agent: { mode: 'connected', connected: true, auto_delivery: true, host: 'codex', session_id: 's1', paused: false, busy: false, blocked_reason: null, pending_approvals: [] },
    delivery: { mode: 'connected', queued: 0, active_batch_id: null, deltas: [], checkpoint_errors: [] },
    evidence: {
      freshness: 'stale', receipt: null, source_tree_fingerprint: 't2:fp1',
      gate_evidence: { freshness: 'stale', receipt: null },
      source_snapshot: { graph_fingerprint: 't2:fp1', matches_current_tree: false, refs: [] },
      collections: [], mirrored_events: [],
    },
  };
}

function buildHarness({ feedbackStatus = 200, graphStatus = 200 } = {}) {
  const byId = new Map();
  const root = new FakeNode('body');
  for (const id of requiredIds) {
    const tag = id === 'graph-svg' ? 'svg'
      : id === 'composer-form' ? 'form'
      : id === 'composer-input' || id === 'edit-node-desc' ? 'textarea'
      : id.startsWith('btn-') || id.startsWith('tab-') || id === 'composer-send' ? 'button'
      : id === 'edit-node-title' || id === 'edit-node-kind' || id === 'edit-edge-label' ? 'input'
      : id.startsWith('edit-edge-') || id === 'composer-kind' ? 'select'
      : 'div';
    const el = new FakeNode(tag, tag === 'svg' ? 'http://www.w3.org/2000/svg' : null);
    el.id = id;
    if (id === 'offline-banner') el.hidden = true;
    if (id === 'edit-edge-delivery') el.value = 'direct';
    byId.set(id, el);
    root.appendChild(el);
  }
  const serverState = makeSample();
  const calls = [];
  const eventSources = [];
  const seenReqIds = new Set();
  let nextPutMode = 'ok'; // 'ok' | 'conflict' | 'offline'
  let failNextGet = false;

  class FakeEventSource {
    constructor(url) { this.url = url; this.listeners = new Map(); eventSources.push(this); }
    addEventListener(t, fn) { if (!this.listeners.has(t)) this.listeners.set(t, []); this.listeners.get(t).push(fn); }
    close() {}
    async emit(type, obj) { for (const fn of (this.listeners.get(type) || [])) await fn({ type, data: JSON.stringify(obj) }); }
  }

  let revSeq = 1;
  const fetch = async (url, opts = {}) => {
    const method = (opts.method || 'GET').toUpperCase();
    const body = opts.body ? JSON.parse(opts.body) : null;
    calls.push({ url, method, body });
    const mk = (st, obj) => ({ ok: st >= 200 && st < 300, status: st, json: async () => JSON.parse(JSON.stringify(obj)) });

    if (method === 'GET' && failNextGet) {
      failNextGet = false;
      throw new Error('transient sse reload error');
    }

    if (method === 'PUT' && url === '/api/graph') {
      if (nextPutMode === 'offline') {
        nextPutMode = 'ok';
        throw new Error('network down');
      }
      if (nextPutMode === 'conflict') {
        nextPutMode = 'ok';
        revSeq += 1;
        serverState.graph.context.revision = revSeq;
        serverState.graph.document_hash = `h${revSeq}`;
        serverState.graph.title = `Server Updated v${revSeq}`;
        serverState.context.graph_revision = revSeq;
        serverState.context.graph_hash = `h${revSeq}`;
        return mk(409, { error: 'stale base revision' });
      }
      if (body.reconcile === true) return mk(403, { error: 'human cannot reconcile' });
      assert.equal(body.author_role, 'human', 'browser editor must send author_role="human"');
      assert.equal(body.base_revision, serverState.graph.context.revision, 'must send current base_revision');
      assert.equal(body.base_document_hash, serverState.graph.document_hash, 'must send current base_document_hash');
      assert.ok(body.client_request_id && !seenReqIds.has(body.client_request_id), `unique client_request_id required: ${body.client_request_id}`);
      seenReqIds.add(body.client_request_id);
      for (const k of ['repo_id', 'branch', 'hop', 'stage', 'slice']) {
        assert.equal(body.expected_context?.[k], serverState.context[k], `expected_context.${k} mismatch`);
      }
      // Strict CanvasStore schema allowlists (C1!)
      assert.deepEqual(Object.keys(body.graph).sort(), GRAPH_KEYS, `strict GRAPH_KEYS violated: ${Object.keys(body.graph)}`);
      assert.equal(body.graph.schema_version, 1);
      for (const vn of ['before', 'after']) {
        const v = body.graph.views[vn];
        const nids = new Set();
        for (const n of v.nodes) {
          assert.deepEqual(Object.keys(n).sort(), NODE_KEYS, `strict NODE_KEYS violated: ${Object.keys(n)}`);
          assert.ok(n.id && !nids.has(n.id), `duplicate/empty node id ${n.id}`);
          assert.ok(Number.isFinite(n.x) && Number.isFinite(n.y), `non-finite coords on ${n.id}`);
          nids.add(n.id);
        }
        const eids = new Set();
        for (const e of v.edges) {
          assert.deepEqual(Object.keys(e).sort(), EDGE_KEYS, `strict EDGE_KEYS violated: ${Object.keys(e)}`);
          assert.ok(e.id && !eids.has(e.id), `duplicate/empty edge id ${e.id}`);
          eids.add(e.id);
          assert.ok(nids.has(e.from) && nids.has(e.to), `dangling edge ${e.id}`);
          assert.ok(['direct', 'async', 'unspecified'].includes(e.delivery), `invalid delivery ${e.delivery}`);
        }
      }
      revSeq += 1;
      const rec = {
        status: 'human_proposed', proposed_by: 'human', proposed_revision: revSeq,
        summary: body.edit_summary || '', spec_ref: body.graph.spec_ref, bdd_acceptance: false,
      };
      serverState.graph = {
        ...JSON.parse(JSON.stringify(body.graph)),
        document_hash: `h${revSeq}`,
        context: { revision: revSeq, stage: '05b', slice: 't115-canvas-editor' },
        mutation_ids: [{ id: body.client_request_id, payload_hash: 'p', result: { revision: revSeq } }],
        reconciliation: rec,
      };
      serverState.context.graph_revision = revSeq;
      serverState.context.graph_hash = `h${revSeq}`;
      serverState.context.reconciliation = rec;
      serverState.evidence.freshness = 'stale';
      return mk(200, { revision: revSeq, document_hash: `h${revSeq}`, duplicate: false, reconciliation: rec, bdd_acceptance: false });
    }
    if (url === '/api/context') return mk(200, serverState.context);
    if (url === '/api/graph') return graphStatus === 200 ? mk(200, serverState.graph) : mk(graphStatus, { error: 'no graph' });
    if (url.startsWith('/api/feedback')) {
      if (method === 'POST') return mk(201, { thread_id: 'th1', message_id: 'm1', revision: 1, delivery_status: 'queued' });
      return feedbackStatus === 200 ? mk(200, serverState.feedback) : mk(feedbackStatus, { error: 'corrupt feedback' });
    }
    if (url === '/api/agent') return mk(200, serverState.agent);
    if (url === '/api/delivery') return mk(200, serverState.delivery);
    if (url === '/api/evidence') return mk(200, serverState.evidence);
    return mk(404, { error: 'not found' });
  };

  const docListeners = new Map();
  const doc = {
    getElementById: (id) => byId.get(id) || null,
    createElement: (tag) => new FakeNode(tag),
    createElementNS: (ns, tag) => new FakeNode(tag, ns),
    addEventListener: (ev, fn) => {
      if (!docListeners.has(ev)) docListeners.set(ev, []);
      docListeners.get(ev).push(fn);
    },
    async dispatchEvent(ev) {
      ev.target = ev.target || root;
      ev.preventDefault = ev.preventDefault || (() => {});
      for (const fn of (docListeners.get(ev.type) || [])) await fn(ev);
    },
    body: root,
  };
  let reqCounter = 0;
  const timers = [];
  const sandbox = {
    window: null, document: doc,
    location: { origin: 'http://127.0.0.1:1234', pathname: '/', search: '', hash: '' },
    history: { replaceState() {} }, fetch, EventSource: FakeEventSource, console,
    setTimeout: (fn) => { timers.push(fn); return timers.length; },
    clearTimeout: () => {},
    URLSearchParams,
    crypto: { randomUUID: () => `req-${++reqCounter}` },
  };
  sandbox.window = sandbox;
  vm.runInNewContext(evJs, sandbox, { filename: 'evidence.js' });
  vm.runInNewContext(edJs, sandbox, { filename: 'editor.js' });
  vm.runInNewContext(revJs, sandbox, { filename: 'review.js' });
  return {
    byId, serverState, calls, eventSources, doc, timers,
    setNextPutMode: (m) => { nextPutMode = m; },
    setFailNextGet: (v) => { failNextGet = v; },
    putCount: () => calls.filter((c) => c.method === 'PUT' && c.url === '/api/graph').length,
    findSvgNode: (nid) => {
      let found = null;
      byId.get('graph-svg').walk((n) => { if (n.getAttribute('data-node-id') === nid) found = n; });
      return found;
    },
  };
}

const flush = () => new Promise((r) => setImmediate(r));
const forbidden = new Set(['SCRIPT', 'IFRAME', 'OBJECT', 'EMBED', 'IMG']);
const checkNoForbiddenTags = (doc) => doc.body.walk((n) => assert.ok(!forbidden.has(n.tagName), `forbidden tag: ${n.tagName}`));

(async () => {
  const h = buildHarness();
  await h.doc.dispatchEvent({ type: 'DOMContentLoaded' });
  await flush();

  assert.equal(h.byId.get('btn-undo').disabled, true, 'undo should start disabled');
  assert.equal(h.byId.get('btn-redo').disabled, true, 'redo should start disabled');

  // Empty-input & unselected guards send ZERO PUTs
  const puts0 = h.putCount();
  h.byId.get('edit-node-title').value = '   ';
  await h.byId.get('btn-add-node').dispatchEvent({ type: 'click' });
  await h.byId.get('btn-save-node').dispatchEvent({ type: 'click' });
  await h.byId.get('btn-delete-node').dispatchEvent({ type: 'click' });
  await h.byId.get('btn-add-edge').dispatchEvent({ type: 'click' });
  await h.byId.get('btn-delete-edge').dispatchEvent({ type: 'click' });
  await flush();
  assert.equal(h.putCount(), puts0, 'invalid/unselected clicks must not PUT');

  // 1. Add node in AFTER view with hostile HTML in title & desc
  h.byId.get('edit-node-title').value = 'Cache <script>alert(1)</script>';
  h.byId.get('edit-node-kind').value = 'store';
  h.byId.get('edit-node-desc').value = '<img src=x onerror=alert(1)>';
  await h.byId.get('btn-add-node').dispatchEvent({ type: 'click' });
  await flush();
  assert.equal(h.serverState.graph.context.revision, 2);
  assert.equal(h.serverState.graph.views.after.nodes.length, 3);
  const addedNode = h.serverState.graph.views.after.nodes[2];
  assert.equal(h.byId.get('btn-undo').disabled, false);
  assert.ok(/proposed|reconciliation/i.test(h.byId.get('reconciliation-banner').textContent));
  assert.ok(!/\b(Accepted|Approved|Ready to merge)\b/i.test(h.byId.get('reconciliation-banner').textContent));

  // 2. Select & rename node
  await h.findSvgNode(addedNode.id).dispatchEvent({ type: 'click' });
  assert.equal(h.byId.get('edit-node-title').value, addedNode.title);
  h.byId.get('edit-node-title').value = 'Redis Cache';
  h.byId.get('edit-node-desc').value = 'Updated cache';
  await h.byId.get('btn-save-node').dispatchEvent({ type: 'click' });
  await flush();
  assert.equal(h.serverState.graph.context.revision, 3);
  assert.equal(h.serverState.graph.views.after.nodes[2].title, 'Redis Cache');

  // 3. Keyboard arrow move in all 4 directions (verifies preventDefault() is called!)
  const startX = h.serverState.graph.views.after.nodes[2].x;
  const startY = h.serverState.graph.views.after.nodes[2].y;
  for (const [key, dx, dy] of [['ArrowRight', 20, 0], ['ArrowDown', 20, 20], ['ArrowLeft', 0, 20], ['ArrowUp', 0, 0]]) {
    let prevented = false;
    await h.findSvgNode(addedNode.id).dispatchEvent({ type: 'keydown', key, preventDefault: () => { prevented = true; } });
    await flush();
    assert.equal(prevented, true, `${key} must call preventDefault()`);
    assert.equal(h.serverState.graph.views.after.nodes[2].x, startX + dx, key);
    assert.equal(h.serverState.graph.views.after.nodes[2].y, startY + dy, key);
  }

  // 4. Zero-delta click sends NO PUT; real pointer drag (+40, +30) persists
  const putsPreZero = h.putCount();
  await h.findSvgNode(addedNode.id).dispatchEvent({ type: 'mousedown', clientX: 100, clientY: 100 });
  await h.doc.dispatchEvent({ type: 'mouseup', clientX: 100, clientY: 100 });
  await flush();
  assert.equal(h.putCount(), putsPreZero, 'zero-delta mousedown/mouseup must not PUT');

  await h.findSvgNode(addedNode.id).dispatchEvent({ type: 'mousedown', clientX: 100, clientY: 100 });
  await h.doc.dispatchEvent({ type: 'mousemove', clientX: 140, clientY: 130 });
  await h.doc.dispatchEvent({ type: 'mouseup', clientX: 140, clientY: 130 });
  await flush();
  assert.equal(h.serverState.graph.views.after.nodes[2].x, startX + 40);
  assert.equal(h.serverState.graph.views.after.nodes[2].y, startY + 30);

  // Verify <option> children are populated in #edit-edge-from, #edit-edge-to, #edit-edge-select (C8)
  assert.ok(h.byId.get('edit-edge-from').children.some((o) => o.tagName === 'OPTION' && o.value === addedNode.id),
    'edit-edge-from must populate <option> elements for real browsers');
  assert.ok(h.byId.get('edit-edge-to').children.some((o) => o.tagName === 'OPTION' && o.value === 'n1'),
    'edit-edge-to must populate <option> elements for real browsers');
  assert.ok(h.byId.get('edit-edge-select').children.some((o) => o.tagName === 'OPTION' && o.value === 'e1'),
    'edit-edge-select must populate <option> elements for real browsers');

  // Background SSE evidence_updated must NOT wipe user's in-progress node title draft (C8)
  h.byId.get('edit-node-title').value = 'Unsaved Draft Title';
  await h.eventSources[0].emit('evidence_updated', {});
  await flush();
  assert.equal(h.byId.get('edit-node-title').value, 'Unsaved Draft Title', 'background SSE must not clobber node draft');

  // 5. Add edge, EDIT edge in-place preserving stable edge ID (C4), delete edge, then delete node pruning BOTH incoming & outgoing!
  h.byId.get('edit-edge-from').value = 'n1';
  h.byId.get('edit-edge-to').value = addedNode.id;
  h.byId.get('edit-edge-label').value = 'publishes <script>x</script>';
  h.byId.get('edit-edge-delivery').value = 'async';
  await h.byId.get('btn-add-edge').dispatchEvent({ type: 'click' });
  await flush();
  assert.equal(h.serverState.graph.views.after.edges.length, 2);
  const edgeIn = h.serverState.graph.views.after.edges[1];
  assert.equal(edgeIn.delivery, 'async');

  // In-place rename/delivery update on edgeIn keeps exact edgeIn.id!
  h.byId.get('edit-edge-select').value = edgeIn.id;
  h.byId.get('edit-edge-label').value = 'renamed-edge';
  h.byId.get('edit-edge-delivery').value = 'direct';
  await h.byId.get('btn-save-edge').dispatchEvent({ type: 'click' });
  await flush();
  assert.equal(h.serverState.graph.views.after.edges.length, 2);
  assert.equal(h.serverState.graph.views.after.edges[1].id, edgeIn.id, 'in-place edge save must preserve stable edge ID');
  assert.equal(h.serverState.graph.views.after.edges[1].label, 'renamed-edge');
  assert.equal(h.serverState.graph.views.after.edges[1].delivery, 'direct');

  // Delete & re-add edges
  h.byId.get('edit-edge-select').value = edgeIn.id;
  await h.byId.get('btn-delete-edge').dispatchEvent({ type: 'click' });
  await flush();
  assert.equal(h.serverState.graph.views.after.edges.length, 1);

  h.byId.get('edit-edge-from').value = 'n1';
  h.byId.get('edit-edge-to').value = addedNode.id;
  h.byId.get('edit-edge-label').value = 'in-edge';
  h.byId.get('edit-edge-delivery').value = 'unspecified';
  await h.byId.get('btn-add-edge').dispatchEvent({ type: 'click' });
  await flush();
  h.byId.get('edit-edge-from').value = addedNode.id;
  h.byId.get('edit-edge-to').value = 'n2';
  h.byId.get('edit-edge-label').value = 'out-edge';
  h.byId.get('edit-edge-delivery').value = 'direct';
  await h.byId.get('btn-add-edge').dispatchEvent({ type: 'click' });
  await flush();
  assert.equal(h.serverState.graph.views.after.edges.length, 3);

  await h.findSvgNode(addedNode.id).dispatchEvent({ type: 'click' });
  await h.byId.get('btn-delete-node').dispatchEvent({ type: 'click' });
  await flush();
  const revAfterDel = h.serverState.graph.context.revision;
  assert.equal(h.serverState.graph.views.after.nodes.length, 2);
  assert.equal(h.serverState.graph.views.after.edges.length, 1, 'both incoming AND outgoing edges must be pruned');

  // 6. Undo/Redo via buttons, Ctrl+Z, Meta+Z, Ctrl+Y, Ctrl+Shift+Z, Meta+Shift+Z — AND verify shortcuts ignored in INPUT/TEXTAREA (C6)
  await h.byId.get('btn-undo').dispatchEvent({ type: 'click' });
  await flush();
  assert.equal(h.serverState.graph.context.revision, revAfterDel + 1);
  assert.equal(h.serverState.graph.views.after.nodes.length, 3);
  assert.equal(h.serverState.graph.views.after.edges.length, 3);
  assert.equal(h.byId.get('btn-redo').disabled, false);

  await h.byId.get('btn-redo').dispatchEvent({ type: 'click' });
  await flush();
  assert.equal(h.serverState.graph.context.revision, revAfterDel + 2);
  assert.equal(h.serverState.graph.views.after.nodes.length, 2);

  // Shortcut inside INPUT/TEXTAREA must be ignored!
  const putsPreInput = h.putCount();
  await h.doc.dispatchEvent({ type: 'keydown', key: 'z', ctrlKey: true, target: h.byId.get('edit-node-title') });
  await h.doc.dispatchEvent({ type: 'keydown', key: 'z', metaKey: true, target: h.byId.get('edit-node-desc') });
  await flush();
  assert.equal(h.putCount(), putsPreInput, 'undo shortcut must be ignored when typing in INPUT/TEXTAREA');

  await h.doc.dispatchEvent({ type: 'keydown', key: 'z', metaKey: true });
  await flush();
  assert.equal(h.serverState.graph.context.revision, revAfterDel + 3);
  assert.equal(h.serverState.graph.views.after.nodes.length, 3);

  await h.doc.dispatchEvent({ type: 'keydown', key: 'Z', ctrlKey: true, shiftKey: true });
  await flush();
  assert.equal(h.serverState.graph.context.revision, revAfterDel + 4);
  assert.equal(h.serverState.graph.views.after.nodes.length, 2);

  await h.doc.dispatchEvent({ type: 'keydown', key: 'z', ctrlKey: true });
  await flush();
  assert.equal(h.serverState.graph.context.revision, revAfterDel + 5);
  assert.equal(h.serverState.graph.views.after.nodes.length, 3);

  await h.doc.dispatchEvent({ type: 'keydown', key: 'y', ctrlKey: true });
  await flush();
  assert.equal(h.serverState.graph.context.revision, revAfterDel + 6);
  assert.equal(h.serverState.graph.views.after.nodes.length, 2);

  await h.doc.dispatchEvent({ type: 'keydown', key: 'z', ctrlKey: true });
  await flush();
  assert.equal(h.serverState.graph.context.revision, revAfterDel + 7);
  await h.doc.dispatchEvent({ type: 'keydown', key: 'z', metaKey: true, shiftKey: true });
  await flush();
  assert.equal(h.serverState.graph.context.revision, revAfterDel + 8);
  assert.equal(h.serverState.graph.views.after.nodes.length, 2);

  await h.doc.dispatchEvent({ type: 'keydown', key: 'z', ctrlKey: true });
  await flush();
  assert.equal(h.serverState.graph.context.revision, revAfterDel + 9);
  assert.equal(h.byId.get('btn-redo').disabled, false);

  // New forward edit while redoStack non-empty MUST clear redoStack (also test editing BEFORE view!)
  await h.byId.get('tab-before').dispatchEvent({ type: 'click' });
  h.byId.get('edit-node-title').value = 'Legacy Queue';
  h.byId.get('edit-node-kind').value = 'queue';
  h.byId.get('edit-node-desc').value = 'before view edit';
  await h.byId.get('btn-add-node').dispatchEvent({ type: 'click' });
  await flush();
  assert.equal(h.serverState.graph.views.before.nodes.length, 3, 'editing in BEFORE view must update views.before');
  assert.equal(h.byId.get('btn-redo').disabled, true, 'forward edit must clear redoStack');

  // 7. Non-vacuous HTTP 409 conflict test (C3 & C6): verifies GET /api/graph reload, updated #context-meta, preserved undoStack, AND subsequent PUT uses reloaded revision!
  const callsPre409 = h.calls.length;
  h.setNextPutMode('conflict');
  await h.byId.get('btn-undo').dispatchEvent({ type: 'click' });
  await flush();
  const after409Calls = h.calls.slice(callsPre409);
  assert.ok(/409|conflict/i.test(h.byId.get('editor-status').textContent));
  assert.ok(after409Calls.some((c) => c.method === 'GET' && c.url === '/api/graph'), '409 must actually GET /api/graph reload');
  const reloadedRev = h.serverState.graph.context.revision;
  assert.ok(h.byId.get('context-meta').textContent.includes(`rev ${reloadedRev}`),
    `#context-meta must reflect reloaded rev ${reloadedRev}: ${h.byId.get('context-meta').textContent}`);
  assert.equal(h.byId.get('btn-undo').disabled, false, '409 on undo must not drop undoStack');
  assert.equal(h.byId.get('btn-redo').disabled, true, '409 on undo must not push onto redoStack');
  // Next PUT immediately succeeds using reloadedRev + hash (proves client state actually reloaded!)
  await h.byId.get('btn-undo').dispatchEvent({ type: 'click' });
  await flush();
  assert.equal(h.serverState.graph.context.revision, reloadedRev + 1, 'subsequent undo must use reloaded base_revision/hash');

  // 8. Offline save failure reveals #offline-banner and preserves draft input
  h.setNextPutMode('offline');
  h.byId.get('edit-node-title').value = 'Offline Draft Node';
  await h.byId.get('btn-add-node').dispatchEvent({ type: 'click' });
  await flush();
  assert.equal(h.byId.get('offline-banner').hidden, false);
  assert.equal(h.byId.get('edit-node-title').value, 'Offline Draft Node');
  assert.ok(/offline|failed/i.test(h.byId.get('editor-status').textContent));

  // 9. Reconciliation banners (unresolved_disagreement & reconciled with hostile summary) + final forbidden-tag check
  h.serverState.graph.reconciliation = { status: 'unresolved_disagreement', summary: '<script>bad</script>', bdd_acceptance: false };
  await h.eventSources[0].emit('graph_updated', {});
  await flush();
  assert.ok(/disagreement/i.test(h.byId.get('reconciliation-banner').textContent));
  assert.ok(!/\b(Accepted|Approved|Ready to merge)\b/i.test(h.byId.get('reconciliation-banner').textContent));

  h.serverState.graph.reconciliation = { status: 'reconciled', summary: '<img src=x>', bdd_acceptance: false };
  await h.eventSources[0].emit('graph_updated', {});
  await flush();
  assert.ok(/reconciled/i.test(h.byId.get('reconciliation-banner').textContent));
  assert.ok(!/\b(Accepted|Approved|Ready to merge)\b/i.test(h.byId.get('reconciliation-banner').textContent));
  checkNoForbiddenTags(h.doc);

  // 10. t113 R10: setView RETAINS shared node ID ('n1'), CLEARS absent node ID ('n2'), and loadSnapshot clears deleted selection
  await h.byId.get('tab-after').dispatchEvent({ type: 'click' });
  await h.findSvgNode('n1').dispatchEvent({ type: 'click' });
  await h.byId.get('tab-before').dispatchEvent({ type: 'click' });
  assert.ok(h.byId.get('inspector-body').textContent.includes('API'), 'shared node ID n1 must remain selected across tab switch');

  await h.byId.get('tab-after').dispatchEvent({ type: 'click' });
  await h.findSvgNode('n2').dispatchEvent({ type: 'click' });
  await h.byId.get('tab-before').dispatchEvent({ type: 'click' });
  assert.ok(/Select a node/i.test(h.byId.get('inspector-body').textContent), 'absent node ID n2 must clear selection');
  const postsBefore = h.calls.filter((c) => c.method === 'POST' && c.url === '/api/feedback').length;
  h.byId.get('composer-input').value = 'should not post stale anchor';
  await h.byId.get('composer-form').dispatchEvent({ type: 'submit' });
  assert.equal(h.calls.filter((c) => c.method === 'POST' && c.url === '/api/feedback').length, postsBefore);

  // Selected node removed remotely -> SSE reload clears selection cleanly
  await h.findSvgNode('b1').dispatchEvent({ type: 'click' });
  h.serverState.graph.views.before.nodes = h.serverState.graph.views.before.nodes.filter((n) => n.id !== 'b1');
  await h.eventSources[0].emit('graph_updated', {});
  await flush();
  assert.ok(/Select a node/i.test(h.byId.get('inspector-body').textContent), 'remote deletion must clear stale selectedNodeId');

  // 11. SSE reload error is caught without unhandled rejection
  h.setFailNextGet(true);
  await h.eventSources[0].emit('graph_updated', {});
  await flush();

  // 12. Pre-graph 404 & 500 with editor.js loaded (C5 & C9!) + non-2xx /api/feedback fallback & timer dedup (t113 R5)
  for (const gs of [404, 500]) {
    const hPre = buildHarness({ graphStatus: gs });
    await hPre.doc.dispatchEvent({ type: 'DOMContentLoaded' });
    await flush();
    assert.equal(hPre.eventSources.length, 1, `SSE must connect when /api/graph is ${gs}`);
    assert.equal(hPre.byId.get('btn-undo').disabled, true);
    await hPre.byId.get('tab-before').dispatchEvent({ type: 'click' });
    await hPre.byId.get('btn-add-node').dispatchEvent({ type: 'click' });
    assert.equal(hPre.putCount(), 0, 'null graph click/tab-switch must not throw or PUT');
  }
  const hErr = buildHarness({ feedbackStatus: 500 });
  await hErr.doc.dispatchEvent({ type: 'DOMContentLoaded' });
  await flush();
  assert.equal(hErr.eventSources.length, 1);
  hErr.eventSources[0].onerror();
  hErr.eventSources[0].onerror();
  assert.equal(hErr.timers.length, 1, 'duplicate onerror must not stack reconnect timers');

  console.log('EDITOR UI CHECK PASS');
})().catch((err) => {
  console.error(err);
  process.exit(1);
});
