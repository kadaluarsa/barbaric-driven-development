'use strict';

(function () {
  const ARROW_STEPS = {
    ArrowRight: [20, 0],
    ArrowLeft: [-20, 0],
    ArrowDown: [0, 20],
    ArrowUp: [0, -20],
  };
  const BANNER_TEXT = {
    human_proposed: 'Proposed human edit — requires agent reconciliation with spec/source (not BDD acceptance)',
    unresolved_disagreement: 'Unresolved disagreement between human proposal and published graph',
    reconciled: 'Reconciled proposal — human BDD signing still required',
    agent_published: 'Agent-published proposal — human BDD signing still required',
    spec_derived: 'Spec-derived diagram from the Before vs after section — not reviewed; human BDD signing still required',
  };

  let api = null;
  const undoStack = [];
  const redoStack = [];
  let lastSelKey = null;
  let lastCtxKey = null;
  let drag = null;

  function el(id) {
    return document.getElementById(id);
  }

  function cleanGraph(g) {
    return {
      schema_version: g.schema_version,
      title: g.title,
      spec_ref: g.spec_ref,
      source_tree_fingerprint: g.source_tree_fingerprint,
      views: JSON.parse(JSON.stringify(g.views)),
    };
  }

  function nextId(prefix, items) {
    const used = new Set(items.map((x) => x.id));
    let id = `${prefix}${crypto.randomUUID().slice(0, 8)}`;
    while (used.has(id)) id = `${prefix}${crypto.randomUUID().slice(0, 8)}`;
    return id;
  }

  function setStatus(msg) {
    const s = el('editor-status');
    if (s) s.textContent = msg;
  }

  function syncButtons() {
    const u = el('btn-undo');
    const r = el('btn-redo');
    if (u) u.disabled = undoStack.length === 0;
    if (r) r.disabled = redoStack.length === 0;
  }

  function fillSelect(sel, items, labelFn) {
    if (!sel) return;
    const prev = sel.value;
    sel.replaceChildren();
    for (const item of items) {
      const opt = document.createElement('option');
      opt.value = item.id;
      opt.textContent = labelFn(item);
      sel.appendChild(opt);
    }
    if (items.some((x) => x.id === prev)) sel.value = prev;
  }

  function renderBanner(graph) {
    const banner = el('reconciliation-banner');
    if (!banner) return;
    if (!graph) {
      banner.textContent = 'No graph published yet.';
      return;
    }
    const st = graph.reconciliation ? graph.reconciliation.status : 'agent_published';
    banner.textContent = BANNER_TEXT[st] || BANNER_TEXT.agent_published;
  }

  function render(state) {
    if (state.context) {
      const ctxKey = `${state.context.repo_id}:${state.context.branch}:${state.context.hop}:${state.context.stage}:${state.context.slice}`;
      if (lastCtxKey !== null && ctxKey !== lastCtxKey) {
        undoStack.length = 0;
        redoStack.length = 0;
      }
      lastCtxKey = ctxKey;
    }
    renderBanner(state.graph);
    syncButtons();
    if (!state.graph) return;
    const viewData = state.graph.views[state.view];
    fillSelect(el('edit-edge-from'), viewData.nodes, (n) => `${n.title} (${n.id})`);
    fillSelect(el('edit-edge-to'), viewData.nodes, (n) => `${n.title} (${n.id})`);
    fillSelect(el('edit-edge-select'), viewData.edges, (e) => `${e.from} -> ${e.to}: ${e.label} [${e.delivery}]`);

    const selKey = `${state.view}:${state.selectedNodeId}`;
    if (selKey !== lastSelKey) {
      lastSelKey = selKey;
      const node = viewData.nodes.find((n) => n.id === state.selectedNodeId);
      if (node) {
        el('edit-node-title').value = node.title;
        el('edit-node-kind').value = node.kind;
        el('edit-node-desc').value = node.description;
      }
    }
  }

  async function commitGraph(nextGraph, summary, mode) {
    const state = api.getState();
    if (!state.graph) return;
    const prevSnapshot = cleanGraph(state.graph);
    const c = state.context;
    const payload = {
      base_revision: state.graph.context.revision,
      base_document_hash: state.graph.document_hash,
      expected_context: {
        repo_id: c.repo_id,
        branch: c.branch,
        hop: c.hop,
        stage: c.stage,
        slice: c.slice,
      },
      client_request_id: crypto.randomUUID(),
      author_role: 'human',
      edit_summary: String(summary).slice(0, 500),
      graph: nextGraph,
    };
    let resp;
    try {
      resp = await fetch('/api/graph', {
        method: 'PUT',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify(payload),
      });
    } catch (_err) {
      el('offline-banner').hidden = false;
      setStatus('Offline — save failed, draft preserved');
      return;
    }
    if (resp.status === 409) {
      setStatus('Conflict (409) — graph changed on disk; reloaded latest revision');
      await api.reload();
      return;
    }
    if (!resp.ok) {
      setStatus(`Save failed (${resp.status})`);
      return;
    }
    if (mode === 'edit') {
      undoStack.push(prevSnapshot);
      redoStack.length = 0;
    } else if (mode === 'undo') {
      undoStack.pop();
      redoStack.push(prevSnapshot);
    } else {
      redoStack.pop();
      undoStack.push(prevSnapshot);
    }
    setStatus('Saved proposed revision');
    await api.reload();
  }

  async function addNode() {
    const state = api.getState();
    if (!state.graph) return;
    const title = el('edit-node-title').value.trim();
    if (!title) return;
    const g = cleanGraph(state.graph);
    const v = g.views[state.view];
    v.nodes.push({
      id: nextId('n_', v.nodes),
      title,
      kind: el('edit-node-kind').value.trim(),
      x: 80 + v.nodes.length * 40,
      y: 120,
      description: el('edit-node-desc').value,
      source_refs: [],
      law_ids: [],
      ac_ids: [],
    });
    await commitGraph(g, `add node ${title}`, 'edit');
  }

  async function saveNode() {
    const state = api.getState();
    if (!state.graph) return;
    const title = el('edit-node-title').value.trim();
    if (!title) return;
    const g = cleanGraph(state.graph);
    const node = g.views[state.view].nodes.find((n) => n.id === state.selectedNodeId);
    if (!node) return;
    node.title = title;
    node.kind = el('edit-node-kind').value.trim();
    node.description = el('edit-node-desc').value;
    await commitGraph(g, `rename node ${node.id}`, 'edit');
  }

  async function deleteNode() {
    const state = api.getState();
    if (!state.graph || !state.selectedNodeId) return;
    const nid = state.selectedNodeId;
    const g = cleanGraph(state.graph);
    const v = g.views[state.view];
    v.nodes = v.nodes.filter((n) => n.id !== nid);
    v.edges = v.edges.filter((e) => e.from !== nid && e.to !== nid);
    await commitGraph(g, `delete node ${nid}`, 'edit');
  }

  async function moveNodeBy(nodeId, dx, dy) {
    const state = api.getState();
    if (!state.graph) return;
    const g = cleanGraph(state.graph);
    const node = g.views[state.view].nodes.find((n) => n.id === nodeId);
    if (!node) return;
    node.x = Math.round(node.x + dx);
    node.y = Math.round(node.y + dy);
    await commitGraph(g, `move node ${nodeId}`, 'edit');
  }

  async function addEdge() {
    const state = api.getState();
    if (!state.graph) return;
    const from = el('edit-edge-from').value;
    const to = el('edit-edge-to').value;
    const g = cleanGraph(state.graph);
    const v = g.views[state.view];
    const nodeIds = new Set(v.nodes.map((n) => n.id));
    if (![from, to].every((id) => nodeIds.has(id))) return;
    v.edges.push({
      id: nextId('e_', v.edges),
      from,
      to,
      label: el('edit-edge-label').value,
      delivery: el('edit-edge-delivery').value || 'direct',
    });
    await commitGraph(g, `add edge ${from}->${to}`, 'edit');
  }

  async function saveEdge() {
    const state = api.getState();
    if (!state.graph) return;
    const eid = el('edit-edge-select').value;
    const g = cleanGraph(state.graph);
    const edge = g.views[state.view].edges.find((e) => e.id === eid);
    if (!edge) return;
    edge.label = el('edit-edge-label').value;
    edge.delivery = el('edit-edge-delivery').value || 'direct';
    await commitGraph(g, `edit edge ${eid}`, 'edit');
  }

  async function deleteEdge() {
    const state = api.getState();
    if (!state.graph) return;
    const eid = el('edit-edge-select').value;
    if (!eid) return;
    const g = cleanGraph(state.graph);
    const v = g.views[state.view];
    v.edges = v.edges.filter((e) => e.id !== eid);
    await commitGraph(g, `delete edge ${eid}`, 'edit');
  }

  async function doUndo() {
    if (undoStack.length === 0) return;
    await commitGraph(undoStack[undoStack.length - 1], 'undo', 'undo');
  }

  async function doRedo() {
    if (redoStack.length === 0) return;
    await commitGraph(redoStack[redoStack.length - 1], 'redo', 'redo');
  }

  function onNodeKeydown(nodeId, ev) {
    const step = ARROW_STEPS[ev.key];
    if (!step) return;
    ev.preventDefault();
    return moveNodeBy(nodeId, step[0], step[1]);
  }

  function onNodeMousedown(nodeId, ev) {
    drag = { nodeId, startX: ev.clientX, startY: ev.clientY };
  }

  function scaleDelta(rawDx, rawDy) {
    const svg = el('graph-svg');
    const rect = svg?.getBoundingClientRect?.();
    if (!rect) return [rawDx, rawDy];
    const { vb } = api.getState();
    const rw = rect.width ? rect.width : vb.w;
    const rh = rect.height ? rect.height : vb.h;
    return [rawDx * (vb.w / rw), rawDy * (vb.h / rh)];
  }

  function init(hostApi) {
    api = hostApi;
    const bind = (id, fn) => {
      const node = el(id);
      if (node) node.addEventListener('click', fn);
    };
    bind('btn-add-node', addNode);
    bind('btn-save-node', saveNode);
    bind('btn-delete-node', deleteNode);
    bind('btn-add-edge', addEdge);
    bind('btn-save-edge', saveEdge);
    bind('btn-delete-edge', deleteEdge);
    bind('btn-undo', doUndo);
    bind('btn-redo', doRedo);

    document.addEventListener('mouseup', (ev) => {
      if (!drag) return;
      const cur = drag;
      drag = null;
      const [dx, dy] = scaleDelta(ev.clientX - cur.startX, ev.clientY - cur.startY);
      if (Math.abs(dx) + Math.abs(dy) >= 1) {
        return moveNodeBy(cur.nodeId, dx, dy);
      }
    });
    document.addEventListener('keydown', (ev) => {
      const tag = ev.target && ev.target.tagName;
      if (tag === 'INPUT' || tag === 'TEXTAREA') return;
      const mod = ev.ctrlKey || ev.metaKey;
      if (!mod) return;
      const k = String(ev.key).toLowerCase();
      if (k === 'z' && !ev.shiftKey) {
        ev.preventDefault();
        return doUndo();
      }
      if (k === 'y' || (k === 'z' && ev.shiftKey)) {
        ev.preventDefault();
        return doRedo();
      }
    });
  }

  window.CanvasEditor = { init, render, onNodeKeydown, onNodeMousedown };
})();
