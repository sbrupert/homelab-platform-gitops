# TenantCluster modular storage integration

## Intent

Make a normal new TenantCluster capable of receiving storage through native Crossplane orchestration while retaining storage identity across compute loss. This is a reviewable implementation of the validated disposable architecture, not a migration of existing clusters. No tenant instances, credentials, or live bootstrap trust are committed.

## Ownership and ordering

- **TenantCluster** is the orchestration contract. It composes a same-name TenantCompute and defaults to provisioning an independent, same-name TenantStorage. One TenantCluster manifest is sufficient. A supplied immutable `spec.storageRef` attaches existing storage only; missing references wait without provisioning storage or compute. Its profiles own cluster-specific delivery only; it never directly owns TenantStorage.
- **TenantCompute** owns the existing CAPI ClusterClass-based Cluster, Kamaji control plane, worker machines, and management/shared SAN IPAM. Its interface and CAPI condition reporting reuse the original compute-only composition. Do not migrate an existing directly-owned CAPI Cluster by changing composition ownership: the wrapper rejects that legacy observed resource. Verify no existing TenantClusters need migration before rollout.
- **TenantStorage** is created automatically in `platform-tenants` for a new storage-enabled TenantCluster, with the same name as its associated TenantCluster; it remains independently administered after creation. Immutable `spec.storageID` is platform-admin assigned and equals the XR name in 1.0; external state, key, KV, auth and dataset identifiers derive from it, not compute UID or namespace. It owns the TrueNAS-specific encrypted Workspace, state backend identity, Transit key, dataset hierarchy/quota, and OpenBao driver credential. Future application credentials should have separate integration-specific state, not share this Workspace. All three XRs use the shared trusted management namespace; `storageRef`, when present, must match the TC name. Set `storageEnabled: false` for compute-only with its own deletion guard. An omitted reference is never permission to adopt preexisting storage: the TS creation UID annotation must match the current TC UID.
- Flux establishes the non-pruning shared `platform-tenants` namespace with TenantCompute before the TenantCluster wrapper. The storage API and namespaced provider-kubernetes Object API are established before the wrapper API, avoiding a CRD race. The storage API stage depends on existing Crossplane, OpenBao and ESO configuration APIs; this is initial platform API installation ordering, not a runtime storage dependency for a compute-only tenant once APIs exist. No storage instances are in Git. Retain the storage stage/namespaces during rollback; do not prune a data-bearing API or XR.
- For storage, Crossplane creates a non-exportable Transit key, exact runtime and reader policies, short-lived token role, management ESO generator/session, and then the encrypted OpenTofu Workspace. The backend lives in `platform-tenant-state` with a durable storage-ID-derived suffix. OpenTofu provisions TrueNAS identities/datasets and writes only the driver credential to the exact OpenBao KV path. No management CSI connection Secret or plaintext state/plan is created. Runtime tokens are regenerated, not backed up.
- For an attached cluster, the Workspace validates the actual TC → Compute → CAPI ownership chain and the TC's explicit reference or matching creation UID, storageEnabled and TC storageAccess, together with the independent TS access lock, before configuring Kubernetes auth for that CAPI UID and API endpoint. Only its CA certificate is injected via SecretKeyRef, not via a function payload. Changing the CAPI UID replaces auth trust; explicit detachment removes it while retaining storage. Verify auth removal before deleting compute.
- The baseline Sveltos SAN policy must be valid before the tenant access ACL profile deploys. The wrapper observes actual owned SAN and ACL ClusterSummaries; all TenantClusters report security readiness and do not become Ready before this baseline. For attached storage it then progresses protected CSI namespace/base RBAC, ESO, SecretStore/ExternalSecret readiness, and CSI. It keeps observed profiles desired during dependency regressions and preserves the prior CSI spec if auth is unavailable. Storage readiness requires the current cluster identity, credential and all four owned Summary features.
- NFS exports use the existing shared SAN CIDR (no dedicated pools or per-worker IPs). A platform-managed CiliumClusterwideNetworkPolicy denies workload endpoint egress to the entire SAN while leaving default-deny unchanged. Node-side CSI connectivity stays available. The baseline applies even to compute-only tenants, since workloads must not reach other SAN nodes or storage. Tenant ACLs/Kyverno prohibit hostNetwork, privileged/inline-NFS access and changes to protected platform policies. Verify datapath denial as well as policy Valid; a valid policy is not itself proof of packet enforcement.

## Resource naming and identity

The logical cluster, compute and storage XRs share a name (for example `prod-01`), not an ownership relationship. `TenantStorage.spec.clusterName` and immutable `spec.storageID` must equal that name; the optional `TenantCluster.spec.storageRef` likewise matches it. Only platform administrators can create or mutate these management objects. A future self-service boundary needs a globally unique platform-controlled external identity and tenant authorization before namespace separation; names and labels alone are not authorization.

The 1–15 character lowercase cluster instance name constraint leaves room for derived labels, including Sveltos' longest `p--<name>-truenas-csi-secret-sync-capi-<name>` (63 characters). Start with a letter, end alphanumeric. Names are rejected rather than truncated. Use the same names across different kinds when they represent the same logical component; use role/function suffixes for distinct instances.

Example resources in `platform-tenants`:

| Integration | Kind(s) | Name |
|---|---|---|
| Crossplane/CAPI | TenantCluster, TenantCompute, TenantStorage, Cluster | `prod-01` |
| Crossplane | Usage | `prod-01-cluster-guard`, `prod-01-storage-guard` |
| Kubernetes provider | Object | `prod-01-cluster-guard`, `prod-01-storage`, `prod-01-storage-guard` (last two only on new storage) |
| Kubernetes provider | ProviderConfig | `tenant-lifecycle` (shared, namespaced) |
| Sveltos | ConfigMap + Profile | `prod-01-truenas-csi-base` |
| Sveltos | Profile | `prod-01-eso` |
| Sveltos | ConfigMap + Profile | `prod-01-truenas-csi-secret-sync` |
| Sveltos | Profile | `prod-01-truenas-csi` |
| OpenBao | SecretBackendKey | `prod-01-openbao-tofu-state-truenas-csi` |
| OpenBao | AuthBackendRole | `prod-01-openbao-tofu-auth-truenas-csi` |
| OpenBao | Policy | `prod-01-openbao-tofu-runtime-truenas-csi`, `prod-01-openbao-secret-reader-truenas-csi` |
| ESO (management) | VaultDynamicSecret, ExternalSecret, Secret | `prod-01-openbao-tofu-auth-truenas-csi` |
| OpenTofu | ProviderConfig, Workspace | `prod-01-truenas-csi` |

OpenBao's actual role/key/policy names use the existing authorization prefix `tenant-storage-` and derive the remainder from immutable `storageID`. The Workspace backend suffix/external name is `tenant-storage-prod-01-truenas-csi`; the actual auth mount is `tenant-storage-prod-01-k8s`, and the driver KV path is `tenants/prod-01/driver`. This keeps the bootstrap ACLs unchanged; the per-Workspace policy grants the exact key, role and KV paths. Never broaden wildcard access for a display name. The `prod-01-eso` Profile only installs the current CSI-namespaced ESO; general tenant application secret delivery requires its own reviewed authorization design.

Composed management resources carry `platform.sbrtech.xyz/tenant-cluster` and `platform.sbrtech.xyz/integration` labels; integration-specific resources also carry `platform.sbrtech.xyz/workspace` and durable TS resources carry `platform.sbrtech.xyz/storage-id`. These are discovery labels only, not a substitute for owner references, guards or authorization.

## Independent deletion protection

Use native Crossplane namespaced `Usage` resources, created automatically but **not owned by either XR**. The composition owns namespaced provider-kubernetes `Object` wrappers with management policies `[Observe, Create]`. Their external targets (TenantStorage and Usage) have no owner reference to TC or wrapper. The provider does not update or delete them when wrappers reconcile or disappear. A guard is ready only when it matches the XR kind/name, is not deleting or owned, does not replay deletion, reports Ready, and the protected XR has Crossplane's in-use label. Initial compute and durable storage are gated on their respective guards. When attaching existing storage, its independent guard must already be ready; no replacement guard or storage is created. Releasing one guard does not release the other.

### One-manifest creation contract

Example with illustrative caller-reserved network addresses:

```yaml
apiVersion: platform.sbrtech.xyz/v1alpha1
kind: TenantCluster
metadata:
  name: prod-01
  namespace: platform-tenants
spec:
  managementIPv4Config:
    addresses: [192.0.2.10, 192.0.2.11]
    prefix: 24
    gateway: 192.0.2.1
  storageQuotaGiB: 100  # initial quota, default 100; 5–1024 GiB
```

- Default (`storageEnabled: true`, no `storageRef`): independently create TS `prod-01` and two Usage targets. The TS creation UID annotation distinguishes this TC from a later same-name TC; no implicit adoption. After creation, grow quota on TS itself, not TC. The initial quota and provisioning mode are immutable on TC to prevent silent storage swaps.
- Add `storageRef: prod-01` on a new TC to reattach existing storage with that identity. Never create storage when an explicit reference is missing. Quota is ignored for an existing reference; preserve the existing TS configuration. The explicit reference must match TC name for 1.0. Keep it in the replacement manifest for repeatable rebuilds.
- `storageEnabled: false`: create only compute with its TC guard. No TS, storage guard, Workspace, or CSI profiles.
- `storageAccess: Attached` (default) requests trust for the current compute; `Detached` requests revocation while preserving data. TS `spec.access: Detached` is an independent incident lock overriding the TC request. The default-created TS allows attachment; an existing locked TS requires a deliberate unlock.
- `deletionProtection: true` (default) keeps the cluster's guard wrapper desired. After authorized retirement and verified detachment, set it false; wait for the cluster-guard Object wrapper to be deleted (the actual Usage remains), then explicitly delete only the TC Usage. This setting is not deletion itself. Never delete a TS guard or TS while its default-create TC still exists, since the create-only wrappers would recreate missing targets.

Verify both actual Usage objects are Ready and server-side deletion dry-runs are rejected before tenant admission. Do not grant tenant identities management-plane access to Usage, Object, ProviderConfig or any of these XRs. This is accidental deletion protection, not protection against privileged direct changes.

### Trusted provider boundary

provider-kubernetes v1.5.0 is pinned by multi-platform OCI digest; its SafeStart activation selects only namespaced Object. Flux installs the activation policy, provider, and established Object/ProviderConfig APIs before TC. The `tenant-lifecycle` namespaced ProviderConfig uses InjectedIdentity, not a kubeconfig Secret. The runtime disables server-side apply (`ENABLE_SERVER_SIDE_APPLY=false`): the SSA create path needs target PATCH; client-side create works with get/list/watch/create on TS and Usage only in the trusted management namespace. Update, patch and delete of those targets are not granted. Crossplane automatically grants its provider package system roles broad Secret, ConfigMap, Event and Lease access across management namespaces even with this restricted additional Role. This is an explicitly accepted trusted management-plane controller, not a tenant identity. Do not give tenants access to provider Objects or provider configuration. Revisit that trust with future self-service authorization. Retain the Object API/provider/runtime/namespace while any lifecycle wrappers exist; do not prune or uninstall as a generic rollback.

## Lifecycle and recovery

- **Worker replacement:** use normal CAPI replacement/drain; keep Kamaji/control plane and Kubernetes PV/PVC objects. Reserve enough management IPs and surge capacity for replacement. A single worker may need a temporary second worker because the Kyverno PDB otherwise blocks drain; do not bypass it.
- **Clean compute rebuild/retirement:** set TC `storageAccess: Detached`, wait for current Workspace reconciliation (TC status.storage.detachedReady true; TS storageReady true, authClusterUID empty, authReady false) and verify former JWT/session denial. Stop workloads before detachment and distinguish existing data access from auth revocation. With separately approved compute retirement set TC `deletionProtection: false`, wait for the cluster guard Object wrapper to disappear, then remove only the actual TC Usage guard and then TC; nested Compute/CAPI and cluster-specific add-ons disappear. Keep TS, TS guard, Workspace/state/key/KV and datasets. Recreate only the TC with the same name and explicit storageRef; new guard is automatic. If TS access remains Attached, trust is reestablished for the new CAPI UID automatically; a separately locked TS remains detached. Verify fresh auth, ESO and CSI. The rehearsal recovered one retained PVC manually via an exact, trusted volumeHandle and prebound claim. Bulk claim/volume inventory and automated restore are future work. After compromise, quarantine/evaluate retained data before restoring it.
- **Credential rotation:** stages A → OverlapB → B → OverlapA → A. Both keys coexist during overlap; OverlapB ↔ OverlapA allows rollback without removing either key. Follow the verification checkpoints below; the transition guard does not prove CSI adopted the new key.
- **Storage destruction:** separate explicit authorization, not TC deletion or ordinary rollback. The durable Workspace and key have no Delete management policy; data-bearing resources have prevent_destroy. Follow the separately approved native retirement procedure below. This PR does not automate irreversible destruction or key deletion.
- **Residual risk:** TrueNAS CSI has method-wide API permissions; a compromised CSI key can reach other dataset metadata, and a compromised node lies outside Cilium's workload boundary. Do not claim driver/node compromise isolation. OpenBao HA/failover and this residual risk require acceptance/mitigation before real workload migration.

## Credential rotation checkpoints

Use the native Workspace rotation state machine; no direct Secret edits or secret values in logs. During overlap both A and B keys coexist and the selected key is published to KV. Rotation is **not complete** merely because the Workspace reports Ready.

1. Confirm existing CSI and retained PVC read/write. Record the old key name/ID (metadata only), current Workspace generation, ExternalSecret refresh time and CSI Deployment/DaemonSet rollout status. Approve A → OverlapB or B → OverlapA.
2. Wait for the current Workspace generation to reconcile; confirm both API keys exist and identity/slot annotations are current. Verify ExternalSecret refreshed **after** publication, the protected Secret changed (metadata only), and CSI controller/node rollouts completed. A stale Ready condition is not evidence of adoption.
3. Use a disposable PVC to verify create, mount/read/write, expansion where supported and deletion. Use TrueNAS audit/key identity metadata where available to confirm the replacement key is used; do not extract API-key values. Check existing volume operations and absence of authentication failures.
4. Only on success and separate explicit authorization transition to B or A to retire the old key. Verify the former key is absent/revoked by exact ID, replacement continues working, encryption remains effective, and no unrelated resources changed. If overlap fails, switch to the opposite overlap stage (OverlapB → OverlapA or OverlapA → OverlapB), restoring the former active credential while retaining both keys. Repeat checkpoints 2–3; only then explicitly authorize retiring the failed key. If recovery fails, stop with both keys retained. Never advance a single-key retirement phase to get back to the former slot.

## Deliberate storage destruction (separate authorization required)

Normal compositions retain datasets, Workspace state and Transit keys; deleting a TenantCluster or releasing a TenantStorage Usage guard is not a destroy request. This native operator procedure is a proposal, not authorization or a claim that production retirement has been rehearsed with the permanent XRD. Exercise it first on specifically authorized disposable state.

1. **Identify and approve.** Record exact TS name/UID, immutable storageID, Workspace/backend identifier, retained PV/PVC-to-volume mappings, exact TrueNAS root/share/key names and current state/Transit identity. Review backup retention and restore requirements. Obtain explicit approval of the exact data to destroy. Keep TC and TS guards in place.
2. **Drain while CSI works.** Stop target workloads and unmount specific volumes. Because fast-file uses Retain, PVC deletion alone does not destroy the dataset. For explicitly approved volumes only, use the native Kubernetes PV reclaim/Delete workflow and verify exact CSI-created datasets and exports are gone. Preserve data marked retained. Inspect the exact root/NFS subtree, snapshots and replication dependencies; stop if nonempty or unexpected. Never request recursive disposal just to clear a failed finalizer.
3. **Retire trust.** Set TS access Detached, wait for the current Workspace to reconcile and verify old auth mount and login/session authorization are disabled. Keep the management issuer, generator, runtime policy, Workspace/state and Transit available. If also retiring compute, set TC storageAccess Detached and deletionProtection false, wait for the guard Object wrapper to disappear, then explicitly release the actual TC Usage guard and delete only the approved TC after verified detachment, not TS. Do not destroy storage until TC and its default-create wrappers are absent.
4. **Prepare native encrypted destroy.** Pause only the target TS reconciliation and verify the pause so it cannot recreate or overwrite its Workspace during retirement. Use the exact existing Workspace/ProviderConfig/backend; review and temporarily remove prevent_destroy only for approved resources and use native Workspace Observe/Delete-only management policies, no Create/Update. Generate and inspect a native pinned OpenTofu destroy plan against the same encrypted backend; review exact resource addresses and zero create/update, without printing state/plan values or credentials. Never substitute an empty/different backend or recreate a Workspace to force cleanup.
5. **Execute only after plan sign-off.** Delete the approved Workspace through its native provider finalizer. Verify external deletion success and exact TrueNAS dataset/share/user/group/privilege/key and driver KV metadata absence. If failure, retain TS guard, pause, Workspace/finalizers, state, issuer and encryption key; investigate and obtain approval for any changed plan. Never force-delete finalizers or bypass the provider.
6. **Retire management trust and state.** Stop the matching ESO generator/ExternalSecret issuance, revoke scoped runtime sessions and verify no further issuance; retire exact role/policies through authorized provider or OpenBao API. Confirm backend state/locks are no longer required and retention is satisfied. Never enable Transit-key deletion or destroy it while any encrypted state/plan/backup depends on it; retain the key if needed. Irreversible key disposal requires separate explicit authorization. Only after verified cleanup release TS guard and delete the paused TS; verify remaining owned Kubernetes wrappers are gone. No custom controller or blanket cleanup.

## Operator bootstrap (reviewed, not run)

The `storage-controller` and `storage-token-issuer` policies describe initial management trust in OpenBao's platform namespace. Bind narrowly to the existing trusted provider-vault-config service account and dedicated storage-token-issuer service account in `platform-tenants`, with correct management API audience, bounded TTL and no default policy. The short-lived Workspace role authorizes only its key, KV path and Kubernetes-auth configuration; the issuer may request only the named storage runtime roles. The permanent policies include the exact client self-lookup and mount metadata/tune reads needed by pinned clients during the rehearsal.

Policy/role-writing is administrative authority even with prefixes. Review that trust and the use of the shared management provider runtime before enabling, and validate positive/negative permissions with native providers. The management-owned `truenas-storage-issuer` Secret in `platform-tenants` (username/api-key) must be provided out-of-band through the approved secret store; do not use a proof or root credential. Neither these roles nor an issuer Secret are created by this PR.

## TrueNAS permission review (v25.10.5)

The appliance's unauthenticated /api/docs/current/ advertises TrueNAS API v25.10.5. The pinned CSI v1.4.0 and TrueNAS OpenTofu provider v1.4.2 sources were reviewed; no live credentials or storage data were accessed.

### Per-tenant CSI runtime identity

| Role for our NFS StorageClass | Method/use |
|---|---|
| DATASET_WRITE | create/update/expand volumes; inherits DATASET_READ for lookup/list |
| DATASET_DELETE | remove a volume whose reclaim policy authorizes deletion |
| POOL_READ | mandatory default pool validation at driver startup |
| ZFS_RESOURCE_READ | available capacity query |
| SHARING_NFS_WRITE | create/delete exports; inherits SHARING_NFS_READ for lookup |

The driver is multi-transport. v1.4.0 startup probes iSCSI portal/global basename and NVMe-oF port/global NQN even for NFS configuration; failures are explicitly nonfatal and deferred to actual protocol use. SHARING_ISCSI_GLOBAL_READ is therefore not required for the NFS data path and is removed from this proposed role. Do not grant iSCSI or NVMe write privileges or suppress denial diagnostics. Prior live proof used the old role set. Verify the narrower role against actual driver startup, capacity, NFS PVC create/read/write/expand/delete and worker replacement in the approved standard-XRD disposable proof. Review transport and snapshot privileges separately. The method-wide dataset permission limitation remains: role minimization is not dataset-level authorization.

### Management provisioning issuer (not the CSI credential)

| TrueNAS provider resource / method | Source-derived candidate atomic roles |
|---|---|
| dataset create/read/update | DATASET_WRITE (inherits DATASET_READ) |
| dataset delete, separately authorized retirement only | DATASET_DELETE |
| group and user create/read/update/delete | ACCOUNT_WRITE (inherits ACCOUNT_READ) |
| privilege create/read/update/delete | PRIVILEGE_WRITE + PRIVILEGE_READ |
| API key create/read/update/delete for another user | API_KEY_WRITE (inherits API_KEY_READ) |

The pinned provider calls these CRUD methods; routine auth/version/job polling uses the documented auth/core methods. Its SCRAM probe falls back to legacy API-key auth on failure in 25.10. The role table is a source-derived candidate, **not a verified permanent credential**. Test exact login and operations with an authorized dedicated synthetic identity before commissioning an issuer. Do not silently substitute general admin/root credentials.

The tagged 25.10.5 middleware role definition includes PRIVILEGE_WRITE in its own included-role list rather than PRIVILEGE_READ, and role expansion recursively processes included roles. This apparent release-specific role-expansion defect was identified in source, not reproduced on the appliance. Verify the candidate's login/permissions; stop and ask before any broader role workaround. No live account, role or key was created in this review.

**Issuer trust:** API_KEY_WRITE authorizes managing keys of other users, and the reviewed privilege service accepts valid role names without a per-caller role-subset check. Consequently this issuer is effectively administrative authority despite a narrower nominal method set. It is not safely tenant-delegatable. Explicitly accept this management-plane trust before provisioning. Use a dedicated noninteractive platform identity, securely provision its Secret in platform-tenants, deny tenants access, audit and rotate/revoke it independently of CSI keys. Direct unrelated-method denials do not constrain an issuer able to mint broader credentials or assign privileges. Keep this authority inside trusted management orchestration for any future self-service implementation. No issuer, API key or new appliance privileges are installed by this PR.

Sources: [CSI v1.4.0 driver startup](https://github.com/truenas/truenas-csi/blob/v1.4.0/pkg/driver/driver.go#L410-L489), [CSI storage calls](https://github.com/truenas/truenas-csi/blob/v1.4.0/pkg/client/storage.go), [CSI controller lifecycle](https://github.com/truenas/truenas-csi/blob/v1.4.0/pkg/driver/controller.go), [TrueNAS provider v1.4.2 resources](https://github.com/truenas/terraform-provider-truenas/tree/v1.4.2/internal/resources), [middleware 25.10.5 roles](https://github.com/truenas/middleware/blob/TS-25.10.5/src/middlewared/middlewared/role.py), [API-key privilege checks](https://github.com/truenas/middleware/blob/TS-25.10.5/src/middlewared/middlewared/plugins/api_key.py#L325-L343), [privilege validation](https://github.com/truenas/middleware/blob/TS-25.10.5/src/middlewared/middlewared/plugins/account_/privilege.py#L158-L213).

## Verification and rollout gates

The disposable rehearsal proved two tenants, native encrypted Workspace plus OpenBao/ESO/CSI, shared SAN deny with PVC read/write still working, separate native deletion guards, worker replacement and clean compute rebuild with retained storage. The permanent code is a separate revision; local native Crossplane 2.4.2 renders passed the guarded/unguarded lifecycle, owned-CAPI attachment, wrong-owner/detach, SAN/ACL readiness, staged CSI, dependency-regression, and legacy-ownership rejection cases. Kustomize builds and HCL parsing passed. A disposable local OpenBao 2.7.4 API exercise using the actual policies verified scoped controller key/policy/token-role creation, issuer token minting, runtime wrap/unwrap, KV access, mount/tune reads and detachment, and representative unrelated-path denials. These establish composition and policy behavior, not deployment. The proof used preconfigured temporary bootstrap roles, so dynamic permanent controller policy/role provisioning must be verified before real use. Before merging: review the one-manifest API contract, provider trust, SAN→ACL dependency, bootstrap scope and rollback; check no existing directly-owned TC would be migrated. After separately approved merge/bootstrap: validate the exact standard XRDs with a disposable tenant, including actual Usage labels, ordering and Cilium datapath, controller permission/schema/auth, retained state and PVC read/write, rotation/detach/reattach, negative access and cleanup. No live application, merge or reconciliation was performed for this change. After merging, verify the management API rejects tenant identities attempting to create/modify/delete/attach TC/TS/Usage.

### Naming revision verification

The naming revision was validated using the pinned Crossplane 2.4.2 render engine and function-go-templating 0.13.0, with synthetic fixtures outside Git. Render each of the three compositions against the function manifest and supplied observed/required-resource fixture sets:

```sh
crossplane render "$XR_FIXTURE" "$COMPOSITION" \
  control-plane/infrastructure/crossplane/functions/function-go-templating.yaml \
  --crossplane-image=xpkg.crossplane.io/crossplane/crossplane:v2.4.2 \
  --observed-resources "$OBSERVED_FIXTURES" --required-resources "$REQUIRED_FIXTURES"
```

Omit observed/required arguments for empty fixtures. Check names, namespace, exact owner UID and guard matches, stage presence/readiness, discovery labels, backend state suffix, ExternalSecret/generator/role/policy/key references, and no-Delete management policies. Test a maximum-length name, invalid/mismatched names, no guards, invalid guard, no SAN, auth regression, detach and wrong-owner. Use only an isolated Kubernetes API for schema checks: install the exact XRDs using Crossplane 2.4.2, verify generated CRDs Established, then `kubectl --kubeconfig "$DISPOSABLE_CONFIG" create --dry-run=server --validate=strict -f "$XR_FIXTURE"` and reject mutation of storageID. Confirm maximum-length summary labels are accepted. Rehearse new default storage and both guards, compute-only, missing explicit ref, rejection of implicit retained-storage adoption, explicit recreation with unchanged TS/Usage UIDs, quota preservation, TC detach and independent TS lock. Use synthetic compute/storage in local kind; verify the real downstream resources only in a separately approved disposable lab test.

Local validation passed these native render assertions, generated-CRD server-side admission (Kubernetes 1.36.4), namespace/Kustomize builds, HCL parsing, and native ESO 3.0.0 CRD dry runs for both management and tenant objects. Use the provider's native OpenBao Kubernetes auth `path` field for SecretStore; the VaultDynamicSecret generator still uses `mountPath`. Local OpenBao 2.7.4 verified unchanged bootstrap prefix ACLs with the new external names, permitted issuance/wrap/unwrap, exact KV/mount access, read-only CSI retrieval and unrelated-path denials, including the longest accepted cluster name. The rollback overlap amendment passed server-side transition validation on Crossplane 2.4.2-generated CRDs/Kubernetes 1.36.4 in both directions, rejecting single-key skips; native renders confirmed both keys retained, expected active slot and enforced state/plan encryption. These are isolated tests only; exact revised standard XRD reconciliation and workload datapath require approved live proof.

### Single-manifest contract verification

- Local ARM64 kind Kubernetes 1.36.4 with exact Crossplane 2.4.2, go-templating 0.13.0 and pinned provider-kubernetes 1.5.0: real XRD admission accepted defaults and compute-only, rejected mismatched references, storage mode/reference/quota mutations and release of protection before detach. Real revised TC composition with inert compute/storage test compositions and stub CAPI/Sveltos APIs created the independent TS and guards without accessing TrueNAS/OpenBao or provisioning a real cluster. Native Usage admission denied deletion of both XRs. The provider target Role allowed get/list/watch/create, denied update/patch/delete; its package's default Secret privilege was confirmed via authorization check (no secret values read).
- Explicit missing storage and existing unguarded storage did not launch compute; the latter only proceeded after its real independent Usage was Ready. Default-create wrapper preserved a manually increased synthetic TS quota. Normal TC retirement removed the cluster guard wrapper but retained the actual Usage until explicit release; deleting TC preserved TS and TS Usage UIDs. Omitted ref on replacement was refused; explicit same-name ref recreated TC with a new UID, retained TS/guard UIDs and quota, and no new storage wrapper.
- Native exact TenantStorage renders verified matching creation UID or explicit ref enables current CAPI UID trust; TC detach, compute-only, old creator UID without ref, and independent TS lock disable trust. Exact TC renders distinguish Detaching from Detached after Workspace reconciliation and preserve observed delivery resources. Six Kustomize builds passed.
- Cold local install with the existing OpenTofu default activation policy: only namespaced Object MRD activated; cluster-scoped Object and both ObservedObjectCollection MRDs inactive. Provider Healthy, required CRDs Established. Both disposable kind clusters removed. This proves the API/controller retention contract, not real CSI, OpenBao revocation or PVC recovery on the final standard composition. Those remain part of the separately approved live disposable acceptance test.

## Version-specific sources

- [Crossplane 2.4.2 composition runtime](https://github.com/crossplane/crossplane/blob/v2.4.2/internal/controller/apiextensions/composite/composition_functions.go), [go-templating 0.13.0 extra resources](https://github.com/crossplane-contrib/function-go-templating/tree/v0.13.0), [provider-opentofu 1.1.11](https://github.com/upbound/provider-opentofu/tree/v1.1.11), [OpenTofu 1.10.0 encryption](https://github.com/opentofu/opentofu/blob/v1.10.0/website/docs/language/state/encryption.mdx), [provider-vault 4.1.2 resources](https://github.com/upbound/provider-vault/tree/v4.1.2/examples-generated/namespaced).
- [Sveltos 1.16.0 readiness source](https://github.com/projectsveltos/addon-controller/blob/v1.16.0/controllers/profile_utils.go), [summary naming](https://github.com/projectsveltos/addon-controller/blob/v1.16.0/lib/clusterops/clustersummary.go), [ESO 3.0.0 chart](https://github.com/external-secrets/external-secrets/tree/v3.0.0/deploy/charts/external-secrets), [cert-controller default RBAC](https://github.com/external-secrets/external-secrets/blob/v3.0.0/deploy/charts/external-secrets/templates/cert-controller-rbac.yaml), [TrueNAS CSI 1.4.0 parameters](https://github.com/truenas/truenas-csi/tree/v1.4.0), [in-cluster IPAM v1.1.1](https://github.com/kubernetes-sigs/cluster-api-ipam-provider-in-cluster/tree/v1.1.1).
- [provider-kubernetes v1.5.0 release and compatibility](https://github.com/crossplane-contrib/provider-kubernetes/releases/tag/v1.5.0), [namespaced Object management policy example](https://github.com/crossplane-contrib/provider-kubernetes/blob/v1.5.0/examples/namespaced/object/policy/observe-create-update.yaml), [Crossplane provider runtime configuration](https://docs.crossplane.io/v2.4/packages/providers/).
- [Crossplane 2.4 Usage protection](https://docs.crossplane.io/v2.4/managed-resources/usages/), [2.4.2 Usage controller](https://github.com/crossplane/crossplane/blob/v2.4.2/internal/controller/protection/usage/reconciler.go), [Sveltos 1.16.0 health API](https://github.com/projectsveltos/libsveltos/blob/v1.16.0/api/v1beta1/common_types.go), [Cilium 1.20.2 policy API](https://github.com/cilium/cilium/blob/v1.20.2/pkg/policy/api/rule.go).

- [Kubernetes CEL validation](https://kubernetes.io/docs/tasks/extend-kubernetes/custom-resources/custom-resource-definitions/#validation-rules), [labels](https://kubernetes.io/docs/concepts/overview/working-with-objects/labels/), [Crossplane 2.4 external identifiers](https://docs.crossplane.io/v2.4/managed-resources/managed-resources/), [OpenBao policy matching](https://openbao.org/docs/concepts/policies/), [ESO 3.0.0 OpenBaoKubernetesAuth schema](https://external-secrets.io/v3.0.0/api/spec/#openbaokubernetesauth).
