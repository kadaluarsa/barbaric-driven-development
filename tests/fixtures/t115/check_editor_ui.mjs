#!/usr/bin/env node
/**
 * C3 interactive browser graph editor verification harness (t115 frozen oracle).
 *
 * Verifies canvas/public/{index.html,editor.js,review.js,evidence.js}:
 *  - static hygiene: index.html includes editor panel, reconciliation banner, undo/redo, node/edge controls,
 *    and /editor.js; zero remote URLs, zero inline scripts, zero innerHTML assignments in editor.js;
 *  - add node, rename node, keyboard arrow move (all 4 directions), pointer drag move, add labeled directed
 *    edge (direct/async/unspecified), delete edge, delete node (pruning incident edges);
 *  - undo and redo (button clicks and Ctrl+Z/Ctrl+Y) persist NEW higher canonical revisions via PUT /api/graph;
 *  - HTTP 409 conflict reloads server snapshot without corrupting undo stack;
 *  - network error shows #offline-banner, preserves draft inputs, and never claims saved;
 *  - reconciliation banner distinguishes human_proposed, unresolved_disagreement, and reconciled while never
 *    claiming BDD acceptance; hostile strings render as inert text with zero forbidden DOM tags;
 *  - t113 R10 (setView clears stale selectedNodeId) and t113 R5 (non-2xx /api/feedback fallback without aborting SSE).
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
assert.ok(html.includes('src="/editor.js"'), 'index.html missing /editor.js script');
assert.ok(!/\.innerHTML\s*=/.test(edJs), 'editor.js must never assign innerHTML');
assert.ok(!/https?:\/\//i.test(edJs), 'editor.js must not reference remote URLs');

const editorIds = [
  'editor-panel', 'reconciliation-banner', 'editor-status', 'btn-undo', 'btn-redo',
  'edit-node-title', 'edit-node-kind', 'edit-node-desc', 'btn-add-node', 'btn-save-node', 'btn-delete-node',
  'edit-edge-from', 'edit-edge-to', 'edit-edge-label', 'edit-edge-delivery', 'btn-add-edge',
  'edit-edge-select', 'btn-delete-edge',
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
      reconciliation: { status: 'agent_published', bdd_acceptance: false },
      title: 'Editor C3', spec_ref: 'docs/cascade/05b-t115-canvas-editor.md',
      source_tree_fingerprint: 't2:fp1',
      views: {
        before: {
          nodes: [
            { id: 'b1', title: 'Old View', kind: 'service', x: 40, y: 40, description: 'before only', source_refs: [], law_ids: [], ac_ids: [] },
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

function buildHarness({ feedbackStatus = 200 } = {}) {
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
  let nextPutMode = 'ok'; // 'ok' | 'conflict' | 'offline'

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
        serverState.context.graph_revision = revSeq;
        serverState.context.graph_hash = `h${revSeq}`;
        return mk(409, { error: 'stale base revision' });
      }
      assert.equal(body.author_role, 'human', 'browser editor must send author_role="human"');
      assert.equal(body.base_revision, serverState.graph.context.revision, 'must send current base_revision');
      assert.equal(body.base_document_hash, serverState.graph.document_hash, 'must send current base_document_hash');
      assert.ok(body.client_request_id, 'must send client_request_id');
      // Validate no dangling edges or duplicate IDs
      for (const vn of ['before', 'after']) {
        const v = body.graph.views[vn];
        const nids = new Set();
        for (const n of v.nodes) {
          assert.ok(!nids.has(n.id), `duplicate node id ${n.id}`);
          nids.add(n.id);
        }
        const eids = new Set();
        for (const e of v.edges) {
          assert.ok(!eids.has(e.id), `duplicate edge id ${e.id}`);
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
        reconciliation: rec,
      };
      serverState.context.graph_revision = revSeq;
      serverState.context.graph_hash = `h${revSeq}`;
      serverState.context.reconciliation = rec;
      serverState.evidence.freshness = 'stale';
      return mk(200, { revision: revSeq, document_hash: `h${revSeq}`, duplicate: false, reconciliation: rec, bdd_acceptance: false });
    }
    if (url === '/api/context') return mk(200, serverState.context);
    if (url === '/api/graph') return mk(200, serverState.graph);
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
    findSvgNode: (nid) => {
      let found = null;
      byId.get('graph-svg').walk((n) => { if (n.getAttribute('data-node-id') === nid) found = n; });
      return found;
    },
  };
}

const flush = () => new Promise((r) => setImmediate(r));

(async () => {
  const h = buildHarness();
  await h.doc.dispatchEvent({ type: 'DOMContentLoaded' });
  await flush();

  // Initial state: undo & redo disabled, agent_published banner
  assert.equal(h.byId.get('btn-undo').disabled, true, 'undo should start disabled');
  assert.equal(h.byId.get('btn-redo').disabled, true, 'redo should start disabled');

  // 1. Add node with hostile HTML in title (verifies XSS-inert rendering + human_proposed banner)
  h.byId.get('edit-node-title').value = 'Cache <script>alert(1)</script>';
  h.byId.get('edit-node-kind').value = 'store';
  h.byId.get('edit-node-desc').value = 'In-memory cache';
  await h.byId.get('btn-add-node').dispatchEvent({ type: 'click' });
  await flush();
  assert.equal(h.serverState.graph.context.revision, 2, 'add node must persist rev 2');
  assert.equal(h.serverState.graph.views.after.nodes.length, 3);
  const addedNode = h.serverState.graph.views.after.nodes[2];
  assert.equal(addedNode.title, 'Cache <script>alert(1)</script>');
  assert.equal(h.byId.get('btn-undo').disabled, false, 'undo enabled after edit');
  assert.ok(/proposed|reconciliation/i.test(h.byId.get('reconciliation-banner').textContent),
    `reconciliation banner missing human_proposed notice: ${h.byId.get('reconciliation-banner').textContent}`);
  assert.ok(!/\b(Accepted|Approved|Ready to merge)\b/i.test(h.byId.get('reconciliation-banner').textContent));

  // Verify no forbidden DOM elements injected
  const forbidden = new Set(['SCRIPT', 'IFRAME', 'OBJECT', 'EMBED', 'IMG']);
  h.doc.body.walk((n) => assert.ok(!forbidden.has(n.tagName), `forbidden tag: ${n.tagName}`));

  // 2. Select new node and rename it
  await h.findSvgNode(addedNode.id).dispatchEvent({ type: 'click' });
  assert.equal(h.byId.get('edit-node-title').value, addedNode.title);
  h.byId.get('edit-node-title').value = 'Redis Cache';
  h.byId.get('edit-node-desc').value = 'Updated cache';
  await h.byId.get('btn-save-node').dispatchEvent({ type: 'click' });
  await flush();
  assert.equal(h.serverState.graph.context.revision, 3);
  assert.equal(h.serverState.graph.views.after.nodes[2].title, 'Redis Cache');

  // 3. Keyboard arrow move in all 4 directions (+20, +20, -20, -20)
  const startX = h.serverState.graph.views.after.nodes[2].x;
  const startY = h.serverState.graph.views.after.nodes[2].y;
  await h.findSvgNode(addedNode.id).dispatchEvent({ type: 'keydown', key: 'ArrowRight' });
  await flush();
  assert.equal(h.serverState.graph.views.after.nodes[2].x, startX + 20);
  await h.findSvgNode(addedNode.id).dispatchEvent({ type: 'keydown', key: 'ArrowDown' });
  await flush();
  assert.equal(h.serverState.graph.views.after.nodes[2].y, startY + 20);
  await h.findSvgNode(addedNode.id).dispatchEvent({ type: 'keydown', key: 'ArrowLeft' });
  await flush();
  assert.equal(h.serverState.graph.views.after.nodes[2].x, startX);
  await h.findSvgNode(addedNode.id).dispatchEvent({ type: 'keydown', key: 'ArrowUp' });
  await flush();
  assert.equal(h.serverState.graph.views.after.nodes[2].y, startY);

  // 4. Pointer drag move (+40, +30)
  await h.findSvgNode(addedNode.id).dispatchEvent({ type: 'mousedown', clientX: 100, clientY: 100 });
  await h.doc.dispatchEvent({ type: 'mousemove', clientX: 140, clientY: 130 });
  await h.doc.dispatchEvent({ type: 'mouseup', clientX: 140, clientY: 130 });
  await flush();
  assert.equal(h.serverState.graph.views.after.nodes[2].x, startX + 40);
  assert.equal(h.serverState.graph.views.after.nodes[2].y, startY + 30);

  // 5. Add labeled directed edge (async) and delete it
  h.byId.get('edit-edge-from').value = 'n1';
  h.byId.get('edit-edge-to').value = addedNode.id;
  h.byId.get('edit-edge-label').value = 'publishes';
  h.byId.get('edit-edge-delivery').value = 'async';
  await h.byId.get('btn-add-edge').dispatchEvent({ type: 'click' });
  await flush();
  assert.equal(h.serverState.graph.views.after.edges.length, 2);
  const addedEdge = h.serverState.graph.views.after.edges[1];
  assert.equal(addedEdge.delivery, 'async');
  assert.equal(addedEdge.label, 'publishes');

  h.byId.get('edit-edge-select').value = addedEdge.id;
  await h.byId.get('btn-delete-edge').dispatchEvent({ type: 'click' });
  await flush();
  assert.equal(h.serverState.graph.views.after.edges.length, 1);

  // 6. Add another edge to addedNode, then delete addedNode (must prune incident edge automatically!)
  h.byId.get('edit-edge-from').value = 'n1';
  h.byId.get('edit-edge-to').value = addedNode.id;
  h.byId.get('edit-edge-label').value = 'reads';
  h.byId.get('edit-edge-delivery').value = 'unspecified';
  await h.byId.get('btn-add-edge').dispatchEvent({ type: 'click' });
  await flush();
  assert.equal(h.serverState.graph.views.after.edges.length, 2);

  await h.findSvgNode(addedNode.id).dispatchEvent({ type: 'click' });
  await h.byId.get('btn-delete-node').dispatchEvent({ type: 'click' });
  await flush();
  const revAfterDel = h.serverState.graph.context.revision;
  assert.equal(h.serverState.graph.views.after.nodes.length, 2, 'deleted node removed');
  assert.equal(h.serverState.graph.views.after.edges.length, 1, 'incident edge pruned');

  // 7. Undo & Redo via buttons AND keyboard shortcuts create NEW canonical revisions!
  await h.byId.get('btn-undo').dispatchEvent({ type: 'click' });
  await flush();
  assert.equal(h.serverState.graph.context.revision, revAfterDel + 1, 'undo must create a new higher revision');
  assert.equal(h.serverState.graph.views.after.nodes.length, 3, 'undo restored deleted node');
  assert.equal(h.serverState.graph.views.after.edges.length, 2, 'undo restored incident edge');
  assert.equal(h.byId.get('btn-redo').disabled, false, 'redo enabled after undo');

  await h.byId.get('btn-redo').dispatchEvent({ type: 'click' });
  await flush();
  assert.equal(h.serverState.graph.context.revision, revAfterDel + 2, 'redo must create a new higher revision');
  assert.equal(h.serverState.graph.views.after.nodes.length, 2, 'redo re-applied deletion');

  await h.doc.dispatchEvent({ type: 'keydown', key: 'z', ctrlKey: true });
  await flush();
  assert.equal(h.serverState.graph.context.revision, revAfterDel + 3, 'Ctrl+Z undo created new revision');
  assert.equal(h.serverState.graph.views.after.nodes.length, 3);

  await h.doc.dispatchEvent({ type: 'keydown', key: 'y', ctrlKey: true });
  await flush();
  assert.equal(h.serverState.graph.context.revision, revAfterDel + 4, 'Ctrl+Y redo created new revision');
  assert.equal(h.serverState.graph.views.after.nodes.length, 2);

  // 8. HTTP 409 conflict reloads server state without claiming save
  h.setNextPutMode('conflict');
  h.byId.get('edit-node-title').value = 'Conflict Node';
  await h.byId.get('btn-add-node').dispatchEvent({ type: 'click' });
  await flush();
  assert.ok(/409|conflict/i.test(h.byId.get('editor-status').textContent),
    `expected conflict message: ${h.byId.get('editor-status').textContent}`);

  // 9. Offline/network save failure reveals #offline-banner and preserves draft input
  h.setNextPutMode('offline');
  h.byId.get('edit-node-title').value = 'Offline Draft Node';
  await h.byId.get('btn-add-node').dispatchEvent({ type: 'click' });
  await flush();
  assert.equal(h.byId.get('offline-banner').hidden, false, 'offline banner must appear on save failure');
  assert.equal(h.byId.get('edit-node-title').value, 'Offline Draft Node', 'draft must be preserved');
  assert.ok(/offline|failed/i.test(h.byId.get('editor-status').textContent));

  // 10. Unresolved disagreement & reconciled banner states
  h.serverState.graph.reconciliation = { status: 'unresolved_disagreement', bdd_acceptance: false };
  await h.eventSources[0].emit('graph_updated', {});
  await flush();
  assert.ok(/disagreement/i.test(h.byId.get('reconciliation-banner').textContent));
  assert.ok(!/\b(Accepted|Approved|Ready to merge)\b/i.test(h.byId.get('reconciliation-banner').textContent));

  h.serverState.graph.reconciliation = { status: 'reconciled', bdd_acceptance: false };
  await h.eventSources[0].emit('graph_updated', {});
  await flush();
  assert.ok(/reconciled/i.test(h.byId.get('reconciliation-banner').textContent));
  assert.ok(!/\b(Accepted|Approved|Ready to merge)\b/i.test(h.byId.get('reconciliation-banner').textContent));

  // 11. t113 R10: setView() clears stale selectedNodeId when node is absent from target view
  await h.findSvgNode('n1').dispatchEvent({ type: 'click' });
  await h.byId.get('tab-before').dispatchEvent({ type: 'click' });
  assert.ok(/Select a node/i.test(h.byId.get('inspector-body').textContent),
    `setView must clear stale selection and show guidance: ${h.byId.get('inspector-body').textContent}`);
  const postsBefore = h.calls.filter((c) => c.method === 'POST' && c.url === '/api/feedback').length;
  h.byId.get('composer-input').value = 'should not post stale anchor';
  await h.byId.get('composer-form').dispatchEvent({ type: 'submit' });
  assert.equal(h.calls.filter((c) => c.method === 'POST' && c.url === '/api/feedback').length, postsBefore,
    'composer must not submit stale anchor after tab switch');

  // 12. t113 R5: non-2xx /api/feedback fallback does not abort SSE bootstrap; reconnect timer deduplicates
  const hErr = buildHarness({ feedbackStatus: 500 });
  await hErr.doc.dispatchEvent({ type: 'DOMContentLoaded' });
  await flush();
  assert.equal(hErr.eventSources.length, 1, 'SSE must still connect when /api/feedback returns 500');
  hErr.eventSources[0].onerror();
  hErr.eventSources[0].onerror();
  assert.equal(hErr.timers.length, 1, 'duplicate onerror must not stack reconnect timers');

  console.log('EDITOR UI CHECK PASS');
})().catch((err) => {
  console.error(err);
  process.exit(1);
});
