#!/usr/bin/env node
/**
 * t120 frozen oracle — the browser half. Loads the exact canvas/public/editor.js and review.js in one Node vm sandbox
 * with a mock DOM built from every id in canvas/public/index.html, a mock fetch and a mock EventSource, and checks:
 *   - #drawer-alerts shows "spec changed after this graph" when /api/delivery says spec_changed_after_graph: true
 *     (over an agent_published graph), and not when it says false (over a spec_derived graph) — the flag decides;
 *   - #reconciliation-banner has the spec_derived text for a spec_derived graph and the old text for agent_published;
 *   - a spec_changed event reloads the snapshot.
 * Prints one PASS/FAIL line per check; exits 1 when any check fails.
 */
import fs from 'node:fs';
import path from 'node:path';
import vm from 'node:vm';

const publicDir = process.argv[2];
const html = fs.readFileSync(path.join(publicDir, 'index.html'), 'utf8');
const reviewJs = fs.readFileSync(path.join(publicDir, 'review.js'), 'utf8');
const editorJs = fs.readFileSync(path.join(publicDir, 'editor.js'), 'utf8');
const NOTICE = 'spec changed after this graph';
const SPEC_BANNER = 'Spec-derived diagram from the Before vs after section — not reviewed; human BDD signing still required';
const AGENT_BANNER = 'Agent-published proposal — human BDD signing still required';

let failed = 0;
function check(label, cond, detail = '') {
  if (cond) console.log(`PASS    AC8 ${label}`);
  else { failed += 1; console.log(`FAIL    AC8 ${label}${detail ? ` — ${String(detail).slice(0, 300)}` : ''}`); }
}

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
    if (v !== '' && v !== null && v !== undefined) this.appendChild(textNode(v));
  }
  set innerHTML(_v) { throw new Error('innerHTML assigned'); }
  setAttribute(k, v) {
    const key = String(k);
    if (key.toLowerCase().startsWith('on')) throw new Error(`unsafe inline event attribute set: ${key}`);
    this.attrs.set(key, String(v));
    if (key === 'class') this.className = String(v);
    if (key === 'hidden') this.hidden = true;
  }
  removeAttribute(k) { this.attrs.delete(String(k)); if (k === 'hidden') this.hidden = false; }
  getAttribute(k) { return this.attrs.has(k) ? this.attrs.get(k) : null; }
  appendChild(child) { child.parentNode = this; this.children.push(child); return child; }
  append(...nodes) { for (const n of nodes) this.appendChild(typeof n === 'string' ? textNode(n) : n); }
  replaceChildren(...nodes) { this.children = []; this.append(...nodes); }
  addEventListener(type, fn) {
    if (!this.listeners.has(type)) this.listeners.set(type, []);
    this.listeners.get(type).push(fn);
  }
  removeEventListener() {}
  focus() {}
  walk(fn) { fn(this); for (const c of this.children) c.walk(fn); }
}
function textNode(t) { const n = new FakeNode(null); n._text = String(t); return n; }

const context = {
  schema_version: 1, repo_id: 'repo120', repo_name: 'demo-repo', branch: 'main', hop: 'GENERATE', stage: '05b',
  slice: 's1', head_sha: 'abc1234', source_tree_fingerprint: 't2:beef', graph_revision: 3, graph_hash: 'hash_g_3',
  feedback_revision: 0, feedback_hash: '', orphan_temp_files: [], disk_status: 'clean', evidence_freshness: 'fresh',
  reconciliation: null, capabilities: { mode: 'disconnected', connected: false, auto_delivery: false },
  laws: [], critique: [], source_refs: [],
};
const specNode = (id, x) => ({ id, title: id, kind: 'spec', x, y: 40, description: '', source_refs: [], law_ids: [], ac_ids: [] });
function graph(status) {
  return {
    schema_version: 1, title: 's1 demo spec', spec_ref: 'docs/cascade/05b-s1.md', source_tree_fingerprint: 't2:beef',
    views: {
      before: { nodes: [specNode('A', 40)], edges: [] },
      after: { nodes: [specNode('A', 40), specNode('B', 240)], edges: [{ id: 'A->B', from: 'A', to: 'B', label: '', delivery: 'direct' }] },
    },
    reconciliation: { status, bdd_acceptance: false, spec_ref: 'docs/cascade/05b-s1.md' },
    context: { revision: 3 },
  };
}
const feedback = { schema_version: 1, revision: 0, document_hash: '', threads: [], acknowledgments: [] };
const agent = { mode: 'disconnected', connected: false, auto_delivery: false, host: null, session_id: null, paused: false, busy: false, pending_approvals: [] };

function harness({ status, flag }) {
  const byId = new Map();
  const root = new FakeNode('body');
  for (const m of html.matchAll(/<([a-zA-Z0-9]+)\b([^>]*)\bid="([^"]+)"([^>]*)>/g)) {
    const [, tag, pre, id, post] = m;
    const el = new FakeNode(tag, tag === 'svg' ? 'http://www.w3.org/2000/svg' : null);
    el.id = id;
    if (/\bhidden\b/.test(pre + post)) el.hidden = true;
    if (id === 'composer-kind') el.value = 'question';
    byId.set(id, el);
    root.appendChild(el);
  }
  const s = { calls: [], es: [] };
  const location = { origin: 'http://127.0.0.1:43220', pathname: '/', search: '', hash: '' };
  const history = { replaceState() { location.hash = ''; } };
  class FakeEventSource {
    constructor(url) { this.url = url; this.listeners = new Map(); this.closed = false; s.es.push(this); }
    addEventListener(t, fn) { if (!this.listeners.has(t)) this.listeners.set(t, []); this.listeners.get(t).push(fn); }
    close() { this.closed = true; }
  }
  const resp = (code, data) => ({ ok: code >= 200 && code < 300, status: code, json: async () => JSON.parse(JSON.stringify(data)) });
  const delivery = { mode: 'disconnected', queued: 0, active_batch_id: null, deltas: [], latencies: [], checkpoint_errors: [], spec_changed_after_graph: flag };
  const fetch = async (url, opts = {}) => {
    s.calls.push({ url, method: (opts.method || 'GET').toUpperCase() });
    if (url === '/api/context') return resp(200, context);
    if (url === '/api/graph') return resp(200, graph(status));
    if (url.startsWith('/api/feedback')) return resp(200, feedback);
    if (url === '/api/agent') return resp(200, agent);
    if (url === '/api/delivery') return resp(200, delivery);
    if (url === '/api/evidence') return resp(404, { error: 'none' });
    return resp(404, { error: 'not found' });
  };
  const domReady = [];
  const doc = {
    getElementById: (id) => byId.get(id) || null,
    createElement: (tag) => new FakeNode(tag),
    createElementNS: (ns, tag) => new FakeNode(tag, ns),
    createTextNode: (t) => textNode(t),
    addEventListener: (ev, fn) => { if (ev === 'DOMContentLoaded') domReady.push(fn); },
    querySelector: () => null,
    querySelectorAll: () => [],
    body: root,
  };
  const sandbox = {
    document: doc, location, history, fetch, EventSource: FakeEventSource, console, URLSearchParams,
    setTimeout: () => 0, clearTimeout: () => {},
    crypto: { randomUUID: () => '12345678-uuid-120' },
    addEventListener: () => {}, removeEventListener: () => {},
  };
  sandbox.window = sandbox;
  const ctx = vm.createContext(sandbox);
  vm.runInContext(editorJs, ctx, { filename: 'editor.js' });
  vm.runInContext(reviewJs, ctx, { filename: 'review.js' });
  const settle = () => new Promise((r) => setImmediate(r));
  const start = async () => { for (const fn of domReady) await fn(); await settle(); await settle(); };
  const fire = async (type) => {
    const es = s.es[s.es.length - 1];
    const fns = es ? (es.listeners.get(type) || []) : [];
    for (const fn of fns) await fn({ type, data: '{}' });
    await settle(); await settle();
    return fns.length;
  };
  return { s, byId, start, fire };
}

const texts = (node) => node.children.map((c) => c.textContent);

{
  // The notice follows the flag, not the status: the server sets the flag only over an agent or human graph.
  const h = harness({ status: 'agent_published', flag: true });
  await h.start();
  const alerts = h.byId.get('drawer-alerts');
  const hits = alerts ? texts(alerts).filter((t) => t === NOTICE) : [];
  check('over an agent_published graph the drawer shows exactly one "spec changed after this graph" line when the flag is true',
    hits.length === 1, alerts ? JSON.stringify(texts(alerts)) : 'no #drawer-alerts');
  const banner = h.byId.get('reconciliation-banner');
  check('the editor banner keeps the agent_published text', banner && banner.textContent === AGENT_BANNER,
    banner ? banner.textContent : 'no #reconciliation-banner');
  const before = h.s.calls.filter((c) => c.url === '/api/context').length;
  const bound = await h.fire('spec_changed');
  const after = h.s.calls.filter((c) => c.url === '/api/context').length;
  check('a spec_changed event reloads the snapshot', bound > 0 && after > before, `listeners=${bound} context fetches ${before} -> ${after}`);
}
{
  const h = harness({ status: 'spec_derived', flag: false });
  await h.start();
  const alerts = h.byId.get('drawer-alerts');
  const all = alerts ? texts(alerts).join('\n') : '';
  check('over a spec_derived graph the drawer shows no spec notice when the flag is false', alerts && !all.includes(NOTICE), all);
  const banner = h.byId.get('reconciliation-banner');
  check('the editor banner shows the spec_derived text', banner && banner.textContent === SPEC_BANNER,
    banner ? banner.textContent : 'no #reconciliation-banner');
}

process.exit(failed ? 1 : 0);
