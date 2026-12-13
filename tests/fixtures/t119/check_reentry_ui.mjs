#!/usr/bin/env node
/**
 * t119 frozen oracle — the browser half. Loads the exact canvas/public/review.js in a Node vm sandbox with a mock
 * DOM built from every id in canvas/public/index.html, a mock fetch, history, EventSource and window, and checks:
 *   - a page that is not signed in shows the sign-in instruction in #auth-banner, shows "—" for every unknown header
 *     field, never shows "undefined", and opens no event stream;
 *   - a hashchange to #launch=<secret> removes the fragment, signs in, reloads the snapshot and reopens the stream,
 *     without binding the controls twice; a hashchange without launch= does nothing;
 *   - thread messages (inspector and orphan drawer) render the safe Markdown subset with DOM nodes only.
 * Prints one PASS/FAIL line per check; exits 1 when any check fails.
 */
import fs from 'node:fs';
import path from 'node:path';
import vm from 'node:vm';

const publicDir = process.argv[2];
const html = fs.readFileSync(path.join(publicDir, 'index.html'), 'utf8');
const js = fs.readFileSync(path.join(publicDir, 'review.js'), 'utf8');
const SIGN_IN = 'Not signed in to this canvas. Run bdd canvas open in the repository terminal. '
  + 'With the plugin only, type /canvas open in Claude Code.';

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
    if (v !== '' && v !== null && v !== undefined) {
      const t = new FakeNode(null);
      t._text = String(v);
      this.appendChild(t);
    }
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
  async dispatchEvent(ev) {
    ev.target = ev.target || this;
    ev.preventDefault = ev.preventDefault || (() => {});
    for (const fn of (this.listeners.get(ev.type) || [])) await fn(ev);
  }
  focus() {}
  walk(fn) { fn(this); for (const c of this.children) c.walk(fn); }
}
function textNode(t) { const n = new FakeNode(null); n._text = String(t); return n; }

const sampleContext = {
  schema_version: 1, repo_id: 'repo119', repo_name: 'demo-repo', branch: 'feature/canvas', hop: 'GENERATE',
  stage: '05b', slice: 't119-x', head_sha: 'abc1234', source_tree_fingerprint: 't2:beef', graph_revision: 2,
  graph_hash: 'hash_g_2', feedback_revision: 1, feedback_hash: 'hash_fb_1', orphan_temp_files: [],
  disk_status: 'clean', evidence_freshness: 'fresh',
  capabilities: { mode: 'disconnected', connected: false, auto_delivery: false },
  laws: [], critique: [], source_refs: [],
};
const MD = 'Use `canvas open` and **bold words** and *soft* and a * b * c.\n'
  + 'Second <img src=x onerror=alert(1)> line\n'
  + '```js\nfenced <b>raw</b> **not bold**\nline two\n```\n'
  + 'after **unclosed and `tick';
const PLAIN = 'Use canvas open and bold words and soft and a * b * c.'
  + 'Second <img src=x onerror=alert(1)> line'
  + 'fenced <b>raw</b> **not bold**\nline two'
  + 'after **unclosed and `tick';
const nodeA = { id: 'n1', title: 'Canvas Server', kind: 'service', x: 10, y: 10, description: 'd', source_refs: [], law_ids: [], ac_ids: [] };
const sampleGraph = {
  schema_version: 1, title: 'G', spec_ref: 'docs/cascade/05b-t119-x.md', source_tree_fingerprint: 't2:beef',
  views: { before: { nodes: [nodeA], edges: [] }, after: { nodes: [nodeA], edges: [] } },
  context: { revision: 2 },
};
// Spaces inside the markers keep them text; an unclosed fence runs to the end of the message.
const MD2 = 'x ** y ** z and * w * end\n```\nopen fence line\nstill code';
const PLAIN2 = 'x ** y ** z and * w * end' + 'open fence line\nstill code';
const msg = (id, body = MD) => ({ id, author_role: 'human', author_label: 'human', body, delivery_status: 'answered' });
const sampleFeedback = {
  schema_version: 1, revision: 1, document_hash: 'hash_fb_1', acknowledgments: [],
  threads: [
    { id: 't1', view: 'after', anchor_kind: 'node', anchor_id: 'n1', orphaned: false, state: 'open', messages: [msg('m1')] },
    { id: 't2', view: 'after', anchor_kind: 'node', anchor_id: 'gone', orphaned: true, state: 'open', messages: [msg('m2'), msg('m3', MD2)] },
  ],
};
const sampleAgent = { mode: 'disconnected', connected: false, auto_delivery: false, host: null, session_id: null, paused: false, busy: false, pending_approvals: [] };
const sampleDelivery = { checkpoint_errors: [], queue: [] };

function harness({ hash = '', authorized = false, context = sampleContext } = {}) {
  const ids = [...html.matchAll(/<([a-zA-Z0-9]+)\b([^>]*)\bid="([^"]+)"([^>]*)>/g)];
  const byId = new Map();
  const root = new FakeNode('body');
  for (const m of ids) {
    const [, tag, pre, id, post] = m;
    const el = new FakeNode(tag, tag === 'svg' ? 'http://www.w3.org/2000/svg' : null);
    el.id = id;
    if (/\bhidden\b/.test(pre + post)) el.hidden = true;
    if (id === 'composer-kind') el.value = 'question';
    byId.set(id, el);
    root.appendChild(el);
  }
  const s = { authorized, sessions: [], calls: [], replace: [], es: [], context, timers: [] };
  const location = { origin: 'http://127.0.0.1:43219', pathname: '/', search: '', hash };
  const history = { replaceState(_st, _t, url) { s.replace.push({ url, hashBefore: location.hash }); location.hash = ''; } };
  class FakeEventSource {
    constructor(url) { this.url = url; this.listeners = new Map(); this.closed = false; s.es.push(this); }
    addEventListener(t, fn) { if (!this.listeners.has(t)) this.listeners.set(t, []); this.listeners.get(t).push(fn); }
    close() { this.closed = true; }
  }
  const resp = (status, data) => ({ ok: status >= 200 && status < 300, status, json: async () => JSON.parse(JSON.stringify(data)) });
  const fetch = async (url, opts = {}) => {
    const method = (opts.method || 'GET').toUpperCase();
    const body = opts.body ? JSON.parse(opts.body) : null;
    s.calls.push({ url, method, body, hashAtCall: location.hash });
    if (url === '/api/session' && method === 'POST') {
      s.sessions.push(body.launch_secret);
      if (String(body.launch_secret).startsWith('good-')) { s.authorized = true; return resp(200, { authenticated: true }); }
      return resp(401, { error: 'invalid or consumed launch_secret' });
    }
    if (!s.authorized) return resp(401, { error: 'unauthorized' });
    if (url === '/api/context') return resp(200, s.context);
    if (url === '/api/graph') return resp(200, sampleGraph);
    if (url.startsWith('/api/feedback')) return resp(200, sampleFeedback);
    if (url === '/api/agent') return resp(200, sampleAgent);
    if (url === '/api/delivery') return resp(200, sampleDelivery);
    if (url === '/api/evidence') return resp(404, { error: 'none' });
    return resp(404, { error: 'not found' });
  };
  const domReady = [];
  const winListeners = new Map();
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
    setTimeout: (fn) => { s.timers.push(fn); return s.timers.length; }, clearTimeout: () => {},
    crypto: { randomUUID: () => 'req-uuid-119' },
    addEventListener: (ev, fn) => { if (!winListeners.has(ev)) winListeners.set(ev, []); winListeners.get(ev).push(fn); },
    removeEventListener: () => {},
  };
  sandbox.window = sandbox;
  vm.runInNewContext(js, sandbox, { filename: 'review.js' });
  const start = async () => { for (const fn of domReady) await fn(); await new Promise((r) => setImmediate(r)); };
  const runTimers = async () => {
    const due = s.timers.splice(0);
    for (const fn of due) await fn();
    await new Promise((r) => setImmediate(r));
  };
  const fireHash = async (h) => {
    location.hash = h;
    for (const fn of (winListeners.get('hashchange') || [])) await fn({ type: 'hashchange' });
    await new Promise((r) => setImmediate(r));
  };
  return { s, byId, root, location, start, fireHash, runTimers };
}

function allText(root) { const out = []; root.walk((n) => { if (n.tagName === '#TEXT') out.push(n._text); }); return out; }
function byTag(root, tag, { outsidePre = false } = {}) {
  const out = [];
  const visit = (n, inPre) => {
    if (n.tagName === tag && !(outsidePre && inPre)) out.push(n);
    for (const c of n.children) visit(c, inPre || n.tagName === 'PRE');
  };
  visit(root, false);
  return out;
}
function messages(container) { const out = []; container.walk((n) => { if (n.classList.contains('thread-message')) out.push(n); }); return out; }
async function guard(label, fn) {
  try { await fn(); } catch (err) { check(`${label} ran to the end`, false, `${err && err.stack ? err.stack.split('\n')[0] : err}`); }
}

// ---- not signed in ----
await guard('not signed in', async () => {
  const h = harness({ hash: '#launch=stale-secret' });
  let threw = null;
  try { await h.start(); } catch (err) { threw = err; }
  check('a refused launch secret and 401 snapshot do not throw', threw === null, threw);
  check('the stale secret was tried once', h.s.sessions.length === 1 && h.s.sessions[0] === 'stale-secret', h.s.sessions);
  const banner = h.byId.get('auth-banner');
  check('index.html has #auth-banner', Boolean(banner));
  check('#auth-banner is shown with the sign-in instruction', banner && !banner.hidden && banner.textContent === SIGN_IN,
    banner && banner.textContent);
  const meta = h.byId.get('context-meta');
  check('the header shows — for every unknown field', meta && meta.textContent === '— • — • — — — • rev —', meta && meta.textContent);
  const bad = allText(h.root).filter((t) => /undefined|\bnull\b|\[object/.test(t));
  check('no text on the page says undefined or null', bad.length === 0, bad.join(' | '));
  check('no event stream opens while not signed in', h.s.es.length === 0, h.s.es.length);

  await h.fireHash('#section-2');
  check('a hashchange without launch= does not sign in', h.s.sessions.length === 1 && h.s.es.length === 0, h.s.sessions);

  await h.fireHash('#launch=good-second');
  const post = h.s.calls.filter((c) => c.url === '/api/session');
  check('a hashchange with #launch= posts that secret to /api/session', post.length === 2 && post[1].body.launch_secret === 'good-second', post);
  check('the fragment is removed before the secret is posted', post.length === 2 && post[1].hashAtCall === '' && h.location.hash === '',
    post[1] && post[1].hashAtCall);
  check('after sign-in the header shows the context', meta.textContent === 'demo-repo • feature/canvas • GENERATE 05b t119-x • rev 2',
    meta.textContent);
  check('after sign-in #auth-banner is hidden', banner && banner.hidden === true);
  check('after sign-in one event stream is open', h.s.es.length === 1 && !h.s.es[0].closed, h.s.es.length);
  const clicks = (h.byId.get('tab-before').listeners.get('click') || []).length;
  check('the controls are bound once', clicks === 1, clicks);

  await h.fireHash('#launch=good-third');
  check('a second sign-in closes the old stream and opens one new stream', h.s.es.length === 2 && h.s.es[0].closed && !h.s.es[1].closed,
    h.s.es.map((e) => e.closed));

  // The server restarts on the same port: the stream fails, the reconnect gets 401.
  h.s.authorized = false;
  const live = h.s.es[h.s.es.length - 1];
  if (typeof live.onerror === 'function') await live.onerror({ type: 'error' });
  await h.runTimers();
  await h.runTimers();
  check('a reconnect that gets 401 shows the sign-in banner and opens no new stream',
    h.s.es.length === 2 && banner && !banner.hidden && banner.textContent === SIGN_IN, h.s.es.length);
  check('a reconnect that gets 401 schedules no further retry', h.s.timers.length === 0, h.s.timers.length);
});

// ---- partial context ----
await guard('partial context', async () => {
  const ctx = { ...sampleContext, slice: undefined, graph_revision: null, branch: { x: 1 } };
  delete ctx.slice;
  const h = harness({ hash: '#launch=good-first', context: ctx });
  await h.start();
  const meta = h.byId.get('context-meta');
  check('a missing, null or non-text context field shows —', meta.textContent === 'demo-repo • — • GENERATE 05b — • rev —', meta.textContent);
  const banner = h.byId.get('auth-banner');
  check('a signed-in page keeps #auth-banner hidden', banner && banner.hidden === true);
});

// ---- Markdown subset ----
await guard('markdown', async () => {
  const h = harness({ hash: '#launch=good-first' });
  await h.start();
  const drawer = h.byId.get('drawer-orphans');
  const dm = messages(drawer);
  check('the orphan drawer renders each message in its own .thread-message', dm.length === 2, dm.length);
  const svg = h.byId.get('graph-svg');
  const g = [];
  svg.walk((n) => { if (n.getAttribute('data-node-id') === 'n1') g.push(n); });
  if (g.length) await g[0].dispatchEvent({ type: 'click' });
  const im = messages(h.byId.get('inspector-threads'));
  check('the inspector renders the selected node\'s message in one .thread-message', im.length === 1, im.length);
  for (const [where, m, prefix] of [['drawer', dm[0], ''], ['inspector', im[0], '[human] ']]) {
    if (!m) continue;
    check(`${where}: the text is the message with the Markdown markers removed`, m.textContent === prefix + PLAIN,
      JSON.stringify(m.textContent));
    const code = byTag(m, 'CODE', { outsidePre: true }).map((n) => n.textContent);
    check(`${where}: inline code is a code element`, JSON.stringify(code) === JSON.stringify(['canvas open']), JSON.stringify(code));
    const strong = byTag(m, 'STRONG').map((n) => n.textContent);
    check(`${where}: **bold** is a strong element`, JSON.stringify(strong) === JSON.stringify(['bold words']), JSON.stringify(strong));
    const em = byTag(m, 'EM').map((n) => n.textContent);
    check(`${where}: *italic* is an em element and "a * b * c" stays text`, JSON.stringify(em) === JSON.stringify(['soft']), JSON.stringify(em));
    const pre = byTag(m, 'PRE').map((n) => n.textContent);
    check(`${where}: the fenced block is one pre element with its lines verbatim`,
      JSON.stringify(pre) === JSON.stringify(['fenced <b>raw</b> **not bold**\nline two']), JSON.stringify(pre));
    check(`${where}: one br separates the two text lines before the block`, byTag(m, 'BR').length === 1, byTag(m, 'BR').length);
    const tags = [];
    m.walk((n) => tags.push(n.tagName));
    const allowed = new Set(['#TEXT', 'DIV', 'P', 'SPAN', 'CODE', 'STRONG', 'EM', 'PRE', 'BR']);
    const odd = tags.filter((t) => !allowed.has(t));
    check(`${where}: raw HTML stays text (no img, script, b or a element)`, odd.length === 0, odd.join(','));
  }
  const m2 = dm[1];
  if (m2) {
    check('markers with a space inside stay text', m2.textContent === PLAIN2
      && byTag(m2, 'STRONG').length === 0 && byTag(m2, 'EM').length === 0, JSON.stringify(m2.textContent));
    const pre2 = byTag(m2, 'PRE').map((n) => n.textContent);
    check('an unclosed fence runs to the end of the message, with no br before it',
      JSON.stringify(pre2) === JSON.stringify(['open fence line\nstill code']) && byTag(m2, 'BR').length === 0, JSON.stringify(pre2));
  }
});

process.exit(failed ? 1 : 0);
