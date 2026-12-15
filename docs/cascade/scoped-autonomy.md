# Scoped autonomy (opt-in)

A maintainer grants **one draft PR** a goal, allowed final paths, a changed-file budget, an expiry and executable invariants. The agent iterates in its normal sandbox and commits ordinary product code to that PR without a signature at each hop. It does not use, edit, or weaken the classic signed cascade. Keep the classic hop idle for this lane. A grant is not permission to deploy, push to main, widen sandbox permissions, or avoid normal GitHub review rules. The plugin does not merge.

Before asking, run `bdd autonomy inventory --base <full-trusted-base-sha>` (or `bash tests/autonomy.sh inventory ...`) and read the accepted brief/scope. Pass the goal, path scope and existing law IDs into any delegated task. Ask only when a required decision is missing, ambiguous or clashes; AI can draft check proposals but cannot authorize exceptions. Existing D# declarations remain in the envelope and law shards and are **not** repeated in the new grant.

1. Open a same-repository draft PR. In a separate maintainer-reviewed change to the protected base branch, set `.bdd/autonomy.json` and add trusted scripts under `.bdd/checks/`. Rebase the draft onto that base. Do not check the grant into the draft PR. If the goal, scope or test is wrong, amend the grant through the same maintainer-owned channel.
2. Register [the reusable workflow](../../.github/workflows/scoped-autonomy.yml) as a **required workflow** in a ruleset outside the candidate PR's control, pinned to the pack commit you trust. Do not rely on the name of a check that any PR-local workflow can publish. A minimal caller is below; setting it up alone does not configure GitHub's required-workflow rules. GitHub documents required workflows as organization/enterprise rules. For personal repositories without this control, keep human review or an externally trusted check and do not treat this as an independent merge authorization. Merge queues are not wired by this template. Protect updates to `.bdd/**`, the installed verifier, and the calling workflow with separate review. Keep up-to-date branches or use a trusted equivalent that checks the exact merge candidate. Do not give the builder bypass access. The installed verifier must already be on the base branch. Fork PRs are not supported by this workflow.

   ```yaml
   name: Verify the scoped PR
   on: pull_request
   permissions:
     contents: read
   jobs:
     verify:
       uses: kadaluarsa/barbaric-driven-development/.github/workflows/scoped-autonomy.yml@<reviewed-full-pack-commit-sha>
   ```

3. Tell the agent the draft PR number. It can inspect the scope with `bdd autonomy plan --base <full-base-sha> --head <full-tip-sha> --pr 42` (or `bash tests/autonomy.sh plan ...`), after its first in-scope commit. `PLAN_ONLY` does **not** mean tests ran. The agent should drive tests and fixes until the independent check passes or it reaches a scope conflict or real blocker. It must not fabricate a verdict or use the legacy permission-skipping launcher. Keep working branches and ordinary test runs in a sandbox. This gate validates the final commit diff, not each intermediate edit or tool call.
4. The verifier evaluates the exact base and candidate SHAs from the GitHub event. It stages the candidate separately, rejects changes outside the exact grant and runs inherited D# check commands (the canonical reader rejects duplicate/invalid/incomplete laws) and any extra approved scripts in separate read-only, network-disabled containers with no passed secrets. The image must contain `/bin/sh` and required dependencies and is pinned by digest. Local `gate` needs that image preloaded; it will not fall back to executing on the host. Currently the snapshot has strict portable paths, at most 5,000 files/100 MiB, and no symlinks or submodules. Checks should evaluate observable behavior rather than trust output the candidate generates. Their working directory is `/candidate` and scratch space is `/tmp`. Exit 0 of a trusted check means that invariant passed; nonzero and timeout refuse the gate. An empty `checks` list is valid when the base already provides executable D# laws. This lane executes the canonical check commands against the candidate; it does not reinterpret test failure in a red twin as proof. Continue qualifying red twins separately in the protected law-authoring workflow. If the existing check needs dependencies, put them in the reviewed image; if a law is vague or conflicts, stop. Only the trusted required workflow is authoritative. Local output is not evidence of GitHub enforcement.

Example protected-base policy (replace the sample image digest with a real reviewed image):

```json
{
  "version": 1,
  "grants": {
    "42": {
      "goal": "Synchronize offline attendance without duplicate records",
      "expires": "2027-01-15T00:00:00Z",
      "paths": ["src/attendance/", "app/attendance.py"],
      "max_files": 15,
      "image": "python@sha256:0000000000000000000000000000000000000000000000000000000000000000",
      "checks": [
        {"id": "one-record-per-event", "script": ".bdd/checks/offline-sync.sh", "timeout_seconds": 60}
      ]
    }
  }
}
```

Directory scopes end in a slash; there are no globs. Put release/build controls behind separate review as appropriate for your repo. Missing grant, missing history, stale base, empty diff, protected path, invalid invariant or failed check stop the run. Review security of the CI runner separately: a container is defense in depth, not a substitute for an isolated ephemeral runner and narrow credentials.
