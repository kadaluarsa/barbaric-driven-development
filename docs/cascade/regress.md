# Regression suite — accepted slices' tests

> ⚙️ **MACHINE-READ FILE.** Read by `tests/regress.sh`, the merge gate (`bash tests/barbar.sh merge`) and CI.
> 🤖 **AGENT:** `bash tests/goal.sh reset` (start of every EXECUTE hop) and `bash tests/goal.sh carry-out` add lines
> here. You may add a line; you may never remove or change one.
> 🧑 **HUMAN:** Removing or changing a line is yours to sign (`bash tests/sign.sh`), or retire a line already removed
> on a branch with `- REGRESS_RETIRED: <line> — <reason>` in the envelope's Locked decisions.

When a slice is accepted, its tests stop running in every later hop's loop and run here instead: at the merge gate
and in CI on every pull request. Only lines starting at column 0 are read; the examples below are indented.

    REGRESS: bash tests/ac/checkout.sh                          a line run by the gate and CI
    REGRESS: xcodebuild test -scheme App -quiet # gate-only     skipped in CI (a Linux runner), run at the merge gate

Lines are grouped under `### <slice>` headings by carry-out; the headings carry no meaning to the checks. See
USAGE.md §B17.

### t77-goal-hygiene
REGRESS: bash tests/ac/t77_goal_hygiene.sh

### t78-carry-out
REGRESS: bash tests/ac/t78_carry_out.sh

### t79-zero-test-guard
REGRESS: bash tests/ac/t79_zero_test_guard.sh

### t80-carry-matching
REGRESS: bash tests/ac/t80_carry_matching.sh

### t81-autopilot-edge-envelope
REGRESS: bash tests/ac/t81_autopilot_edge_envelope.sh

### t82-task-routing
REGRESS: bash tests/ac/t82_task_routing.sh

### codex-compatibility
REGRESS: bash tests/ac/codex_compatibility.sh

### t84-progress-watchdog
REGRESS: bash tests/ac/t84_progress_watchdog.sh

### t85-recall-index
REGRESS: bash tests/ac/t85_recall_index.sh

### t83-work-routing-portability
REGRESS: bash tests/ac/t83_work_routing_portability.sh

### t87-autopilot-list-retire
REGRESS: bash tests/ac/t87_autopilot_list_retire.sh

### t89-frozen-oracle
REGRESS: bash tests/ac/t89_frozen_oracle.sh

### t90-provenance-switch-audit
REGRESS: bash tests/ac/t90_provenance_switch_audit.sh

### t91-scorecard-routing
REGRESS: bash tests/ac/t91_scorecard_routing.sh

### t93-adaptive-effort-routing
REGRESS: bash tests/ac/t93_adaptive_effort_routing.sh
REGRESS: python3 -B tests/ac/t93_effort_input_edges.py
REGRESS: bash tests/ac/t67_envelope_shards.sh

### t96-install-repairs
REGRESS: T96_FAST=1 bash tests/ac/t96_install_repairs.sh

### t97-self-check-gate
REGRESS: bash tests/ac/t97_self_check_gate.sh

### t99-gate-timeout
REGRESS: bash tests/ac/t99_gate_timeout.sh

### t101-goal-verdict-cache
REGRESS: bash tests/ac/t101_goal_verdict_cache.sh

### t102-doc-disclosure
REGRESS: bash tests/ac/t102_doc_disclosure.sh

### t103-log-source
REGRESS: bash tests/ac/t103_log_source.sh

### t104-pattern-report
REGRESS: bash tests/ac/t104_pattern_report.sh

### t106-lessons
REGRESS: bash tests/ac/t106_lessons.sh

### t107-lesson-recall
REGRESS: bash tests/ac/t107_lesson_recall.sh

### t105-question-not-a-hop
REGRESS: bash tests/ac/t105_question_not_a_hop.sh

### t108-work-in-flight
REGRESS: bash tests/ac/t108_work_in_flight.sh

### t109-oracle-strength
REGRESS: bash tests/ac/t109_oracle_strength.sh
REGRESS: bash tests/mutants.sh

### t110-lesson-escalation
REGRESS: bash tests/ac/t110_lesson_escalation.sh

### t111-canvas-session-bridge
REGRESS: bash tests/ac/t111_canvas_session_bridge.sh

### t112-canvas-review
REGRESS: bash tests/ac/t112_canvas_review.sh

### t113-canvas-hardening
REGRESS: bash tests/ac/t113_canvas_hardening.sh

### t114-canvas-evidence
REGRESS: bash tests/ac/t114_canvas_evidence.sh

### t115-canvas-editor
REGRESS: bash tests/ac/t115_canvas_editor.sh

### t116-canvas-capture
REGRESS: bash tests/ac/t116_canvas_capture.sh

### audit
REGRESS: bash tests/ac/t116_stage10_punch.sh
REGRESS: bash tests/ac/t120_stage10_punch.sh

### t117-canvas-state-ignore
REGRESS: bash tests/ac/t117_canvas_state_ignore.sh

### t118-canvas-entry-points
REGRESS: bash tests/ac/t118_canvas_entry_points.sh

### t119-canvas-reentry
REGRESS: bash tests/ac/t119_canvas_reentry.sh

### t120-canvas-spec-publish
REGRESS: bash tests/ac/t120_canvas_spec_publish.sh

### t121-ci-speed
REGRESS: bash tests/ac/t121_ci_speed.sh

### t125-workflow-yaml
REGRESS: bash tests/ac/t125_workflow_yaml.sh

### t128-gradle-runner-cold
REGRESS: bash tests/ac/t128_gradle_runner_cold.sh

### t126-brief-line-wrap
REGRESS: bash tests/ac/t126_brief_line_wrap.sh

### t127-suite-cost-line
REGRESS: bash tests/ac/t127_suite_cost_line.sh

### t129-ci-network-retry
REGRESS: bash tests/ac/t129_ci_network_retry.sh

### t131-gate-pre-edge-hop
REGRESS: bash tests/ac/t131_gate_pre_edge_hop.sh

### t130-autopilot-sendback
REGRESS: bash tests/ac/t130_autopilot_sendback.sh

### t132-regress-dup-mutants
REGRESS: bash tests/ac/t132_regress_dup_mutants.sh

### t133-cross-model-critic
REGRESS: bash tests/ac/t133_cross_model_critic.sh
REGRESS: bash tests/ac/t57_spec_critic.sh

### t134-scope-drift-gate
REGRESS: bash tests/ac/t134_scope_drift_gate.sh

### t135-law-twin-breadth
REGRESS: bash tests/ac/t135_law_twin_breadth.sh
REGRESS: bash tests/ac/t65_verdict_cache.sh
REGRESS: bash tests/ac/t66_affected_laws.sh
REGRESS: bash tests/ac/t68_law_retirement.sh
REGRESS: bash tests/ac/t69_gradle_tuning.sh

### t136-strict-paths
REGRESS: bash tests/ac/t136_strict_paths.sh

### t137-lesson-retire
REGRESS: bash tests/ac/t137_lesson_retire.sh

### t138-pr-law-check
REGRESS: bash tests/ac/t138_pr_law_check.sh

### t139-signed-settings
REGRESS: bash tests/ac/t139_signed_settings.sh
REGRESS: bash tests/ac/t58_divergence.sh

### t140-docs-law-paths
REGRESS: bash tests/ac/t140_docs_law_paths.sh

### t141-code-index
REGRESS: bash tests/ac/t141_code_index.sh

### t142-law-discovery-review
REGRESS: bash tests/ac/t142_discovery.sh

### t143-law-discovery-decisions
REGRESS: bash tests/ac/t143_discovery_decisions.sh

### t144-law-discovery-impact
REGRESS: bash tests/ac/t144_discovery_impact.sh

### t145-law-discovery-execution
REGRESS: bash tests/ac/t145_discovery_execution.sh

### t149-validator-runtime-telemetry
REGRESS: bash tests/ac/t149_validator_runtime_telemetry.sh

### t148-discovery-exempt-rename
REGRESS: bash tests/ac/t148_discovery_exempt_rename.sh

### t150-dependency-aware-test-selection
REGRESS: bash tests/ac/t150_dependency_aware_test_selection.sh

### t151-shadow-validation
REGRESS: bash tests/ac/t151_shadow_validation.sh

### t152-validation-escalation
REGRESS: bash tests/ac/t152_validation_escalation.sh

### t146-law-discovery-history
REGRESS: bash tests/ac/t146_law_discovery_history.sh

### t147-law-discovery-nightly
REGRESS: bash tests/ac/t147_law_discovery_nightly.sh

### t153-selective-acceptance
REGRESS: bash tests/ac/t153_selective_acceptance.sh

### t155-shadow-escalation-hardening
REGRESS: bash tests/ac/t155_shadow_escalation_hardening.sh

### unattributed
REGRESS: bash tests/ac/t156_selector_completeness_hardening.sh
