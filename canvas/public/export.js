'use strict';

(function () {
  const MAX_EDGE = 4096;
  const SVG_XMLNS = ['http', '://www.w3.org/2000/svg'].join('');
  let api = null;
  let customRasterizer = null;

  function el(id) {
    return document.getElementById(id);
  }

  function setStatus(msg) {
    const s = el('export-status');
    if (s) s.textContent = msg;
  }

  function scrubSvgText(raw) {
    return String(raw)
      .replace(/Bearer\s+[A-Za-z0-9._~+/=-]{8,}/gi, 'Bearer [REDACTED]')
      .replace(/bdd_canvas_session=[A-Za-z0-9._~+/=-]+/g, 'bdd_canvas_session=[REDACTED]')
      .replace(/launch_secret["']?\s*[:=]\s*["']?[A-Za-z0-9._~+/=-]+/gi, 'launch_secret=[REDACTED]')
      .replace(/\blaunch=[A-Za-z0-9._~+/=-]+/g, 'launch=[REDACTED]')
      .replace(/\/(?:Users|home|private\/var|private\/tmp|var\/folders|tmp|etc|opt|var|root|Volumes)\/[^\s"'<>|]+/g, '<redacted-path>');
  }

  function escXml(raw) {
    return scrubSvgText(raw)
      .replace(/&/g, '&amp;')
      .replace(/</g, '&lt;')
      .replace(/>/g, '&gt;')
      .replace(/"/g, '&quot;');
  }

  function buildSvg(state, view, freshness) {
    const vname = view || state.view;
    const vdata = state.graph.views[vname];
    const nodes = vdata.nodes;
    const edges = vdata.edges;
    const byId = new Map(nodes.map((n) => [n.id, n]));

    const minX = nodes.length ? Math.min(...nodes.map((n) => n.x)) - 40 : 0;
    const minY = nodes.length ? Math.min(...nodes.map((n) => n.y)) - 80 : 0;
    const maxX = nodes.length ? Math.max(...nodes.map((n) => n.x + 160)) + 40 : 1440;
    const maxY = nodes.length ? Math.max(...nodes.map((n) => n.y + 48)) + 40 : 900;
    const vbW = Math.max(1440, maxX - minX);
    const vbH = Math.max(900, maxY - minY);
    const scale = Math.min(1, MAX_EDGE / Math.max(vbW, vbH));
    const width = Math.max(1, Math.min(MAX_EDGE, Math.round(vbW * scale)));
    const height = Math.max(1, Math.min(MAX_EDGE, Math.round(vbH * scale)));

    const c = state.context;
    const fresh = freshness || (state.evidence ? state.evidence.freshness : 'unknown');
    const banner = `${c.stage}/${c.slice} • ${vname} • rev ${state.graph.context.revision} • ${String(state.graph.document_hash).slice(0, 12)} • evidence: ${fresh} • ${state.graph.title}`;

    const parts = [
      `<svg xmlns="${SVG_XMLNS}" width="${width}" height="${height}" viewBox="${Math.round(minX)} ${Math.round(minY)} ${Math.round(vbW)} ${Math.round(vbH)}">`,
      `<rect x="${Math.round(minX)}" y="${Math.round(minY)}" width="${Math.round(vbW)}" height="${Math.round(vbH)}" fill="#f6f7f9"/>`,
      `<text x="${Math.round(minX + 20)}" y="${Math.round(minY + 28)}" font-family="sans-serif" font-size="14" font-weight="bold" fill="#17202a">${escXml(banner)}</text>`,
    ];
    for (const edge of edges) {
      const a = byId.get(edge.from);
      const b = byId.get(edge.to);
      const x1 = a.x + 80;
      const y1 = a.y + 24;
      const x2 = b.x + 80;
      const y2 = b.y + 24;
      parts.push(`<line x1="${x1}" y1="${y1}" x2="${x2}" y2="${y2}" stroke="#526071" stroke-width="1.5"/>`);
      parts.push(`<text x="${Math.round((x1 + x2) / 2)}" y="${Math.round((y1 + y2) / 2 - 6)}" font-family="sans-serif" font-size="11" fill="#526071">${escXml(edge.label)}</text>`);
    }
    for (const node of nodes) {
      parts.push(`<rect x="${node.x}" y="${node.y}" width="160" height="48" rx="8" fill="#ffffff" stroke="#17202a" stroke-width="1.5"/>`);
      parts.push(`<text x="${node.x + 12}" y="${node.y + 28}" font-family="sans-serif" font-size="13" font-weight="600" fill="#17202a">${escXml(node.title)}</text>`);
    }
    parts.push('</svg>');
    return { svg: parts.join('\n'), width, height };
  }

  function defaultRasterize(svg, width, height) {
    return new Promise((resolve, reject) => {
      const img = new Image();
      img.onload = () => {
        try {
          const canvas = document.createElement('canvas');
          canvas.width = width;
          canvas.height = height;
          const c2d = canvas.getContext('2d');
          c2d.fillStyle = '#f6f7f9';
          c2d.fillRect(0, 0, width, height);
          c2d.drawImage(img, 0, 0, width, height);
          const dataUrl = canvas.toDataURL('image/png');
          resolve({ pngBase64: dataUrl.split(',')[1], width, height });
        } catch (err) {
          reject(err);
        }
      };
      img.onerror = () => reject(new Error('SVG rasterization failed'));
      img.src = `data:image/svg+xml;charset=utf-8,${encodeURIComponent(svg)}`;
    });
  }

  async function reportFailure(captureId, reason) {
    setStatus(`Capture failed: ${reason}`);
    await fetch(`/api/captures/${captureId}/upload`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ failed_reason: reason }),
    });
  }

  async function handleCaptureRequest(req) {
    const matches = (g) => g && g.context.revision === req.revision && g.document_hash === req.document_hash;
    try {
      let state = api.getState();
      if (!matches(state.graph)) {
        await api.reload();
        state = api.getState();
      }
      if (!matches(state.graph)) {
        await reportFailure(req.capture_id, 'browser graph revision/hash mismatch');
        return;
      }
      const rev = state.graph.context.revision;
      const docHash = state.graph.document_hash;
      const snap = buildSvg(state, req.view, req.evidence_freshness);
      const rasterize = customRasterizer || defaultRasterize;
      const out = await rasterize(snap.svg, snap.width, snap.height);
      if (out.width > MAX_EDGE || out.height > MAX_EDGE) {
        await reportFailure(req.capture_id, `rendered PNG exceeds ${MAX_EDGE} px limit`);
        return;
      }
      const resp = await fetch(`/api/captures/${req.capture_id}/upload`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          rendered_revision: rev,
          rendered_hash: docHash,
          png_base64: out.pngBase64,
        }),
      });
      if (!resp.ok) {
        setStatus(`Capture upload failed (${resp.status})`);
        return;
      }
      setStatus(`Captured rev ${rev} (${out.width}×${out.height})`);
    } catch (err) {
      await reportFailure(req.capture_id, err.message);
    }
  }

  async function exportFormat(fmt) {
    const state = api.getState();
    const resp = await fetch(`/api/export?format=${fmt}&view=${state.view}`);
    if (!resp.ok) {
      setStatus(`Export failed (${resp.status})`);
      return;
    }
    const text = await resp.text();
    const blob = new Blob([text], { type: 'text/plain;charset=utf-8' });
    const url = URL.createObjectURL(blob);
    const a = document.createElement('a');
    a.href = url;
    a.download = `canvas-${state.context.slice}-${state.view}.${fmt}`;
    a.click();
    URL.revokeObjectURL(url);
    setStatus(`Exported ${fmt.toUpperCase()}`);
  }

  function setRasterizer(fn) {
    customRasterizer = fn;
  }

  function init(hostApi) {
    api = hostApi;
    const bind = (id, fmt) => {
      const btn = el(id);
      if (btn) btn.addEventListener('click', () => exportFormat(fmt));
    };
    bind('btn-export-json', 'json');
    bind('btn-export-md', 'md');
    bind('btn-export-svg', 'svg');
  }

  window.CanvasExport = { init, buildSvg, handleCaptureRequest, exportFormat, setRasterizer };
})();
