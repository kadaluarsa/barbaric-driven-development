#!/usr/bin/env node
/**
 * C1 hardening browser verification harness (t113 frozen oracle).
 *
 * Exercises every deferred browser finding from R3, R5, and R8 (and critic C7):
 *  - pre-graph 404 and corrupt 500 graph responses keep SSE bootstrap alive and render later graph_updated;
 *  - composer submit guard blocks BOTH !state.graph AND (state.graph loaded && !state.selectedNodeId);
 *  - reconnect timer catches transient fetch failures, reschedules retry, and clears #offline-banner on recovery;
 *  - #context-meta populates live repo/branch/hop/stage/slice/revision metadata (and null-guards when absent);
 *  - Before/After tabs update both .active class and aria-selected attributes;
 *  - checkpoint_error SSE event refreshes #drawer-alerts;
 *  - feedback_updated SSE event clears #stream-preview;
 *  - inspector checks exact (path, start_line, end_line) match first (distinguishing 1-5 vs 1-50),
 *    then matches truncated (>200-line), EOF-clamped, unbounded, and missing source_refs.
 */
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import vm from 'node:vm';

const publicDir = process.argv[2];
assert.ok(publicDir, 'usage: node check_ui_hardening.mjs <canvas/public dir>');

const js = fs.readFileSync(path.join(publicDir, 'review.js'), 'utf8');

const requiredIds = [
  'canvas-header', 'context-meta', 'canvas-stage', 'graph-svg', 'tab-before', 'tab-after',
  'btn-zoom-in', 'btn-zoom-out', 'btn-fit',
  'inspector', 'inspector-body', 'inspector-sources', 'inspector-laws', 'inspector-threads',
  'review-drawer', 'drawer-orphans', 'drawer-findings', 'drawer-alerts',
  'composer-form', 'composer-kind', 'composer-input', 'composer-send', 'composer-status', 'stream-preview',
  'review-action', 'canvas-footer', 'agent-status', 'offline-banner',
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
    this.disabled = false;
    this.hidden = false;
    this.dataset = {};
    this.style = {};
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
    const val = String(v);
    this.attrs.set(key, val);
    if (key === 'class') this.className = val;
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
    ev.preventDefault = ev.preventDefault || (() => { ev.defaultPrevented = true; });
    for (const fn of (this.listeners.get(ev.type) || [])) {
      await fn(ev);
    }
  }
  walk(fn) { fn(this); for (const c of this.children) c.walk(fn); }
}

function makeSample() {
  return {
    context: {
      schema_version: 1, repo_id: 'r1', repo_name: 'bdd-pack', branch: 'feature/canvas',
      hop: 'EXECUTE', stage: '05b', slice: 't113-canvas-hardening', head_sha: 'abc1234',
      source_tree_fingerprint: 't2:abcd', graph_revision: 3, graph_hash: 'gh3',
      feedback_revision: 1, feedback_hash: 'fh1', orphan_temp_files: [],
      disk_status: 'clean', evidence_freshness: 'current',
      capabilities: { mode: 'connected', connected: true, auto_delivery: true },
      laws: [{ id: 'D1', law: 'prompt budget' }],
      critique: [],
      source_refs: [
        { path: 'src/long.txt', start_line: 1, end_line: 200, excerpt: 'TRUNCATED_LINE_1', sha256: 'a', freshness: 'current', truncated: true },
        { path: 'src/short.py', start_line: 1, end_line: 2, excerpt: 'EOF_CLAMPED_LINE', sha256: 'b', freshness: 'current', truncated: false },
        { path: 'src/unbounded.py', start_line: 1, end_line: 4, excerpt: 'UNBOUNDED_EXCERPT', sha256: 'c', freshness: 'unverified', truncated: false },
        { path: 'src/gone.py', start_line: 1, end_line: 10, excerpt: '', sha256: '', freshness: 'missing', truncated: false },
        { path: 'src/multi.py', start_line: 1, end_line: 5, excerpt: 'MULTI_FIRST', sha256: 'd', freshness: 'current', truncated: false },
        { path: 'src/multi.py', start_line: 1, end_line: 50, excerpt: 'MULTI_EXACT_50', sha256: 'd', freshness: 'current', truncated: false },
        { path: 'src/multi.py', start_line: 20, end_line: 25, excerpt: 'MULTI_SECOND', sha256: 'd', freshness: 'current', truncated: false },
      ],
    },
    graph: {
      schema_version: 1, document_hash: 'gh3', context: { revision: 3, stage: '05b', slice: 't113-canvas-hardening' },
      title: 'Hardened Graph', spec_ref: 'docs/cascade/05b-t113-canvas-hardening.md', source_tree_fingerprint: 't2:abcd',
      views: {
        before: { nodes: [{ id: 'b1', title: 'Before Node', kind: 'service', x: 20, y: 20, description: 'b', source_refs: [], law_ids: [], ac_ids: [] }], edges: [] },
        after: {
          nodes: [{
            id: 'n1', title: 'After Node', kind: 'service', x: 100, y: 100, description: 'a',
            source_refs: [
              { path: 'src/long.txt', start_line: 1, end_line: 250 },
              { path: 'src/short.py', start_line: 1, end_line: 999 },
              { path: 'src/unbounded.py' },
              { path: 'src/gone.py', start_line: 1, end_line: 10 },
              { path: 'src/multi.py', start_line: 1, end_line: 5 },
              { path: 'src/multi.py', start_line: 1, end_line: 50 },
              { path: 'src/multi.py', start_line: 20, end_line: 25 },
            ],
            law_ids: ['D1'], ac_ids: ['AC2'],
          }],
          edges: [],
        },
      },
    },
    feedback: { schema_version: 1, revision: 1, document_hash: 'fh1', threads: [], acknowledgments: [] },
    agent: { mode: 'connected', connected: true, auto_delivery: true, host: 'codex', session_id: 's1', paused: false, busy: false, blocked_reason: null, pending_approvals: [] },
    delivery: { mode: 'connected', queued: 0, active_batch_id: null, deltas: [], checkpoint_errors: [] },
  };
}

function buildHarness(data, opts = {}) {
  const byId = new Map();
  const root = new FakeNode('body');
  for (const id of requiredIds) {
    const tag = id === 'graph-svg' ? 'svg' : id === 'composer-form' ? 'form' : id === 'composer-input' ? 'textarea' : 'div';
    const el = new FakeNode(tag, tag === 'svg' ? 'http://www.w3.org/2000/svg' : null);
    el.id = id;
    if (id === 'context-meta') el.textContent = 'Loading context…';
    if (id === 'tab-before') el.setAttribute('aria-selected', 'false');
    if (id === 'tab-after') { el.setAttribute('aria-selected', 'true'); el.classList.add('active'); }
    if (id === 'offline-banner') el.hidden = true;
    byId.set(id, el);
    root.appendChild(el);
  }

  const state = JSON.parse(JSON.stringify(data));
  const control = {
    graphStatus: opts.graphStatus ?? 200,
    graphErr: opts.graphErr ?? { error: 'no graph published' },
    failContextThrows: false,
  };
  const calls = [];
  const eventSources = [];
  const timers = [];

  class FakeEventSource {
    constructor(url) {
      this.url = url;
      this.listeners = new Map();
      this.closed = false;
      eventSources.push(this);
    }
    addEventListener(t, fn) {
      if (!this.listeners.has(t)) this.listeners.set(t, []);
      this.listeners.get(t).push(fn);
    }
    close() { this.closed = true; }
    async emit(type, obj) {
      const ev = { type, data: JSON.stringify(obj) };
      for (const fn of (this.listeners.get(type) || [])) await fn(ev);
    }
    async emitError() {
      if (typeof this.onerror === 'function') await this.onerror({ type: 'error' });
    }
  }

  const fetch = async (url, reqOpts = {}) => {
    const method = (reqOpts.method || 'GET').toUpperCase();
    calls.push({ url, method });
    const mkResp = (status, obj) => ({
      ok: status >= 200 && status < 300,
      status,
      json: async () => JSON.parse(JSON.stringify(obj)),
    });
    if (url === '/api/context') {
      if (control.failContextThrows) throw new Error('server unreachable');
      return mkResp(200, state.context);
    }
    if (url === '/api/graph') {
      if (control.graphStatus !== 200) return mkResp(control.graphStatus, control.graphErr);
      return mkResp(200, state.graph);
    }
    if (url.startsWith('/api/feedback')) return mkResp(200, state.feedback);
    if (url === '/api/agent') return mkResp(200, state.agent);
    if (url === '/api/delivery') return mkResp(200, state.delivery);
    return mkResp(404, { error: 'not found' });
  };

  const domListeners = [];
  const doc = {
    getElementById: (id) => byId.get(id) || null,
    createElement: (tag) => new FakeNode(tag),
    createElementNS: (ns, tag) => new FakeNode(tag, ns),
    addEventListener: (ev, fn) => { if (ev === 'DOMContentLoaded') domListeners.push(fn); },
    body: root,
  };
  let tid = 1;
  const sandbox = {
    window: null,
    document: doc,
    location: { origin: 'http://127.0.0.1:1234', pathname: '/', search: '', hash: '' },
    history: { replaceState() {} },
    fetch,
    EventSource: FakeEventSource,
    console,
    setTimeout: (fn, ms) => { const id = tid++; timers.push({ id, fn, ms, ran: false }); return id; },
    clearTimeout: () => {},
    URLSearchParams,
    crypto: { randomUUID: () => 'u-1' },
  };
  sandbox.window = sandbox;
  vm.runInNewContext(js, sandbox, { filename: 'review.js' });
  return { byId, state, control, calls, eventSources, timers, domListeners };
}

(async () => {
  // 1. Pre-graph 404 keeps SSE alive and recovers when graph_updated arrives
  const h404 = buildHarness(makeSample(), { graphStatus: 404, graphErr: { error: 'no graph published' } });
  for (const fn of h404.domListeners) await fn();
  await new Promise((r) => setImmediate(r));
  assert.equal(h404.eventSources.length, 1, '404 /api/graph must NOT abort SSE bootstrap');
  assert.ok(/no graph/i.test(h404.byId.get('inspector-body').textContent),
    `expected empty-state message in #inspector-body, got: ${h404.byId.get('inspector-body').textContent}`);

  // Submitting composer without graph must not crash or POST /api/feedback
  h404.byId.get('composer-input').value = 'Question before graph';
  await h404.byId.get('composer-form').dispatchEvent({ type: 'submit' });
  assert.ok(!h404.calls.some((c) => c.url === '/api/feedback' && c.method === 'POST'),
    'submit without graph must not POST /api/feedback');
  assert.ok(h404.byId.get('composer-status').textContent.length > 0, 'submit guard must explain why submit skipped');

  // Now graph becomes available and SSE delivers graph_updated
  h404.control.graphStatus = 200;
  await h404.eventSources[0].emit('graph_updated', { revision: 3, document_hash: 'gh3' });
  await new Promise((r) => setImmediate(r));
  const nodesAfter = [];
  h404.byId.get('graph-svg').walk((n) => { if (n.getAttribute('data-node-id')) nodesAfter.push(n); });
  assert.equal(nodesAfter.length, 1, 'graph_updated SSE must render newly published graph');

  // Graph is NOW loaded, but no node selected yet: submit MUST STILL be blocked (kills || -> && mutant!)
  h404.byId.get('composer-status').textContent = '';
  h404.byId.get('composer-input').value = 'Question with graph but no selected node';
  await h404.byId.get('composer-form').dispatchEvent({ type: 'submit' });
  assert.ok(!h404.calls.some((c) => c.url === '/api/feedback' && c.method === 'POST'),
    'submit with graph loaded but no selected node must not POST /api/feedback');
  assert.ok(h404.byId.get('composer-status').textContent.length > 0, 'unselected submit must set composer status');

  // 2. Corrupt 500 graph also keeps SSE alive and surfaces error text
  const h500 = buildHarness(makeSample(), { graphStatus: 500, graphErr: { error: 'corrupt JSON in graph.json' } });
  for (const fn of h500.domListeners) await fn();
  await new Promise((r) => setImmediate(r));
  assert.equal(h500.eventSources.length, 1, '500 /api/graph must NOT abort SSE bootstrap');
  const errVisible = h500.byId.get('inspector-body').textContent + ' ' + h500.byId.get('drawer-alerts').textContent;
  assert.ok(/corrupt/i.test(errVisible), `500 graph error must surface in UI, got: ${errVisible}`);

  // 3. #context-meta populated, Before/After tabs toggle .active and aria-selected
  const meta = h404.byId.get('context-meta').textContent;
  assert.ok(!meta.includes('Loading context'), `#context-meta still placeholder: ${meta}`);
  assert.ok(meta.includes('bdd-pack') && meta.includes('feature/canvas') && meta.includes('t113-canvas-hardening'),
    `#context-meta missing live fields: ${meta}`);

  await h404.byId.get('tab-before').dispatchEvent({ type: 'click' });
  assert.equal(h404.byId.get('tab-before').getAttribute('aria-selected'), 'true');
  assert.equal(h404.byId.get('tab-before').classList.contains('active'), true);
  assert.equal(h404.byId.get('tab-after').getAttribute('aria-selected'), 'false');
  assert.equal(h404.byId.get('tab-after').classList.contains('active'), false);

  await h404.byId.get('tab-after').dispatchEvent({ type: 'click' });
  assert.equal(h404.byId.get('tab-after').getAttribute('aria-selected'), 'true');
  assert.equal(h404.byId.get('tab-after').classList.contains('active'), true);
  assert.equal(h404.byId.get('tab-before').getAttribute('aria-selected'), 'false');
  assert.equal(h404.byId.get('tab-before').classList.contains('active'), false);

  // 4. Exact-first (1-5 vs 1-50), truncated, EOF-clamped, unbounded, missing, and multi-range source_refs all render
  const afterNodes = [];
  h404.byId.get('graph-svg').walk((n) => { if (n.getAttribute('data-node-id')) afterNodes.push(n); });
  await afterNodes[0].dispatchEvent({ type: 'click' });
  const srcText = h404.byId.get('inspector-sources').textContent;
  for (const needle of ['TRUNCATED_LINE_1', 'EOF_CLAMPED_LINE', 'UNBOUNDED_EXCERPT', '(missing)', 'MULTI_FIRST', 'MULTI_EXACT_50', 'MULTI_SECOND']) {
    assert.ok(srcText.includes(needle), `inspector-sources missing ${needle}; got: ${srcText}`);
  }

  // 5. checkpoint_error SSE refreshes #drawer-alerts; feedback_updated clears #stream-preview
  h404.state.delivery.checkpoint_errors.push({ batch_id: 'b_bad', error: 'malformed checkpoint base64', ts: 1 });
  await h404.eventSources[0].emit('checkpoint_error', { batch_id: 'b_bad', error: 'malformed checkpoint base64' });
  await new Promise((r) => setImmediate(r));
  assert.ok(h404.byId.get('drawer-alerts').textContent.includes('malformed checkpoint base64'),
    'checkpoint_error SSE must update #drawer-alerts');

  await h404.eventSources[0].emit('delivery_delta', { delta: 'live streaming token' });
  assert.ok(h404.byId.get('stream-preview').textContent.includes('live streaming token'));
  await h404.eventSources[0].emit('feedback_updated', { batch_id: 'b_1' });
  await new Promise((r) => setImmediate(r));
  assert.equal(h404.byId.get('stream-preview').textContent, '', 'feedback_updated must clear #stream-preview');

  // 6. Reconnect timer survives a failing attempt, reschedules, and clears #offline-banner on recovery
  h404.control.failContextThrows = true;
  await h404.eventSources[0].emitError();
  assert.equal(h404.byId.get('offline-banner').hidden, false, 'SSE error must show #offline-banner');
  assert.equal(h404.timers.length, 1, 'SSE error must schedule first reconnect timer');

  await h404.timers[0].fn();
  await new Promise((r) => setImmediate(r));
  assert.equal(h404.byId.get('offline-banner').hidden, false, 'failed reconnect must keep #offline-banner visible');
  assert.equal(h404.timers.length, 2, 'failed reconnect must catch error and schedule next retry timer');
  assert.equal(h404.eventSources.length, 1, 'failed reconnect must not open broken EventSource');

  h404.control.failContextThrows = false;
  await h404.timers[1].fn();
  await new Promise((r) => setImmediate(r));
  assert.equal(h404.byId.get('offline-banner').hidden, true, 'successful reconnect must clear #offline-banner');
  assert.equal(h404.eventSources.length, 2, 'successful reconnect must reopen EventSource');

  console.log('UI HARDENING CHECK PASS');
})().catch((err) => {
  console.error(err);
  process.exit(1);
});
