#!/usr/bin/env node
/**
 * C1 browser client verification harness (t112 frozen oracle).
 *
 * Verifies canvas/public/{index.html,style.css,review.js} with zero external packages:
 *  - static HTML/CSS hygiene (no remote URLs/CDNs, no inline scripts, responsive breakpoints, required regions);
 *  - seeds mock DOM elements with static text parsed from index.html (including #review-action);
 *  - loads the exact canvas/public/review.js in a Node vm sandbox with mock DOM, history, fetch, EventSource, and queued timers;
 *  - asserts #launch=<secret> stripping via history.replaceState before POST /api/session;
 *  - asserts non-vacuous keyboard Enter node selection BEFORE running the post-render XSS/forbidden-tag/href DOM walk;
 *  - asserts SVG Before/After tab switching, zoom-in/zoom-out/fit viewBox updates, safe Markdown/SVG escaping;
 *  - asserts anchored composer submit, live delivery_delta streaming, preserved unsent draft on BOTH 409 and network offline,
 *    SSE error-reconnect snapshot reload, orphaned thread drawer, disconnected banner, and no "Accepted" BDD label.
 */
'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

const publicDir = process.argv[2];
assert.ok(publicDir, 'usage: node check_ui.mjs <canvas/public dir>');

const html = fs.readFileSync(path.join(publicDir, 'index.html'), 'utf8');
const css = fs.readFileSync(path.join(publicDir, 'style.css'), 'utf8');
const js = fs.readFileSync(path.join(publicDir, 'review.js'), 'utf8');

// 1. Static asset hygiene
assert.ok(!/https?:\/\//i.test(html), 'index.html must not reference remote URLs or CDNs');
assert.ok(!/<script(?![^>]*\bsrc=)[^>]*>/i.test(html), 'index.html must not contain inline scripts');
assert.ok(!/https?:\/\//i.test(css), 'style.css must not load remote fonts or assets');
assert.ok(/@media\s*\([^)]*(?:max-width|min-width)\s*:\s*\d+px/i.test(css), 'style.css must include responsive breakpoint rules');
assert.ok(!/\.innerHTML\s*=/.test(js), 'review.js must never assign innerHTML');

const requiredIds = [
  'canvas-header', 'canvas-stage', 'graph-svg', 'tab-before', 'tab-after',
  'btn-zoom-in', 'btn-zoom-out', 'btn-fit',
  'inspector', 'inspector-body', 'inspector-sources', 'inspector-laws', 'inspector-threads',
  'review-drawer', 'drawer-orphans', 'drawer-findings', 'drawer-alerts',
  'composer-form', 'composer-kind', 'composer-input', 'composer-send', 'composer-status', 'stream-preview',
  'review-action', 'canvas-footer', 'agent-status', 'offline-banner',
];
for (const id of requiredIds) {
  assert.ok(html.includes(`id="${id}"`), `index.html missing required region #${id}`);
}

// Extract static inner text of an element by id from index.html so static labels (e.g., #review-action) are checked
function extractStaticText(id) {
  const re = new RegExp(`id="${id}"[^>]*>([\\s\\S]*?)</[a-zA-Z0-9]+>`, 'i');
  const m = html.match(re);
  return m ? m[1].replace(/<[^>]+>/g, ' ').replace(/\s+/g, ' ').trim() : '';
}

const staticReviewAction = extractStaticText('review-action');
assert.ok(!/\b(Accepted|Approved|Safe|Ready to merge)\b/i.test(staticReviewAction),
  `static index.html #review-action must not claim BDD acceptance: ${staticReviewAction}`);

// 2. Minimal faithful DOM / Browser mock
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
    this.tabIndex = -1;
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
    if (key.toLowerCase().startsWith('on')) {
      throw new Error(`unsafe inline event attribute set: ${key}`);
    }
    this.attrs.set(key, val);
    if (key === 'class') this.className = val;
    if (key.startsWith('data-')) {
      const camel = key.slice(5).replace(/-([a-z])/g, (_, c) => c.toUpperCase());
      this.dataset[camel] = val;
    }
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
  focus() { this._focused = true; }
  walk(fn) { fn(this); for (const c of this.children) c.walk(fn); }
}

function buildHarness(initialData, { failSubmitStatus = 0, disconnected = false } = {}) {
  const byId = new Map();
  const root = new FakeNode('body');
  for (const id of requiredIds) {
    const tag = id === 'graph-svg' ? 'svg' : id === 'composer-form' ? 'form'
      : id === 'composer-input' ? 'textarea' : id === 'composer-kind' ? 'select'
      : id.startsWith('btn-') || id.startsWith('tab-') || id === 'composer-send' ? 'button' : 'div';
    const el = new FakeNode(tag, tag === 'svg' ? 'http://www.w3.org/2000/svg' : null);
    el.id = id;
    const staticTxt = extractStaticText(id);
    if (staticTxt && id === 'review-action') el.textContent = staticTxt;
    if (id === 'composer-kind') el.value = 'question';
    if (id === 'offline-banner') el.hidden = true;
    byId.set(id, el);
    root.appendChild(el);
  }

  const calls = [];
  const replaceStateCalls = [];
  const eventSources = [];
  const timers = [];

  const location = {
    origin: 'http://127.0.0.1:43210',
    pathname: '/',
    search: '',
    hash: '#launch=one-time-secret-xyz',
  };
  const history = {
    replaceState(st, title, url) {
      replaceStateCalls.push(url);
      location.hash = '';
    },
  };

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
    async emit(type, dataObj) {
      const ev = { type, data: JSON.stringify(dataObj) };
      for (const fn of (this.listeners.get(type) || [])) await fn(ev);
      if (type === 'message' && typeof this.onmessage === 'function') await this.onmessage(ev);
    }
    async emitError() {
      if (typeof this.onerror === 'function') await this.onerror({ type: 'error' });
      for (const fn of (this.listeners.get('error') || [])) await fn({ type: 'error' });
    }
  }

  const state = JSON.parse(JSON.stringify(initialData));
  const fetch = async (url, opts = {}) => {
    const method = (opts.method || 'GET').toUpperCase();
    const body = opts.body ? JSON.parse(opts.body) : null;
    calls.push({ url, method, body, hashAtCall: location.hash });
    const resp = (status, data) => ({
      ok: status >= 200 && status < 300,
      status,
      json: async () => JSON.parse(JSON.stringify(data)),
    });
    if (url === '/api/session' && method === 'POST') {
      assert.equal(body.launch_secret, 'one-time-secret-xyz', 'must bootstrap with launch secret from hash');
      return resp(200, { authenticated: true });
    }
    if (url === '/api/context') return resp(200, state.context);
    if (url === '/api/graph') return resp(200, state.graph);
    if (url.startsWith('/api/feedback') && method === 'GET') return resp(200, state.feedback);
    if (url === '/api/agent' && method === 'GET') {
      return resp(200, disconnected
        ? { mode: 'disconnected', connected: false, auto_delivery: false, host: null, session_id: null, paused: false, busy: false, pending_approvals: [] }
        : state.agent);
    }
    if (url === '/api/delivery') return resp(200, state.delivery);
    if (url === '/api/feedback' && method === 'POST') {
      if (failSubmitStatus === -1) throw new Error('network offline');
      if (failSubmitStatus) return resp(failSubmitStatus, { error: 'conflict: stale revision' });
      const tid = 'th_new_1';
      const mid = 'm_new_1';
      const msg = {
        id: mid, client_request_id: body.client_request_id, author_role: 'human',
        author_label: 'human', body: body.body, created_at: '2026-11-28T10:00:00Z',
        observed_graph_revision: body.observed_graph_revision,
        delivery_status: disconnected ? 'saved_disconnected' : 'queued',
      };
      state.feedback.revision += 1;
      state.feedback.document_hash = 'hash_fb_2';
      state.feedback.threads.push({
        id: tid, view: body.view, anchor_kind: body.anchor_kind, anchor_id: body.anchor_id,
        orphaned: false, state: 'open', created_context: state.context, messages: [msg],
      });
      return resp(201, {
        thread_id: tid, message_id: mid, revision: state.feedback.revision,
        document_hash: state.feedback.document_hash, delivery_status: msg.delivery_status,
        bdd_acceptance: false,
      });
    }
    return resp(404, { error: 'not found' });
  };

  const domListeners = [];
  const doc = {
    getElementById: (id) => byId.get(id) || null,
    createElement: (tag) => new FakeNode(tag),
    createElementNS: (ns, tag) => new FakeNode(tag, ns),
    createTextNode: (t) => { const n = new FakeNode(null); n._text = String(t); return n; },
    addEventListener: (ev, fn) => { if (ev === 'DOMContentLoaded') domListeners.push(fn); },
    querySelector: () => null,
    querySelectorAll: (sel) => {
      const out = [];
      root.walk((n) => {
        if (sel.startsWith('[data-node-id]') && n.getAttribute('data-node-id')) out.push(n);
      });
      return out;
    },
    body: root,
  };

  let nextTimerId = 1;
  const sandbox = {
    window: null,
    document: doc,
    location,
    history,
    fetch,
    EventSource: FakeEventSource,
    console,
    setTimeout: (fn, ms) => { const id = nextTimerId++; timers.push({ id, fn, ms, cleared: false }); return id; },
    clearTimeout: (id) => { const t = timers.find((x) => x.id === id); if (t) t.cleared = true; },
    URLSearchParams,
    crypto: { randomUUID: () => 'req-uuid-1234' },
  };
  sandbox.window = sandbox;
  vm.runInNewContext(js, sandbox, { filename: 'review.js' });
  return { sandbox, doc, byId, calls, replaceStateCalls, eventSources, timers, location, state, domListeners };
}

const sampleData = {
  context: {
    schema_version: 1, repo_id: 'repo123', repo_name: 'demo-repo', branch: 'feature/canvas',
    hop: 'GENERATE', stage: '05b', slice: 't112-canvas-review', head_sha: 'abc1234',
    source_tree_fingerprint: 't2:deadbeef', graph_revision: 2, graph_hash: 'hash_g_2',
    feedback_revision: 1, feedback_hash: 'hash_fb_1', orphan_temp_files: [],
    disk_status: 'dirty', evidence_freshness: 'stale',
    capabilities: { mode: 'connected', connected: true, auto_delivery: true },
    laws: [{ id: 'D1', law: 'prompt hook MUST NOT add >400 bytes' }],
    critique: [{ id: 'C1', severity: 'high', finding: 'Check origin validation', disposition: 'fixed in server.py' }],
    source_refs: [
      {
        path: 'canvas/server.py', start_line: 1, end_line: 5,
        excerpt: 'def serve():\n    return "127.0.0.1"', sha256: 'abc', freshness: 'current', truncated: false,
      },
      {
        path: 'canvas/server.py', start_line: 20, end_line: 25,
        excerpt: 'def check_origin():\n    return True', sha256: 'abc', freshness: 'current', truncated: false,
      },
    ],
  },
  graph: {
    schema_version: 1,
    document_hash: 'hash_g_2',
    context: { revision: 2, stage: '05b', slice: 't112-canvas-review' },
    title: 'Canvas C1 Architecture',
    spec_ref: 'docs/cascade/05b-t112-canvas-review.md',
    source_tree_fingerprint: 't2:deadbeef',
    views: {
      before: {
        nodes: [{ id: 'n_cli', title: 'Manual CLI', kind: 'service', x: 80, y: 100, description: 'Old flow', source_refs: [], law_ids: [], ac_ids: [] }],
        edges: [],
      },
      after: {
        nodes: [
          {
            id: 'n_srv', title: 'Canvas Server', kind: 'service', x: 120, y: 140,
            description: 'Hostile test: <script>alert(1)</script><img src=x onerror=alert(1)> [click](javascript:alert(1)) **safe**',
            source_refs: [
              { path: 'canvas/server.py', start_line: 1, end_line: 5, sha256: 'abc' },
              { path: 'canvas/server.py', start_line: 20, end_line: 25, sha256: 'abc' },
            ],
            law_ids: ['D1'], ac_ids: ['AC-01'],
          },
          {
            id: 'n_store', title: 'Canvas Store', kind: 'storage', x: 380, y: 140,
            description: 'Atomic store', source_refs: [], law_ids: [], ac_ids: ['AC-04'],
          },
        ],
        edges: [
          { id: 'e1', from: 'n_srv', to: 'n_store', label: '</text><script>alert(2)</script> writes', delivery: 'direct' },
        ],
      },
    },
  },
  feedback: {
    schema_version: 1,
    revision: 1,
    document_hash: 'hash_fb_1',
    acknowledgments: [],
    threads: [
      {
        id: 'th_orphan', view: 'after', anchor_kind: 'node', anchor_id: 'n_deleted',
        orphaned: true, state: 'open', created_context: {},
        messages: [{ id: 'm_old', author_role: 'human', author_label: 'human', body: 'Where did n_deleted go?', delivery_status: 'answered' }],
      },
    ],
  },
  agent: {
    mode: 'connected', connected: true, auto_delivery: true, host: 'codex',
    session_id: 'thr_1', paused: false, busy: false, blocked_reason: null, pending_approvals: [],
  },
  delivery: { mode: 'connected', queued: 0, active_batch_id: null, deltas: [], checkpoint_errors: [] },
};

(async () => {
  // Run A: Connected mode full interactive lifecycle
  const h = buildHarness(sampleData);
  for (const fn of h.domListeners) await fn();
  await new Promise((r) => setImmediate(r));

  // Verify launch secret stripped BEFORE POST /api/session
  assert.ok(h.replaceStateCalls.length >= 1, 'must strip #launch fragment with history.replaceState');
  assert.equal(h.location.hash, '', 'location.hash must be empty after bootstrap');
  const sessCall = h.calls.find((c) => c.url === '/api/session');
  assert.ok(sessCall, 'must call POST /api/session');
  assert.equal(sessCall.hashAtCall, '', '#launch secret must be stripped before POST /api/session');

  // Verify Before/After rendering and non-vacuous keyboard Enter selection
  const svg = h.byId.get('graph-svg');
  const nodeEls = [];
  svg.walk((n) => { if (n.getAttribute('data-node-id')) nodeEls.push(n); });
  assert.equal(nodeEls.length, 2, 'after view should render 2 SVG nodes');
  assert.ok(!h.byId.get('inspector-body').textContent.includes('Canvas Server'),
    'node must not be pre-selected before keyboard/click selection');

  await nodeEls[0].dispatchEvent({ type: 'keydown', key: 'Enter' });
  assert.ok(h.byId.get('inspector-body').textContent.includes('Canvas Server'), 'keyboard Enter must populate inspector');
  assert.ok(h.byId.get('inspector-sources').textContent.includes('canvas/server.py')
    && h.byId.get('inspector-sources').textContent.includes('check_origin'),
    'inspector must render multiple distinct source_ref excerpts for the same file');
  assert.ok(h.byId.get('inspector-laws').textContent.includes('D1'), 'inspector must display law id');

  // POST-SELECTION XSS/security walk: inspector AND SVG are now populated with hostile Markdown & edge label!
  const forbiddenTags = new Set(['SCRIPT', 'IFRAME', 'OBJECT', 'EMBED', 'IMG']);
  h.doc.body.walk((n) => {
    assert.ok(!forbiddenTags.has(n.tagName), `forbidden DOM tag rendered after selection: ${n.tagName}`);
    const href = n.getAttribute('href') || '';
    assert.ok(!/^\s*(javascript|data|file):/i.test(href), `unsafe link href rendered: ${href}`);
  });
  assert.ok(svg.textContent.includes('</text><script>alert(2)</script>'), 'hostile edge label must render as inert text');
  assert.ok(h.byId.get('inspector-body').textContent.includes('<script>alert(1)</script>'),
    'hostile markdown script payload must render as inert text');

  // Switch to Before tab and back to After
  await h.byId.get('tab-before').dispatchEvent({ type: 'click' });
  const beforeNodes = [];
  svg.walk((n) => { if (n.getAttribute('data-node-id')) beforeNodes.push(n); });
  assert.equal(beforeNodes.length, 1, 'before view should render 1 node');
  await h.byId.get('tab-after').dispatchEvent({ type: 'click' });
  const afterNodes = [];
  svg.walk((n) => { if (n.getAttribute('data-node-id')) afterNodes.push(n); });
  await afterNodes[0].dispatchEvent({ type: 'click' });

  // Verify zoom-in, zoom-out, and fit all update SVG viewBox
  const vb0 = svg.getAttribute('viewBox');
  await h.byId.get('btn-zoom-in').dispatchEvent({ type: 'click' });
  const vbIn = svg.getAttribute('viewBox');
  assert.notEqual(vbIn, vb0, 'zoom-in must change SVG viewBox');
  await h.byId.get('btn-zoom-out').dispatchEvent({ type: 'click' });
  const vbOut = svg.getAttribute('viewBox');
  assert.notEqual(vbOut, vbIn, 'zoom-out must change SVG viewBox');
  await h.byId.get('btn-fit').dispatchEvent({ type: 'click' });
  assert.equal(svg.getAttribute('viewBox'), vb0, 'fit must reset SVG viewBox');

  // Verify orphaned thread, critique findings, and non-acceptance review action
  assert.ok(h.byId.get('drawer-orphans').textContent.includes('Where did n_deleted go?'), 'orphan thread must stay visible in drawer');
  assert.ok(h.byId.get('drawer-findings').textContent.includes('C1'), 'critique findings must appear in drawer');
  const reviewText = h.byId.get('review-action').textContent;
  assert.ok(reviewText.trim().length > 0, '#review-action must display review guidance');
  assert.ok(!/\b(Accepted|Approved|Safe|Ready to merge)\b/i.test(reviewText), `review action must not claim BDD acceptance: ${reviewText}`);

  // Submit anchored question via composer
  h.byId.get('composer-input').value = 'Why does CanvasServer bind 127.0.0.1?';
  await h.byId.get('composer-form').dispatchEvent({ type: 'submit' });
  const postCall = h.calls.find((c) => c.url === '/api/feedback' && c.method === 'POST');
  assert.ok(postCall, 'composer submit must POST /api/feedback');
  assert.equal(postCall.body.anchor_id, 'n_srv', 'must anchor question to selected node');
  assert.equal(h.byId.get('composer-input').value, '', 'composer input clears after persisted submit');
  assert.ok(/queued/i.test(h.byId.get('composer-status').textContent), 'composer status should show Queued');

  // Emit live streaming delta over SSE and verify preview updates
  assert.equal(h.eventSources.length, 1, 'should open authenticated EventSource /api/events');
  await h.eventSources[0].emit('delivery_delta', { message_ids: ['m_new_1'], delta: 'Because loopback only.' });
  assert.ok(h.byId.get('stream-preview').textContent.includes('Because loopback only.'), 'stream preview must show incoming delta');

  // Emit SSE error -> offline banner shown and reconnect timer reloads full snapshot
  const callsBeforeErr = h.calls.length;
  await h.eventSources[0].emitError();
  assert.equal(h.byId.get('offline-banner').hidden, false, 'SSE error must surface offline banner');
  const pendingTimers = h.timers.filter((t) => !t.cleared);
  assert.ok(pendingTimers.length >= 1, 'SSE error must schedule reconnect timer');
  await pendingTimers[pendingTimers.length - 1].fn();
  await new Promise((r) => setImmediate(r));
  assert.ok(h.calls.slice(callsBeforeErr).some((c) => c.url === '/api/context'),
    'SSE reconnect must reload full snapshot (/api/context)');

  // Run B: 409 conflict preserves unsent draft text
  const h409 = buildHarness(sampleData, { failSubmitStatus: 409 });
  for (const fn of h409.domListeners) await fn();
  await new Promise((r) => setImmediate(r));
  const n409 = [];
  h409.byId.get('graph-svg').walk((n) => { if (n.getAttribute('data-node-id')) n409.push(n); });
  await n409[0].dispatchEvent({ type: 'click' });
  h409.byId.get('composer-input').value = 'Unsent draft must survive 409';
  await h409.byId.get('composer-form').dispatchEvent({ type: 'submit' });
  assert.equal(h409.byId.get('composer-input').value, 'Unsent draft must survive 409', '409 failure must preserve unsent draft text');

  // Run C: Network offline failure preserves unsent draft text and surfaces offline banner
  const hOff = buildHarness(sampleData, { failSubmitStatus: -1 });
  for (const fn of hOff.domListeners) await fn();
  await new Promise((r) => setImmediate(r));
  const nOff = [];
  hOff.byId.get('graph-svg').walk((n) => { if (n.getAttribute('data-node-id')) nOff.push(n); });
  await nOff[0].dispatchEvent({ type: 'click' });
  hOff.byId.get('composer-input').value = 'Unsent draft must survive offline';
  await hOff.byId.get('composer-form').dispatchEvent({ type: 'submit' });
  assert.equal(hOff.byId.get('composer-input').value, 'Unsent draft must survive offline', 'offline failure must preserve unsent draft');
  assert.equal(hOff.byId.get('offline-banner').hidden, false, 'offline failure must show offline banner');

  // Run D: Disconnected mode clearly labeled
  const hDisc = buildHarness(sampleData, { disconnected: true });
  for (const fn of hDisc.domListeners) await fn();
  await new Promise((r) => setImmediate(r));
  assert.ok(/disconnected|manual/i.test(hDisc.byId.get('agent-status').textContent), 'disconnected mode must be visibly labeled');

  console.log('UI CHECK PASS');
})().catch((err) => {
  console.error(err);
  process.exit(1);
});
