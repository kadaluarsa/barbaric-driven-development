'use strict';

(function () {
  function textEl(tag, text, cls) {
    const node = document.createElement(tag);
    if (cls) node.className = cls;
    node.textContent = String(text);
    return node;
  }

  function makeSection(title) {
    const sec = document.createElement('div');
    sec.className = 'evidence-section';
    sec.appendChild(textEl('h3', title, 'evidence-heading'));
    return sec;
  }

  function render(state) {
    const root = document.getElementById('inspector-evidence');
    if (!root) return;
    root.replaceChildren();

    const claimSec = makeSection('Claim — not verified by itself');
    const node = state.graph
      ? state.graph.views[state.view].nodes.find((n) => n.id === state.selectedNodeId)
      : null;
    if (node) {
      claimSec.appendChild(textEl('div', `${node.title}: ${node.description}`, 'evidence-line'));
      if (node.ac_ids.length) {
        claimSec.appendChild(textEl('div', `AC: ${node.ac_ids.join(', ')}`, 'evidence-meta'));
      }
      if (node.law_ids.length) {
        claimSec.appendChild(textEl('div', `Laws: ${node.law_ids.join(', ')}`, 'evidence-meta'));
      }
    } else {
      claimSec.appendChild(textEl('p', 'Select a node to inspect its architectural claim.', 'evidence-meta'));
    }
    root.appendChild(claimSec);

    const ev = state.evidence;
    if (!ev) {
      root.appendChild(textEl('p', 'Evidence unavailable.', 'evidence-meta'));
      return;
    }

    const snapSec = makeSection('Source Snapshot');
    const snap = ev.source_snapshot;
    if (snap.graph_fingerprint) {
      const matchLabel = snap.matches_current_tree ? 'matches current tree' : 'differs from current tree';
      snapSec.appendChild(textEl('div', `Graph snapshot: ${snap.graph_fingerprint} (${matchLabel})`, 'evidence-line'));
    } else {
      snapSec.appendChild(textEl('div', 'Graph snapshot: none', 'evidence-meta'));
    }
    for (const ref of snap.refs) {
      snapSec.appendChild(
        textEl('div', `${ref.path}:${ref.start_line}-${ref.end_line} [${ref.freshness}]`, 'evidence-meta'),
      );
    }
    root.appendChild(snapSec);

    const obsSec = makeSection('Observed BDD Checks & Freshness');
    const gate = ev.gate_evidence;
    const gateLabel = gate.receipt
      ? `${gate.receipt.hop} ${gate.receipt.stage} (${gate.freshness})`
      : `none (${gate.freshness})`;
    obsSec.appendChild(textEl('div', `Gate receipt: ${gateLabel}`, `evidence-badge badge-${gate.freshness}`));

    if (ev.collections.length === 0) {
      obsSec.appendChild(textEl('p', 'No collected scorecard receipts.', 'evidence-meta'));
    } else {
      for (const c of ev.collections) {
        const card = document.createElement('div');
        card.className = 'evidence-card';
        const exitPart = c.exit_code === null ? 'no exit' : `exit ${c.exit_code}`;
        const truncPart = c.truncated ? ' • truncated' : '';
        card.appendChild(
          textEl('div', `${c.kind} [${c.status}] • ${exitPart} • freshness: ${c.freshness}${truncPart}`, 'evidence-line'),
        );
        if (c.changed_during_collection) {
          card.appendChild(textEl('div', 'Worktree changed during collection (stale)', 'evidence-warn'));
        }
        const snippet = String(c.stdout || c.stderr || '').slice(0, 400);
        if (snippet) {
          card.appendChild(textEl('pre', snippet, 'source-block'));
        }
        obsSec.appendChild(card);
      }
    }

    for (const m of ev.mirrored_events) {
      const failPart = m.first_fail === '-' ? '' : ` • ${m.first_fail}`;
      obsSec.appendChild(
        textEl(
          'div',
          `LOOP ${m.score} (${m.stage} ${m.slice}) • freshness: ${m.freshness} • projection only (${m.source})${failPart}`,
          'evidence-meta',
        ),
      );
    }
    root.appendChild(obsSec);
  }

  window.CanvasEvidence = { render };
})();
