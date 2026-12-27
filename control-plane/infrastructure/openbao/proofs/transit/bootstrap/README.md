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
on removal and the managed resources omit Delete. For approved cleanup, suspend the
proof stages through Git first, remove synthetic Workspace and issuer/generator,
disable only the proof issuance and revoke proof tokens, retain the key and encrypted
state until backup retention permits explicit retirement, and review restoration of the
baseline config-controller policy without disturbing core mounts. Never delete the
platform namespace or Transit mount. Existing ESO token-request narrowing is a
separate enduring security setting; changing it back requires review.

No actual workload or production secret is part of this proof.
