# TenantCluster modular storage integration

## Intent

Make a normal new TenantCluster capable of receiving storage through native Crossplane orchestration while retaining storage identity across compute loss. This is a reviewable implementation of the validated disposable architecture, not a migration of existing clusters. No tenant instances, credentials, or live bootstrap trust are committed.

## Ownership and ordering

- **TenantCluster** is the orchestration contract. It composes a TenantCompute with the same name in the same management namespace, and (optionally) references an independently declared TenantStorage via immutable `spec.storageRef`. Its storage profiles own cluster-specific delivery only; it never owns TenantStorage.
- **TenantCompute** owns the existing CAPI ClusterClass-based Cluster, Kamaji control plane, worker machines, and management/shared SAN IPAM. Its interface and CAPI condition reporting reuse the original compute-only composition. Do not migrate an existing directly-owned CAPI Cluster by changing composition ownership: the wrapper rejects that legacy observed resource. Verify no existing TenantClusters need migration before rollout.
- **TenantStorage** is declared by the platform operator in `platform-tenant-storage`, bound to one stable TenantCluster name. It owns the TrueNAS-specific encrypted Workspace, state backend identity, Transit key, dataset hierarchy/quota, and OpenBao driver credential. Future application credentials should have separate integration-specific state, not share this Workspace. A storage-enabled TenantCluster must be in the same namespace. A TenantCluster without storageRef still provisions compute with its own deletion guard.
- Flux establishes TenantCompute before the TenantCluster wrapper. The separate storage API stage depends on the existing Crossplane, OpenBao and ESO configuration APIs. No storage instances are in Git. Its readiness is not a prerequisite for a compute-only tenant. Retain the storage stage/namespaces during rollback; do not prune a data-bearing API or XR.
- For storage, Crossplane creates a non-exportable Transit key, exact runtime and reader policies, short-lived token role, management ESO generator/session, and then the encrypted OpenTofu Workspace. The backend lives in `platform-tenant-storage-state` with a stable suffix. OpenTofu provisions TrueNAS identities/datasets and writes only the driver credential to the exact OpenBao KV path. No management CSI connection Secret or plaintext state/plan is created. Runtime tokens are regenerated, not backed up.
- For an attached cluster, the Workspace validates the actual TC → Compute → CAPI ownership chain and the TC's storageRef before configuring Kubernetes auth for that CAPI UID and API endpoint. Only its CA certificate is injected via SecretKeyRef, not via a function payload. Changing the CAPI UID replaces auth trust; explicit detachment removes it while retaining storage. Verify auth removal before deleting compute.
- The baseline Sveltos SAN policy must be valid before the tenant access ACL profile deploys. The wrapper observes actual owned SAN and ACL ClusterSummaries; all TenantClusters report security readiness and do not become Ready before this baseline. For attached storage it then progresses protected CSI namespace/base RBAC, ESO, SecretStore/ExternalSecret readiness, and CSI. It keeps observed profiles desired during dependency regressions and preserves the prior CSI spec if auth is unavailable. Storage readiness requires the current cluster identity, credential and all four owned Summary features.
- NFS exports use the existing shared SAN CIDR (no dedicated pools or per-worker IPs). A platform-managed CiliumClusterwideNetworkPolicy denies workload endpoint egress to the entire SAN while leaving default-deny unchanged. Node-side CSI connectivity stays available. The baseline applies even to compute-only tenants, since workloads must not reach other SAN nodes or storage. Tenant ACLs/Kyverno prohibit hostNetwork, privileged/inline-NFS access and changes to protected platform policies. Verify datapath denial as well as policy Valid; a valid policy is not itself proof of packet enforcement.

## Independent deletion protection

Use native Crossplane namespaced `Usage` resources, separately declared and **not owned by either XR**. A guard is ready only when it matches the XR kind/name, is not deleting or owned, does not replay deletion, reports Ready, and the protected XR has Crossplane's in-use label. The compositions create no initial compute or storage resources without their respective ready guard. Removing a guard does not remove already composed resources; it merely allows a subsequent explicit XR deletion. Removing the TC guard does not unlock the TS.

Declare the XRs plus the two guard objects in the trusted management namespace. Example guard definitions (names shown only to illustrate the contract; not applied by this repository):

```yaml
apiVersion: protection.crossplane.io/v1beta1
kind: Usage
metadata:
  name: example-tenant-tenantcluster-guard
  namespace: platform-tenant-storage
spec:
  of:
    apiVersion: platform.sbrtech.xyz/v1alpha1
    kind: TenantCluster
    resourceRef:
      name: example-tenant
  reason: Protect tenant compute lifecycle from accidental deletion
  replayDeletion: false
---
apiVersion: protection.crossplane.io/v1beta1
kind: Usage
metadata:
  name: example-storage-tenantstorage-guard
  namespace: platform-tenant-storage
spec:
  of:
    apiVersion: platform.sbrtech.xyz/v1alpha1
    kind: TenantStorage
    resourceRef:
      name: example-storage
  reason: Protect durable tenant data from accidental deletion
  replayDeletion: false
```

The operator must verify both guards are Ready and deletion dry-runs are rejected before tenant admission. Keep guards outside the same prune/deletion wave as the XRs. Do not grant tenant identities management-plane access to Usage or either XR. This prevents accidental XR deletion; it is not protection against privileged administrators deleting underlying resources directly.

## Lifecycle and recovery

- **Worker replacement:** use normal CAPI replacement/drain; keep Kamaji/control plane and Kubernetes PV/PVC objects. Reserve enough management IPs and surge capacity for replacement. A single worker may need a temporary second worker because the Kyverno PDB otherwise blocks drain; do not bypass it.
- **Clean compute rebuild/retirement:** detach TenantStorage, wait for current Workspace reconciliation and verify former JWT/session denial. With separately approved compute retirement, remove only the TC guard and then TC; nested Compute/CAPI and cluster-specific add-ons disappear. Keep TS, TS guard, Workspace/state/key/KV and datasets. Recreate the TC and its guard with the same name/reference, attach storage, and verify fresh auth, ESO and CSI. The rehearsal recovered one retained PVC manually via an exact, trusted volumeHandle and prebound claim. Bulk claim/volume inventory and automated restore are future work. After compromise, quarantine/evaluate retained data before restoring it.
- **Credential rotation:** stages A → OverlapB → B → OverlapA → A. The overlap creates a replacement key, publishes it while retaining the previous key, then ESO and CSI roll. Verify fresh ESO value, CSI Pod rollout and a new PVC/read-write before explicitly authorizing retirement of the old key. State/plan encryption remains enforced. The transition guard prevents skipping overlap, not premature retirement after an unhealthy rollout.
- **Storage destruction:** separate explicit authorization, not TC deletion or ordinary rollback. Drain/remove claims, determine backup/retention, detach and revoke access, review a native destroy plan for the exact storage identity, then release TS protection. The durable Workspace and key have no Delete management policy; data-bearing resources have prevent_destroy. This commit intentionally does not automate irreversible destruction or key deletion.
- **Residual risk:** TrueNAS CSI has method-wide API permissions; a compromised CSI key can reach other dataset metadata, and a compromised node lies outside Cilium's workload boundary. Do not claim driver/node compromise isolation. OpenBao HA/failover and this residual risk require acceptance/mitigation before real workload migration.

## Operator bootstrap (reviewed, not run)

The `storage-controller` and `storage-token-issuer` policies describe initial management trust in OpenBao's platform namespace. Bind narrowly to the existing trusted provider-vault-config service account and dedicated storage-token-issuer service account, with correct management API audience, bounded TTL and no default policy. The short-lived Workspace role authorizes only its key, KV path and Kubernetes-auth configuration; the issuer may request only the named storage runtime roles. The permanent policies include the exact client self-lookup and mount metadata/tune reads needed by pinned clients during the rehearsal.

Policy/role-writing is administrative authority even with prefixes. Review that trust and the use of the shared management provider runtime before enabling, and validate positive/negative permissions with native providers. The management-owned `truenas-storage-issuer` Secret (username/api-key) must be provided out-of-band through the approved secret store; do not use a proof or root credential. Neither these roles nor an issuer Secret are created by this PR.

## Verification and rollout gates

The disposable rehearsal proved two tenants, native encrypted Workspace plus OpenBao/ESO/CSI, shared SAN deny with PVC read/write still working, separate native deletion guards, worker replacement and clean compute rebuild with retained storage. The permanent code is a separate revision; local native Crossplane 2.4.2 renders passed the guarded/unguarded lifecycle, owned-CAPI attachment, wrong-owner/detach, SAN/ACL readiness, staged CSI, dependency-regression, and legacy-ownership rejection cases. Kustomize builds and HCL parsing passed. A disposable local OpenBao 2.7.4 API exercise using the actual policies verified scoped controller key/policy/token-role creation, issuer token minting, runtime wrap/unwrap, KV access, mount/tune reads and detachment, and representative unrelated-path denials. These establish composition and policy behavior, not deployment. The proof used preconfigured temporary bootstrap roles, so dynamic permanent controller policy/role provisioning must be verified before real use. Before merging: review the API contracts, SAN→ACL dependency, bootstrap scope and rollback; check no existing directly-owned TC would be migrated. After separately approved merge/bootstrap: validate the exact standard XRDs with a disposable tenant, including actual Usage labels, ordering and Cilium datapath, controller permission/schema/auth, retained state and PVC read/write, rotation/detach/reattach, negative access and cleanup. No live application, merge or reconciliation was performed for this change.

## Version-specific sources

- [Crossplane 2.4.2 composition runtime](https://github.com/crossplane/crossplane/blob/v2.4.2/internal/controller/apiextensions/composite/composition_functions.go), [go-templating 0.13.0 extra resources](https://github.com/crossplane-contrib/function-go-templating/tree/v0.13.0), [provider-opentofu 1.1.11](https://github.com/upbound/provider-opentofu/tree/v1.1.11), [OpenTofu 1.10.0 encryption](https://github.com/opentofu/opentofu/blob/v1.10.0/website/docs/language/state/encryption.mdx), [provider-vault 4.1.2 resources](https://github.com/upbound/provider-vault/tree/v4.1.2/examples-generated/namespaced).
- [Sveltos 1.16.0 readiness source](https://github.com/projectsveltos/addon-controller/blob/v1.16.0/controllers/profile_utils.go), [summary naming](https://github.com/projectsveltos/addon-controller/blob/v1.16.0/lib/clusterops/clustersummary.go), [ESO 3.0.0 chart](https://github.com/external-secrets/external-secrets/tree/v3.0.0/deploy/charts/external-secrets), [cert-controller default RBAC](https://github.com/external-secrets/external-secrets/blob/v3.0.0/deploy/charts/external-secrets/templates/cert-controller-rbac.yaml), [TrueNAS CSI 1.4.0 parameters](https://github.com/truenas/truenas-csi/tree/v1.4.0), [in-cluster IPAM v1.1.1](https://github.com/kubernetes-sigs/cluster-api-ipam-provider-in-cluster/tree/v1.1.1).
- [Crossplane 2.4 Usage protection](https://docs.crossplane.io/v2.4/managed-resources/usages/), [2.4.2 Usage controller](https://github.com/crossplane/crossplane/blob/v2.4.2/internal/controller/protection/usage/reconciler.go), [Sveltos 1.16.0 health API](https://github.com/projectsveltos/libsveltos/blob/v1.16.0/api/v1beta1/common_types.go), [Cilium 1.20.2 policy API](https://github.com/cilium/cilium/blob/v1.20.2/pkg/policy/api/rule.go).
