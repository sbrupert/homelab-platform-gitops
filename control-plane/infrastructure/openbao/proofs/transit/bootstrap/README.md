# Disposable OpenTofu Transit proof: independent operator bootstrap

This proof provisions only a synthetic terraform_data object. Core OpenBao mounts and
recovery remain independent of Workspace state. The operator owns privileged OpenBao
trust; no operator token or unseal shares enter Git, Kubernetes Secrets, or an agent
environment. The configuration identity cannot write its own role or policy.

## Before enabling the proof

Review and merge the corresponding manifests. Verify the ESO HelmRelease is healthy,
existing stores are healthy, the retained platform mounts are Ready/Synced, and the
dedicated proof service account and RoleBinding exist. The prerequisites Kustomization
may report Progressing while the independent operator bootstrap is pending; no unrelated
Flux Kustomization depends on the proof.

In a trusted interactive operator session, sign in using an appropriate privileged token
at the canonical private TLS endpoint and select the **platform** namespace. Check
whether the synthetic key, the two named policies, the Kubernetes role, or token role
already exist; if any do, inspect metadata and stop for explicit adoption review.
Never blindly overwrite a pre-existing secret, key or role. Confirm the existing
config-controller policy matches the foundation [policy](../../../config/bootstrap/config-controller.hcl)
before extending; retain all prior permissions, and do not replace an unrelated edit.

## Configure initial trust

Use the files in this folder as the nonsecret source of truth. In a trusted shell on a
checkout of the reviewed revision, with `BAO_NAMESPACE=platform` and secure operator
authentication (neither credentials in command history nor output), from this directory:

```sh
cat ../../../config/bootstrap/config-controller.hcl config-controller-key-extension.hcl |
  bao policy write config-controller -
bao policy write workspace-proof-runtime runtime.hcl
bao policy write workspace-proof-issuer issuer.hcl
bao write auth/token/roles/workspace-proof-01 @token-role.json
bao write auth/management/role/workspace-proof-issuer @kubernetes-role.json
```

Equivalent web UI: append the exact key extension to the existing config-controller
ACL policy; create the runtime and issuer ACL policies from their respective files;
create the token role and management Kubernetes role with the supplied JSON fields.
Use the UI's API console for endpoints without a form if supported, or the CLI. The
management auth mount already exists. Do not create the Transit key manually.

The ESO issuer may request only the named token role. That role emits an orphan,
nonrenewable service token with just the runtime policy, at most one hour, without the
default policy. The ExternalSecret refreshes every ten minutes and templates only
BAO_TOKEN. The resulting session Secret is excluded from Velero (regenerated after
restore). The runner authenticates to the canonical endpoint using trusted TLS and
this namespaced Secret reference. Neither identity can export or delete the key.

## Validation and cleanup

Let Flux reconcile normally: key Ready/Synced, ExternalSecret Ready and Secret exists,
then Workspace Ready/Synced. Verify token replacement and expiry via metadata only,
encryption envelopes for the synthetic remote state and plan, unaffected ESO stores
and management services, and normal backup coverage of ciphertext and OpenBao's
Raft storage. Do not perform a live Raft restore, log tokens, or inspect production
state. A normal plan with no changes may keep previously encrypted state unchanged.
Older Transit versions must remain available for retained backups.

A failed proof must not cause pruning, key deletion, a broad token, plaintext fallback
or shared-provider mutation. Stop and review. The proof Kustomizations orphan resources
on removal and the managed resources omit Delete: test the retained lifecycle without
allowing accidental deletion. Once verification passes and disposable cleanup is
authorized, deliberately retire the entire synthetic test:

1. Suspend the proof stages through Git and wait for reconciliation to stop. Verify
   the exact proof names, no other dependents, and that the proof never held real data.
2. Remove the Workspace, ExternalSecret and generator; disable only proof issuance,
   revoke proof tokens, and remove the proof Kubernetes/token roles and policies.
3. Delete both synthetic backend state Secrets and the proof Kubernetes resources.
   Remove the key MR before changing its OpenBao key configuration. The operator
   enables deletion on **only** `platform/transit/keys/workspace-proof-01` and deletes
   that specific key. The controller remains unable to enable deletion.
4. Restore the baseline config-controller policy without disturbing core mounts.
   Remove all proof-specific Git manifests and verify no proof objects or active
   credentials remain. Keep the ESO TokenRequest narrowing and core OpenBao configuration.

Synthetic state/key retirement is intentional; there is no requirement to keep the
test recoverable until backup expiration. An older cluster backup may contain the
now-retired synthetic ciphertext or auth metadata; do not restore or reuse them.
This exception applies only to the disposable proof. Preserve actual Workspace keys
and state versions for the lifetime of their retained backups. Never delete the
platform namespace, Transit mount, unrelated state, or backup archives.

No actual workload or production secret is part of this proof.
