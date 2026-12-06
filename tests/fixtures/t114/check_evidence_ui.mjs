#!/usr/bin/env node
/**
 * C2 browser evidence panel verification harness (t114 frozen oracle).
 *
 * Verifies canvas/public/{index.html,evidence.js,review.js}:
 *  - static hygiene: index.html includes #inspector-evidence and /evidence.js, zero remote URLs, zero inline scripts;
 *  - evidence.js never assigns innerHTML and renders zero <button>/<form> execution controls;
 *  - separates Claim, Source Snapshot, and Observed BDD Checks & Freshness (pass/fail/incomplete/stale/unknown);
 *  - surfaces changed_during_collection warning and mirrored native check events labeled projection only;
 *  - never claims Accepted or Verified on a claim or evidence block;
 *  - refreshes via SSE evidence_updated using strictly GET requests (zero POST/PUT or execution triggers);
 *  - escapes hostile stdout/event text without inserting forbidden DOM tags.
 */
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import vm from 'node:vm';

const publicDir = process.argv[2];
assert.ok(publicDir, 'usage: node check_evidence_ui.mjs <canvas/public dir>');

const html = fs.readFileSync(path.join(publicDir, 'index.html'), 'utf8');
const evJs = fs.readFileSync(path.join(publicDir, 'evidence.js'), 'utf8');
const revJs = fs.readFileSync(path.join(publicDir, 'review.js'), 'utf8');

assert.ok(!/https?:\/\//i.test(html), 'index.html must not reference remote URLs');
assert.ok(!/<script(?![^>]*\bsrc=)[^>]*>/i.test(html), 'index.html must not contain inline scripts');
assert.ok(html.includes('id="inspector-evidence"'), 'index.html missing #inspector-evidence');
assert.ok(html.includes('src="/evidence.js"'), 'index.html missing /evidence.js script');
assert.ok(!/\.innerHTML\s*=/.test(evJs), 'evidence.js must never assign innerHTML');
assert.ok(!/https?:\/\//i.test(evJs), 'evidence.js must not reference remote URLs');

const requiredIds = [
  'canvas-header', 'context-meta', 'canvas-stage', 'graph-svg', 'tab-before', 'tab-after',
  'btn-zoom-in', 'btn-zoom-out', 'btn-fit',
  'inspector', 'inspector-body', 'inspector-sources', 'inspector-laws', 'inspector-threads', 'inspector-evidence',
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
    this.hidden = false;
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

const sample = {
  context: {
    schema_version: 1, repo_id: 'r1', repo_name: 'bdd-pack', branch: 'feature/canvas',
    hop: 'EXECUTE', stage: '05b', slice: 't114-canvas-evidence', head_sha: 'abc1234',
    source_tree_fingerprint: 't2:newtree', graph_revision: 2, graph_hash: 'gh2',
    feedback_revision: 0, feedback_hash: '', orphan_temp_files: [],
    disk_status: 'clean', evidence_freshness: 'stale',
    capabilities: { mode: 'connected', connected: true, auto_delivery: true },
    laws: [{ id: 'D1', law: 'prompt hook cap' }],
    critique: [],
    source_refs: [
      { path: 'canvas/evidence.py', start_line: 1, end_line: 20, excerpt: 'def collect(): pass', sha256: 'abc', freshness: 'current', truncated: false },
    ],
  },
  graph: {
    schema_version: 1, document_hash: 'gh2', context: { revision: 2, stage: '05b', slice: 't114-canvas-evidence' },
    title: 'Evidence C2', spec_ref: 'docs/cascade/05b-t114-canvas-evidence.md', source_tree_fingerprint: 't2:oldtree',
    views: {
      before: { nodes: [], edges: [] },
      after: {
        nodes: [{
          id: 'n_ev', title: 'Evidence Collector', kind: 'service', x: 100, y: 100,
          description: 'Collects scorecard receipts safely',
          source_refs: [{ path: 'canvas/evidence.py', start_line: 1, end_line: 20, sha256: 'abc' }],
          law_ids: ['D1'], ac_ids: ['AC-07', 'AC-08'],
        }],
        edges: [],
      },
    },
  },
  feedback: { schema_version: 1, revision: 0, document_hash: '', threads: [], acknowledgments: [] },
  agent: { mode: 'connected', connected: true, auto_delivery: true, host: 'codex', session_id: 's1', paused: false, busy: false, blocked_reason: null, pending_approvals: [] },
  delivery: { mode: 'connected', queued: 0, active_batch_id: null, deltas: [], checkpoint_errors: [] },
  evidence: {
    freshness: 'stale',
    receipt: { hop: 'EXECUTE', stage: '05b', fingerprint: 't2:oldtree' },
    source_tree_fingerprint: 't2:newtree',
    gate_evidence: { freshness: 'stale', receipt: { hop: 'EXECUTE', stage: '05b', fingerprint: 't2:oldtree' } },
    source_snapshot: {
      graph_fingerprint: 't2:oldtree',
      matches_current_tree: false,
      refs: [{ path: 'canvas/evidence.py', start_line: 1, end_line: 20, freshness: 'current', sha256: 'abc' }],
    },
    collections: [
      {
        id: 'ev_fail1', kind: 'scorecard', status: 'fail', exit_code: 1, freshness: 'stale',
        changed_during_collection: true, collector_version: '1',
        stdout: 'SCORECARD fail <script>alert(1)</script>', stderr: '', truncated: false,
      },
      {
        id: 'ev_inc2', kind: 'scorecard', status: 'incomplete', exit_code: 2, freshness: 'current',
        changed_during_collection: false, collector_version: '1',
        stdout: 'SCORECARD incomplete', stderr: '', truncated: false,
      },
      {
        id: 'ev_to3', kind: 'scorecard', status: 'timeout', exit_code: null, freshness: 'unknown',
        changed_during_collection: false, collector_version: '1',
        stdout: '', stderr: 'timed out', truncated: false,
      },
    ],
    mirrored_events: [
      {
        event_id: 'me_1', kind: 'loop', original_status: 'LOOP 6/6',
        freshness: 'stale', is_gate_verdict: false, batch_id: 'b1',
      },
    ],
  },
};

function buildHarness(data) {
  const byId = new Map();
  const root = new FakeNode('body');
  for (const id of requiredIds) {
    const tag = id === 'graph-svg' ? 'svg' : id === 'composer-form' ? 'form' : id === 'composer-input' ? 'textarea' : 'div';
    const el = new FakeNode(tag, tag === 'svg' ? 'http://www.w3.org/2000/svg' : null);
    el.id = id;
    if (id === 'offline-banner') el.hidden = true;
    byId.set(id, el);
    root.appendChild(el);
  }
  const state = JSON.parse(JSON.stringify(data));
  const calls = [];
  const eventSources = [];

  class FakeEventSource {
    constructor(url) { this.url = url; this.listeners = new Map(); eventSources.push(this); }
    addEventListener(t, fn) { if (!this.listeners.has(t)) this.listeners.set(t, []); this.listeners.get(t).push(fn); }
    close() {}
    async emit(type, obj) { for (const fn of (this.listeners.get(type) || [])) await fn({ type, data: JSON.stringify(obj) }); }
  }

  const fetch = async (url, opts = {}) => {
    const method = (opts.method || 'GET').toUpperCase();
    calls.push({ url, method });
    const ok = (obj) => ({ ok: true, status: 200, json: async () => JSON.parse(JSON.stringify(obj)) });
    if (url === '/api/context') return ok(state.context);
    if (url === '/api/graph') return ok(state.graph);
    if (url.startsWith('/api/feedback')) return ok(state.feedback);
    if (url === '/api/agent') return ok(state.agent);
    if (url === '/api/delivery') return ok(state.delivery);
    if (url === '/api/evidence') return ok(state.evidence);
    return { ok: false, status: 404, json: async () => ({ error: 'not found' }) };
  };

  const domListeners = [];
  const doc = {
    getElementById: (id) => byId.get(id) || null,
    createElement: (tag) => new FakeNode(tag),
    createElementNS: (ns, tag) => new FakeNode(tag, ns),
    addEventListener: (ev, fn) => { if (ev === 'DOMContentLoaded') domListeners.push(fn); },
    body: root,
  };
  const sandbox = {
    window: null, document: doc,
    location: { origin: 'http://127.0.0.1:1234', pathname: '/', search: '', hash: '' },
    history: { replaceState() {} }, fetch, EventSource: FakeEventSource, console,
    setTimeout: () => 1, clearTimeout: () => {}, URLSearchParams, crypto: { randomUUID: () => 'u1' },
  };
  sandbox.window = sandbox;
  vm.runInNewContext(evJs, sandbox, { filename: 'evidence.js' });
  vm.runInNewContext(revJs, sandbox, { filename: 'review.js' });
  return { byId, state, calls, eventSources, domListeners, doc };
}

(async () => {
  const h = buildHarness(sample);
  for (const fn of h.domListeners) await fn();
  await new Promise((r) => setImmediate(r));

  // Verify GET /api/evidence fetched on load and zero mutating calls made
  assert.ok(h.calls.some((c) => c.url === '/api/evidence' && c.method === 'GET'), 'must fetch GET /api/evidence');
  assert.ok(h.calls.every((c) => c.method === 'GET'), `unexpected non-GET calls on load: ${JSON.stringify(h.calls)}`);

  // Select node so Claim section populates alongside Source Snapshot and Observed Checks
  const nodes = [];
  h.byId.get('graph-svg').walk((n) => { if (n.getAttribute('data-node-id')) nodes.push(n); });
  await nodes[0].dispatchEvent({ type: 'click' });

  const evEl = h.byId.get('inspector-evidence');
  const txt = evEl.textContent;
  assert.ok(/Claim/i.test(txt) && txt.includes('Evidence Collector') && txt.includes('AC-07'), `Claim section missing: ${txt}`);
  assert.ok(/Source Snapshot/i.test(txt) && txt.includes('t2:oldtree') && txt.includes('canvas/evidence.py'), `Source Snapshot missing: ${txt}`);
  assert.ok(/Observed/i.test(txt) && txt.includes('fail') && txt.includes('incomplete') && txt.includes('timeout'), `Observed statuses missing: ${txt}`);
  assert.ok(txt.includes('stale') && txt.includes('current') && txt.includes('unknown'), `Freshness badges missing: ${txt}`);
  assert.ok(/changed during collection/i.test(txt), `Mid-collection edit warning missing: ${txt}`);
  assert.ok(txt.includes('LOOP 6/6') && /projection/i.test(txt), `Mirrored native event missing: ${txt}`);
  assert.ok(!/\b(Accepted|Approved|Ready to merge)\b/i.test(txt), `Evidence panel must not claim BDD acceptance: ${txt}`);

  // No forbidden tags or execution buttons inside #inspector-evidence
  const forbidden = new Set(['SCRIPT', 'IFRAME', 'OBJECT', 'EMBED', 'IMG', 'BUTTON', 'FORM', 'INPUT']);
  evEl.walk((n) => {
    assert.ok(!forbidden.has(n.tagName), `forbidden element in #inspector-evidence: ${n.tagName}`);
  });
  assert.ok(txt.includes('<script>alert(1)</script>'), 'hostile stdout must render as inert text');

  // SSE evidence_updated refreshes evidence panel using GET only
  const beforeCalls = h.calls.length;
  h.state.evidence.mirrored_events.push({
    event_id: 'me_2', kind: 'dsharp', original_status: 'DSHARP 1/1', freshness: 'current', is_gate_verdict: false, batch_id: 'b2',
  });
  await h.eventSources[0].emit('evidence_updated', { count: 1, batch_id: 'b2' });
  await new Promise((r) => setImmediate(r));
  const afterCalls = h.calls.slice(beforeCalls);
  assert.ok(afterCalls.some((c) => c.url === '/api/evidence' && c.method === 'GET'), 'evidence_updated must reload /api/evidence');
  assert.ok(afterCalls.every((c) => c.method === 'GET'), 'evidence_updated must never execute mutating calls');
  assert.ok(h.byId.get('inspector-evidence').textContent.includes('DSHARP 1/1'), 'evidence_updated must render new mirrored event');

  // Also test empty evidence state (no collections, no mirrored events, no graph selected) cleanly without throwing
  const emptySample = JSON.parse(JSON.stringify(sample));
  emptySample.evidence.collections = [];
  emptySample.evidence.mirrored_events = [];
  emptySample.evidence.source_snapshot.refs = [];
  emptySample.evidence.gate_evidence.receipt = null;
  emptySample.evidence.gate_evidence.freshness = 'unknown';
  const hEmpty = buildHarness(emptySample);
  for (const fn of hEmpty.domListeners) await fn();
  await new Promise((r) => setImmediate(r));
  const emptyTxt = hEmpty.byId.get('inspector-evidence').textContent;
  assert.ok(/No collected|none/i.test(emptyTxt) && /unknown/i.test(emptyTxt), `empty state unclear: ${emptyTxt}`);

  console.log('EVIDENCE UI CHECK PASS');
})().catch((err) => {
  console.error(err);
  process.exit(1);
});
