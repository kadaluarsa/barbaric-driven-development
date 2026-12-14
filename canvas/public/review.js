'use strict';

(function () {
  const SVG_NS = 'http://www.w3.org/2000/svg';
  const BASE_VB = { x: 0, y: 0, w: 900, h: 520 };
  const SIGN_IN_TEXT = 'Not signed in to this canvas. Run bdd canvas open in the repository terminal. '
    + 'With the plugin only, type /canvas open in Claude Code.';
  const INLINE_MARKS = [['`', 'code'], ['**', 'strong'], ['*', 'em']];
  const state = {
    view: 'after',
    selectedNodeId: null,
    vb: { ...BASE_VB },
    context: null,
    graph: null,
    graphError: null,
    feedback: null,
    agent: null,
    delivery: null,
    evidence: null,
    es: null,
    reconnectTimer: null,
  };

  function el(id) {
    return document.getElementById(id);
  }

  function formatVb(vb) {
    return `${vb.x} ${vb.y} ${vb.w} ${vb.h}`;
  }

  function applyViewBox() {
    el('graph-svg').setAttribute('viewBox', formatVb(state.vb));
  }

  function textEl(tag, text, cls) {
    const node = document.createElement(tag);
    if (cls) node.className = cls;
    node.textContent = String(text);
    return node;
  }

  // t119 R4.3: a header field that is missing, null, empty or not text shows a dash, never undefined.
  function field(v) {
    return typeof v === 'number' || (typeof v === 'string' && v !== '') ? String(v) : '—';
  }

  function renderContextMeta(c) {
    const metaEl = el('context-meta');
    if (!metaEl) return;
    metaEl.textContent = `${field(c.repo_name)} • ${field(c.branch)} • ${field(c.hop)} ${field(c.stage)} `
      + `${field(c.slice)} • rev ${field(c.graph_revision)}`;
  }

  // t119 R4.1: older pages and fixtures have no #auth-banner, so every use checks it exists.
  function setAuthBanner(shown) {
    const banner = el('auth-banner');
    if (!banner) return;
    banner.textContent = SIGN_IN_TEXT;
    banner.hidden = !shown;
  }

  // t119 R4.6.3: the token at i — a code, strong or em span, or the marker or character there as plain text. The
  // token always ends after i, so the line is read once from left to right.
  function inlineToken(line, i) {
    const hit = INLINE_MARKS.find(([mark]) => line.startsWith(mark, i));
    if (!hit) return { tag: null, text: line[i], end: i + 1 };
    const [mark, tag] = hit;
    const close = line.indexOf(mark, i + mark.length);
    const inner = line.slice(i + mark.length, Math.max(close, i + mark.length));
    const bounded = tag === 'code' || inner.trim() === inner;
    if (inner && bounded) return { tag, text: inner, end: i + 2 * mark.length + inner.length };
    return { tag: null, text: mark, end: i + mark.length };
  }

  function renderLine(parent, line) {
    let plain = '';
    for (let i = 0; i < line.length;) {
      const tok = inlineToken(line, i);
      if (tok.tag) {
        if (plain) parent.appendChild(document.createTextNode(plain));
        plain = '';
        parent.appendChild(textEl(tok.tag, tok.text));
      } else {
        plain += tok.text;
      }
      i = tok.end;
    }
    if (plain) parent.appendChild(document.createTextNode(plain));
  }

  // t119 R4.6: one thread message in a div.thread-message, built from DOM nodes only (no HTML parsing).
  function renderMessage(body, prefix) {
    const box = document.createElement('div');
    box.className = 'thread-message';
    if (prefix) box.appendChild(document.createTextNode(prefix));
    const lines = String(body).split('\n');
    let afterText = false;
    for (let i = 0; i < lines.length; i += 1) {
      if (lines[i].startsWith('```')) {
        const close = lines.findIndex((l, j) => j > i && l.startsWith('```'));
        const stop = close < 0 ? lines.length : close;
        box.appendChild(textEl('pre', lines.slice(i + 1, stop).join('\n')));
        i = stop;
        afterText = false;
      } else {
        if (afterText) box.appendChild(document.createElement('br'));
        renderLine(box, lines[i]);
        afterText = true;
      }
    }
    return box;
  }

  function syncSelectionForView() {
    if (!state.selectedNodeId) return;
    const nodes = state.graph ? state.graph.views[state.view].nodes : [];
    if (!nodes.some((n) => n.id === state.selectedNodeId)) {
      state.selectedNodeId = null;
    }
  }

  function renderEditor() {
    if (window.CanvasEditor) window.CanvasEditor.render(state);
  }

  function setView(v) {
    state.view = v;
    const isBefore = v === 'before';
    el('tab-before').setAttribute('aria-selected', String(isBefore));
    el('tab-before').classList.toggle('active', isBefore);
    el('tab-after').setAttribute('aria-selected', String(!isBefore));
    el('tab-after').classList.toggle('active', !isBefore);
    syncSelectionForView();
    renderGraph();
    renderInspector();
    renderEvidence();
    renderEditor();
  }

  function renderGraph() {
    const svg = el('graph-svg');
    svg.replaceChildren();
    applyViewBox();
    if (!state.graph) return;
    const viewData = state.graph.views[state.view];
    const byId = new Map();
    for (const n of viewData.nodes) byId.set(n.id, n);

    for (const edge of viewData.edges) {
      const a = byId.get(edge.from);
      const b = byId.get(edge.to);
      const line = document.createElementNS(SVG_NS, 'line');
      line.setAttribute('class', 'edge-line');
      line.setAttribute('x1', String(a.x + 80));
      line.setAttribute('y1', String(a.y + 24));
      line.setAttribute('x2', String(b.x + 80));
      line.setAttribute('y2', String(b.y + 24));
      svg.appendChild(line);

      const lbl = document.createElementNS(SVG_NS, 'text');
      lbl.setAttribute('class', 'edge-label');
      lbl.setAttribute('x', String(Math.round((a.x + b.x) / 2 + 80)));
      lbl.setAttribute('y', String(Math.round((a.y + b.y) / 2 + 16)));
      lbl.textContent = edge.label;
      svg.appendChild(lbl);
    }

    for (const node of viewData.nodes) {
      const g = document.createElementNS(SVG_NS, 'g');
      g.setAttribute('class', node.id === state.selectedNodeId ? 'node-group selected' : 'node-group');
      g.setAttribute('data-node-id', node.id);
      g.setAttribute('tabindex', '0');
      g.setAttribute('role', 'button');

      const rect = document.createElementNS(SVG_NS, 'rect');
      rect.setAttribute('class', 'node-box');
      rect.setAttribute('x', String(node.x));
      rect.setAttribute('y', String(node.y));
      rect.setAttribute('width', '160');
      rect.setAttribute('height', '48');
      g.appendChild(rect);

      const title = document.createElementNS(SVG_NS, 'text');
      title.setAttribute('class', 'node-title');
      title.setAttribute('x', String(node.x + 12));
      title.setAttribute('y', String(node.y + 28));
      title.textContent = node.title;
      g.appendChild(title);

      g.addEventListener('click', () => selectNode(node.id));
      g.addEventListener('keydown', (ev) => {
        if (ev.key === 'Enter') selectNode(node.id);
        else if (window.CanvasEditor) window.CanvasEditor.onNodeKeydown(node.id, ev);
      });
      g.addEventListener('mousedown', (ev) => {
        if (window.CanvasEditor) window.CanvasEditor.onNodeMousedown(node.id, ev);
      });
      svg.appendChild(g);
    }
  }

  function matchSourceRef(resolvedRefs, ref) {
    const wantStart = ref.start_line || 1;
    if (ref.end_line != null) {
      const exact = resolvedRefs.find(
        (r) => r.path === ref.path && r.start_line === wantStart && r.end_line === ref.end_line,
      );
      if (exact) return exact;
    }
    return resolvedRefs.find(
      (r) => r.path === ref.path && r.start_line === wantStart
        && (ref.end_line == null || r.end_line <= ref.end_line),
    );
  }

  function renderInspector() {
    const bodyEl = el('inspector-body');
    const srcEl = el('inspector-sources');
    const lawEl = el('inspector-laws');
    const thEl = el('inspector-threads');
    bodyEl.replaceChildren();
    srcEl.replaceChildren();
    lawEl.replaceChildren();
    thEl.replaceChildren();

    if (!state.graph) {
      bodyEl.appendChild(textEl('p', state.graphError || 'No graph published yet.'));
      return;
    }
    if (!state.selectedNodeId) {
      bodyEl.appendChild(textEl('p', 'Select a node to inspect details and ask anchored questions.'));
      return;
    }
    const viewData = state.graph.views[state.view];
    const node = viewData.nodes.find((n) => n.id === state.selectedNodeId);
    if (!node) return;

    bodyEl.appendChild(textEl('h3', node.title));
    bodyEl.appendChild(textEl('p', `${node.kind} — ${node.description}`));

    const resolvedRefs = state.context.source_refs;
    for (const ref of node.source_refs) {
      const match = matchSourceRef(resolvedRefs, ref);
      if (match) {
        srcEl.appendChild(textEl('div', `${match.path}:${match.start_line}-${match.end_line} (${match.freshness})`));
        srcEl.appendChild(textEl('pre', match.excerpt, 'source-block'));
      }
    }

    for (const lid of node.law_ids) {
      const law = state.context.laws.find((l) => l.id === lid);
      const label = law ? `${lid}: ${law.law}` : lid;
      lawEl.appendChild(textEl('div', label));
    }

    for (const th of state.feedback.threads) {
      if (th.view === state.view && th.anchor_id === node.id) {
        const box = document.createElement('div');
        box.appendChild(textEl('strong', `Thread ${th.id} (${th.state})`));
        for (const m of th.messages) {
          box.appendChild(renderMessage(m.body, `[${m.author_role}] `));
        }
        thEl.appendChild(box);
      }
    }
  }

  function renderDrawer() {
    const orphEl = el('drawer-orphans');
    const findEl = el('drawer-findings');
    const alertEl = el('drawer-alerts');
    orphEl.replaceChildren();
    findEl.replaceChildren();
    alertEl.replaceChildren();

    for (const th of state.feedback.threads) {
      if (th.orphaned) {
        const item = document.createElement('div');
        item.appendChild(textEl('strong', `Orphaned (${th.anchor_id}):`));
        for (const m of th.messages) item.appendChild(renderMessage(m.body, ''));
        orphEl.appendChild(item);
      }
    }

    for (const c of state.context.critique) {
      findEl.appendChild(textEl('div', `${c.id} [${c.severity}] ${c.finding} — ${c.disposition}`));
    }

    for (const err of state.delivery.checkpoint_errors) {
      alertEl.appendChild(textEl('div', `Checkpoint error: ${err.error}`));
    }
    if (state.delivery.spec_changed_after_graph === true) alertEl.appendChild(textEl('div', 'spec changed after this graph'));
    for (const apr of state.agent.pending_approvals) {
      alertEl.appendChild(textEl('div', `Pending native approval ${apr.request_id} — handle via terminal canvas approve`));
    }
  }

  function renderAgentStatus() {
    const statusEl = el('agent-status');
    if (state.agent.connected) {
      // canvas-spec Footer: connected/busy/idle/paused state (t120 punch); textContent only
      const activity = state.agent.paused ? 'paused' : (state.agent.busy ? 'busy' : 'idle');
      const blocked = state.agent.blocked_reason ? ` • blocked: ${state.agent.blocked_reason}` : '';
      statusEl.textContent = `Connected (${state.agent.host} ${state.agent.session_id}) • ${activity}${blocked}`;
    } else {
      statusEl.textContent = 'Disconnected (manual review mode)';
    }
  }

  function renderEvidence() {
    if (window.CanvasEvidence) window.CanvasEvidence.render(state);
  }

  function selectNode(nodeId) {
    state.selectedNodeId = nodeId;
    renderGraph();
    renderInspector();
    renderEvidence();
    renderEditor();
  }

  async function loadSnapshot() {
    const [ctxR, gR, fbR, agR, dlvR, evR] = await Promise.all([
      fetch('/api/context'),
      fetch('/api/graph'),
      fetch('/api/feedback'),
      fetch('/api/agent'),
      fetch('/api/delivery'),
      fetch('/api/evidence'),
    ]);
    if (ctxR.status === 401) {
      renderContextMeta({});
      setAuthBanner(true);
      return false;
    }
    setAuthBanner(false);
    state.context = await ctxR.json();
    if (gR.ok) {
      state.graph = await gR.json();
      state.graphError = null;
    } else {
      const errBody = await gR.json();
      state.graph = null;
      state.graphError = errBody.error;
    }
    state.feedback = fbR.ok
      ? await fbR.json()
      : { schema_version: 1, revision: 0, document_hash: '', threads: [], acknowledgments: [] };
    state.agent = await agR.json();
    state.delivery = await dlvR.json();
    state.evidence = evR.ok ? await evR.json() : null;
    syncSelectionForView();
    renderContextMeta(state.context);
    renderGraph();
    renderInspector();
    renderDrawer();
    renderAgentStatus();
    renderEvidence();
    renderEditor();
    return true;
  }

  function safeReload() {
    return loadSnapshot().catch(() => {});
  }

  function scheduleReconnect() {
    if (state.reconnectTimer) return;
    state.reconnectTimer = setTimeout(async () => {
      state.reconnectTimer = null;
      try {
        const signedIn = await loadSnapshot();
        el('offline-banner').hidden = true;
        if (signedIn) connectEvents();
      } catch (_err) {
        el('offline-banner').hidden = false;
        scheduleReconnect();
      }
    }, 1000);
  }

  function connectEvents() {
    const es = new EventSource('/api/events');
    state.es = es;
    es.addEventListener('delivery_delta', (ev) => {
      const data = JSON.parse(ev.data);
      const preview = el('stream-preview');
      preview.textContent = preview.textContent + data.delta;
    });
    es.addEventListener('feedback_updated', () => {
      el('stream-preview').textContent = '';
      return safeReload();
    });
    es.addEventListener('graph_updated', () => safeReload());
    es.addEventListener('checkpoint_error', () => safeReload());
    es.addEventListener('spec_changed', () => safeReload());
    es.addEventListener('context_updated', () => safeReload());   // t120 punch: a hop edge reloads the snapshot
    es.addEventListener('agent_state', () => safeReload());       // 05b-t112 agent_state
    es.addEventListener('evidence_updated', () => safeReload());
    es.addEventListener('capture_requested', (ev) => {
      if (window.CanvasExport) return window.CanvasExport.handleCaptureRequest(JSON.parse(ev.data));
    });
    es.onerror = () => {
      el('offline-banner').hidden = false;
      es.close();
      scheduleReconnect();
    };
  }

  async function handleSubmit(ev) {
    ev.preventDefault();
    const input = el('composer-input');
    const status = el('composer-status');
    if (!state.graph || !state.selectedNodeId) {
      status.textContent = 'Select a node before submitting feedback';
      return;
    }
    const body = input.value.trim();
    const payload = {
      action: 'comment',
      base_revision: state.feedback.revision,
      base_document_hash: state.feedback.document_hash,
      expected_context: {
        repo_id: state.context.repo_id,
        branch: state.context.branch,
        hop: state.context.hop,
        stage: state.context.stage,
        slice: state.context.slice,
      },
      client_request_id: crypto.randomUUID(),
      view: state.view,
      anchor_kind: 'node',
      anchor_id: state.selectedNodeId,
      author_role: 'human',
      author_label: 'reviewer',
      body,
      observed_graph_revision: state.graph.context.revision,
    };
    try {
      const resp = await fetch('/api/feedback', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify(payload),
      });
      if (!resp.ok) {
        status.textContent = `Save failed (${resp.status}) — draft preserved`;
        return;
      }
      const res = await resp.json();
      input.value = '';
      el('stream-preview').textContent = '';
      status.textContent = `Submitted (${res.delivery_status})`;
      await loadSnapshot();
    } catch (_err) {
      el('offline-banner').hidden = false;
      status.textContent = 'Offline — draft preserved';
    }
  }

  function launchSecret() {
    const hash = location.hash;
    const params = new URLSearchParams(hash.startsWith('#') ? hash.slice(1) : '');
    return params.get('launch');
  }

  // The fragment leaves the address bar before the secret goes to the server.
  async function authenticate(secret) {
    history.replaceState(null, '', location.pathname + location.search);
    if (secret) {
      await fetch('/api/session', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ launch_secret: secret }),
      });
    }
  }

  // t119 R4.5: a new #launch= fragment in an open tab signs in again; the controls stay bound once.
  async function onHashChange() {
    const secret = launchSecret();
    if (!secret) return;
    await authenticate(secret);
    const signedIn = await loadSnapshot();
    if (state.es) state.es.close();
    if (signedIn) connectEvents();
  }

  async function bootstrap() {
    await authenticate(launchSecret());

    el('tab-before').addEventListener('click', () => setView('before'));
    el('tab-after').addEventListener('click', () => setView('after'));
    el('btn-zoom-in').addEventListener('click', () => {
      state.vb = { ...state.vb, w: Math.round(state.vb.w * 0.8), h: Math.round(state.vb.h * 0.8) };
      applyViewBox();
    });
    el('btn-zoom-out').addEventListener('click', () => {
      state.vb = { ...state.vb, w: Math.round(state.vb.w * 1.25), h: Math.round(state.vb.h * 1.25) };
      applyViewBox();
    });
    el('btn-fit').addEventListener('click', () => {
      state.vb = { ...BASE_VB };
      applyViewBox();
    });
    el('composer-form').addEventListener('submit', handleSubmit);
    if (window.CanvasEditor) {
      window.CanvasEditor.init({ getState: () => state, reload: loadSnapshot, selectNode });
    }
    if (window.CanvasExport) {
      window.CanvasExport.init({ getState: () => state, reload: loadSnapshot });
    }
    if (typeof window.addEventListener === 'function') window.addEventListener('hashchange', onHashChange);

    if (await loadSnapshot()) connectEvents();
  }

  document.addEventListener('DOMContentLoaded', bootstrap);
})();
