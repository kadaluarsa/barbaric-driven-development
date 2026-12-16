#!/usr/bin/env node
/**
 * C2 browser evidence panel verification harness (t114 frozen oracle).
 *
 * Verifies canvas/public/{index.html,evidence.js,review.js}:
 *  - static hygiene: index.html includes #inspector-evidence and /evidence.js, zero remote URLs, zero inline scripts;
 *  - evidence.js never assigns innerHTML and renders zero <button>/<form>/<input> execution controls;
 *  - separates Claim ("Claim — not verified by itself"), Source Snapshot (matches_current_tree true & false,
 *    current/stale/missing refs), and Observed BDD Checks & Freshness (pass/fail/incomplete/timeout, exit_code,
 *    truncated notice, changed_during_collection warning, current/stale/unknown badges, mirrored .cascade/loop-history
 *    projection events);
 *  - updates on selectNode(), setView() tab switching, and SSE evidence_updated via strictly GET requests;
 *  - handles state.evidence === null, state.graph === null, and empty collections/events without throwing;
 *  - escapes hostile stdout/event text without inserting forbidden DOM tags and never claims Accepted/Verified.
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
      before: {
        nodes: [{
          id: 'n_before', title: 'Legacy Evidence', kind: 'service', x: 40, y: 40,
          description: 'Old receipt only', source_refs: [], law_ids: [], ac_ids: [],
        }],
        edges: [],
      },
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
      refs: [
        { path: 'canvas/evidence.py', start_line: 1, end_line: 20, freshness: 'current', sha256: 'abc' },
        { path: 'canvas/stale.py', start_line: 1, end_line: 5, freshness: 'stale', sha256: 'def' },
        { path: 'canvas/gone.py', start_line: 1, end_line: 5, freshness: 'missing', sha256: '' },
      ],
    },
    collections: [
      {
        id: 'ev_pass0', kind: 'scorecard', status: 'pass', exit_code: 0, freshness: 'current',
        changed_during_collection: false, collector_version: '1',
        stdout: 'SCORECARD pass', stderr: '', truncated: true,
      },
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
        source: '.cascade/loop-history', stage: '05b', slice: 't114-canvas-evidence',
        score: '6/6', fingerprint: 't2:oldtree', first_fail: '-',
        freshness: 'stale', is_gate_verdict: false,
      },
    ],
  },
};

function buildHarness(data, { evidenceStatus = 200, graphStatus = 200 } = {}) {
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
    const mk = (st, obj) => ({ ok: st >= 200 && st < 300, status: st, json: async () => JSON.parse(JSON.stringify(obj)) });
    if (url === '/api/context') return mk(200, state.context);
    if (url === '/api/graph') return graphStatus === 200 ? mk(200, state.graph) : mk(graphStatus, { error: 'no graph' });
    if (url.startsWith('/api/feedback')) return mk(200, state.feedback);
    if (url === '/api/agent') return mk(200, state.agent);
    if (url === '/api/delivery') return mk(200, state.delivery);
    if (url === '/api/evidence') return evidenceStatus === 200 ? mk(200, state.evidence) : mk(evidenceStatus, { error: 'unavailable' });
    return mk(404, { error: 'not found' });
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
  // 1. Full connected evidence panel with selection, tab switch, SSE evidence_updated, XSS checks
  const h = buildHarness(sample);
  for (const fn of h.domListeners) await fn();
  await new Promise((r) => setImmediate(r));

  assert.ok(h.calls.some((c) => c.url === '/api/evidence' && c.method === 'GET'), 'must fetch GET /api/evidence');
  assert.ok(h.calls.every((c) => c.method === 'GET'), `unexpected non-GET calls on load: ${JSON.stringify(h.calls)}`);

  // Before selecting a node, Claim section shows unselected prompt
  assert.ok(/Claim — not verified by itself/i.test(h.byId.get('inspector-evidence').textContent));
  assert.ok(/Select a node/i.test(h.byId.get('inspector-evidence').textContent));

  // Click node -> selectNode() must update #inspector-evidence Claim section immediately!
  const nodes = [];
  h.byId.get('graph-svg').walk((n) => { if (n.getAttribute('data-node-id')) nodes.push(n); });
  await nodes[0].dispatchEvent({ type: 'click' });

  const evEl = h.byId.get('inspector-evidence');
  const txt = evEl.textContent;
  assert.ok(txt.includes('Claim — not verified by itself') && txt.includes('Evidence Collector') && txt.includes('AC-07') && txt.includes('D1'),
    `Claim section incomplete: ${txt}`);
  assert.ok(/Source Snapshot/i.test(txt) && txt.includes('t2:oldtree') && /differs|mismatch/i.test(txt),
    `Source Snapshot mismatch label missing: ${txt}`);
  assert.ok(txt.includes('canvas/evidence.py') && txt.includes('canvas/stale.py') && txt.includes('canvas/gone.py'),
    `Source Snapshot refs missing: ${txt}`);
  assert.ok(/Observed/i.test(txt) && txt.includes('pass') && txt.includes('fail') && txt.includes('incomplete') && txt.includes('timeout'),
    `Observed statuses missing: ${txt}`);
  assert.ok(txt.includes('exit 0') && txt.includes('exit 1') && txt.includes('exit 2') && /truncated/i.test(txt),
    `exit_code or truncated indicator missing: ${txt}`);
  assert.ok(txt.includes('stale') && txt.includes('current') && txt.includes('unknown'), `Freshness badges missing: ${txt}`);
  assert.ok(/changed during collection/i.test(txt), `Mid-collection edit warning missing: ${txt}`);
  assert.ok(txt.includes('LOOP 6/6') && /projection only/i.test(txt), `Mirrored loop-history projection missing: ${txt}`);
  assert.ok(!/\b(Accepted|Approved|Ready to merge)\b/i.test(txt), `Evidence panel must not claim BDD acceptance: ${txt}`);

  // No forbidden tags or execution buttons inside #inspector-evidence
  const forbidden = new Set(['SCRIPT', 'IFRAME', 'OBJECT', 'EMBED', 'IMG', 'BUTTON', 'FORM', 'INPUT']);
  evEl.walk((n) => {
    assert.ok(!forbidden.has(n.tagName), `forbidden element in #inspector-evidence: ${n.tagName}`);
  });
  assert.ok(txt.includes('<script>alert(1)</script>'), 'hostile stdout must render as inert text');

  // Switch to Before tab -> setView() re-renders #inspector-evidence cleanly (n_ev not in Before view -> unselected claim prompt)
  await h.byId.get('tab-before').dispatchEvent({ type: 'click' });
  assert.ok(/Select a node/i.test(h.byId.get('inspector-evidence').textContent),
    'switching to view without selected node must clear stale Claim');
  await h.byId.get('tab-after').dispatchEvent({ type: 'click' });

  // SSE evidence_updated refreshes evidence panel using GET only (and test matches_current_tree: true label!)
  const beforeCalls = h.calls.length;
  h.state.evidence.source_snapshot.matches_current_tree = true;
  h.state.evidence.mirrored_events.push({
    source: '.cascade/loop-history', stage: '05b', slice: 't114-canvas-evidence',
    score: '5/6', fingerprint: 't2:newtree', first_fail: 'FAIL bash tests/mutants.sh',
    freshness: 'current', is_gate_verdict: false,
  });
  await h.eventSources[0].emit('evidence_updated', { changed: true });
  await new Promise((r) => setImmediate(r));
  const afterCalls = h.calls.slice(beforeCalls);
  assert.ok(afterCalls.some((c) => c.url === '/api/evidence' && c.method === 'GET'), 'evidence_updated must reload /api/evidence');
  assert.ok(afterCalls.every((c) => c.method === 'GET'), 'evidence_updated must never execute mutating calls');
  const txt2 = h.byId.get('inspector-evidence').textContent;
  assert.ok(txt2.includes('LOOP 5/6') && txt2.includes('FAIL bash tests/mutants.sh') && /matches current tree/i.test(txt2),
    `evidence_updated render incomplete: ${txt2}`);

  // 2. Empty evidence state + graph === null
  const emptySample = JSON.parse(JSON.stringify(sample));
  emptySample.evidence.collections = [];
  emptySample.evidence.mirrored_events = [];
  emptySample.evidence.source_snapshot.refs = [];
  emptySample.evidence.source_snapshot.graph_fingerprint = '';
  emptySample.evidence.gate_evidence.receipt = null;
  emptySample.evidence.gate_evidence.freshness = 'unknown';
  const hEmpty = buildHarness(emptySample, { graphStatus: 404 });
  for (const fn of hEmpty.domListeners) await fn();
  await new Promise((r) => setImmediate(r));
  const emptyTxt = hEmpty.byId.get('inspector-evidence').textContent;
  assert.ok(/No collected|none/i.test(emptyTxt) && /unknown/i.test(emptyTxt), `empty state unclear: ${emptyTxt}`);

  // 3. state.evidence === null (HTTP 404 on /api/evidence) renders gracefully without crashing
  const hNoEv = buildHarness(sample, { evidenceStatus: 404 });
  for (const fn of hNoEv.domListeners) await fn();
  await new Promise((r) => setImmediate(r));
  assert.ok(/unavailable|none/i.test(hNoEv.byId.get('inspector-evidence').textContent));

  console.log('EVIDENCE UI CHECK PASS');
})().catch((err) => {
  console.error(err);
  process.exit(1);
});
