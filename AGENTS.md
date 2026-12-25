# Homelab Platform GitOps working agreement

## Before starting
- Read the active ticket, relevant manifests and repository notes, and the applicable Base Camp decisions and runbooks.
- Git is the source of truth for the desired state Flux is configured to reconcile. Base Camp records the agreed architecture, why it should work that way, and how to operate it. Distinguish agreed decisions from proposals. Live state shows what is running; compare it to the revision Flux last successfully applied for the affected resources, not just the latest commit. A pending rollout alone is not drift.
- Flag discrepancies early. Cite the relevant Base Camp note, Git path and revision, and live evidence if available. Explain the impact and recommend a plan. If a note repeats a stale implementation detail and the design still holds, propose correcting the note or linking to Git. If Git departs from an agreed design, propose correcting Git or getting explicit approval to change the design or document an exception. Do not silently rewrite either source to match the other.
- Update affected Base Camp notes as part of the same ticket when agreed architecture, a safety boundary, or an operational or recovery runbook changes. Link to manifests for routine configuration details rather than duplicating them.
- Keep the private Homelab Platform GitHub Project as the work queue. Use private draft cards throughout planning and execution. Create a public repository issue only for an explicitly approved, deliberately public purpose; sanitize it before publication. Include why the work matters, scope and exclusions, dependencies, acceptance evidence, and rollback where relevant. Use the GitHub connector first; use an authorized CLI fallback only if the connector cannot do the job. Never put secrets in tickets, commits or PRs. Keep private operational details out of public material.

## Work and review
- Keep one implementation ticket in flight at a time. Keep each change small enough to review, and tie its diff or PR to the private board ticket. Preserve unrelated local work. Report what changed, what was tested, what remains unverified, and how to back out.
- Start with read-only discovery and local validation. An approved, explicitly assigned implementation ticket authorizes committing changes within its scope, pushing a feature branch, and opening a PR for review without a separate approval. Direct pushes to main require explicit approval. Except for the narrowly defined rollback authority below, get Steven's explicit approval before merging a PR or any action that can change live state, including triggering a reconciliation. Do not bypass GitOps or read secret values. Stop and ask before touching persistent data, credentials, or shared infrastructure, or if live state differs from the plan. Do not improvise rollback.
- Rollback authority: follow an explicitly approved, ticket-specific rollback plan and its triggers first. Without one, if only the changed deployment is unhealthy, stop and ask. If the change demonstrably disrupts an existing service or other workloads, promptly notify Steven and revert only the offending Git change through the normal GitOps path when the revert is exact and demonstrably safe, requires no additional recovery or cleanup, and does not risk persistent data, credentials, shared infrastructure, or unrelated changes. Never bypass branch protections or approval controls. If any prerequisite is uncertain, stop, capture evidence, and ask. After any authorized rollback, verify Flux applied the revert revision and the affected service recovered; record evidence and report the outcome.
- The management cluster runs platform services only. Application workloads belong on tenant clusters. Prove the existing TenantCluster path with a disposable tenant before moving workloads; don't treat a ready cluster as proof that storage, recovery, or workload delivery works.

## Verification
- Keep implementation, approval requests, deployment, and verification within In Progress. After an approved deployment, verify the intended revision reconciled, the affected service is healthy, and the ticket's acceptance checks pass. A merge, generic Ready signal, or a green CI run alone is not done. Link the evidence on the private ticket. If a check fails or input is needed, keep it In Progress, record the blocker and reach out to Steven. Move the ticket to Final Review only once the outcome and evidence are ready for Steven's sign-off. Only Steven's acceptance makes it Done; return it to In Progress if changes are needed.

## Platform standards

- OpenBao is the source of truth for platform credentials. Encrypt OpenTofu state using OpenBao Transit. Treat state, plans and backups containing credentials as sensitive, and verify recovery coverage.
- Treat tenant-side platform isolation as acceptance criteria for every platform component: protect its namespaces, identities, and resources with RBAC and Kyverno before tenant access; apply network policy where needed. Verify denied tenant access and allowed platform operation. Track the detailed standard in Base Camp.
- For new or substantially revised Homelab design notes in Base Camp, add a short `Intent` section near the top: what the note is for and, when useful, what is out of scope. Use `Systems/Homelab/TenantCluster Security Standard.md` as an example. Do not backfill old notes or open cleanup tickets just to add this heading.
- Use official production guidance for the component versions being deployed. Preserve approved platform decisions and constraints. When guidance conflicts or a new exception is needed, cite the guidance, explain the tradeoff and propose a mitigation; get Steven's approval before deviating. Record approved exceptions with the change.
## Board workflow

- Backlog: ideas and future work.
- Ready for Review: scope is ready for Steven's approval.
- Todo: scope approved by Steven; eligible for execution only when explicitly assigned. A status change is not a start instruction or approval for live changes.
- In Progress: one active implementation at a time, including approvals, deployment and verification. Stay here for blockers and reach out to Steven when his input is needed.
- Final Review: verified outcome and evidence ready for Steven to review.
- Done: accepted by Steven and closed.
