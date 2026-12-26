# OpenBao platform configuration bootstrap

The OpenBao runtime must already be initialized, unsealed, and backed up.
This directory is deliberately **not** a Flux Kustomization. The operator
establishes the minimal independent trust anchor; Crossplane then reconciles
the core mounts from `../resources`. No bootstrap credential is stored in
Kubernetes or Git. No OpenTofu state is needed to configure OpenBao.

## Before merging

In an authenticated operator CLI session using the existing trusted HTTPS
endpoint, inspect the namespace list:

```sh
unset BAO_NAMESPACE
bao namespace list
```

For an existing `platform/` namespace, inspect only engine/auth/policy
metadata (`BAO_NAMESPACE=platform bao secrets list`,
`bao auth list`, and `bao policy list` with the same namespace).
If any intended names already exist, stop: confirm ownership, type and
identity, and use an approved Observe-only adoption before enabling
Create/Update. Do not recreate or overwrite them blindly.

## After the reviewed change has reconciled

1. Confirm the activation policy preserves both existing Workspace APIs,
   the Vault-compatible Provider is Installed and Healthy, its dedicated
   service account exists, and the OpenBao TokenReview binding is in place.
   The mount resources may remain unsynced until the operator bootstrap below.
   This does not block unrelated platform Flux stages.
2. Use an authenticated, privileged **operator-only** OpenBao CLI session,
   with the canonical listener hostname and valid TLS. Keep credentials in
   independent custody; never print or share tokens or unseal shares, enable
   shell tracing, or pass the root token through a Kubernetes Secret.
3. Create `platform/` only if absent, then enable the namespace's
   Kubernetes auth mount only if absent. The following are the initial
   creation commands for an otherwise empty namespace.

```sh
unset BAO_NAMESPACE
bao namespace create platform
export BAO_NAMESPACE=platform
bao auth enable -path=management kubernetes
bao write auth/management/config \
  kubernetes_host=https://kubernetes.default.svc:443
bao policy write config-controller ./config-controller.hcl
```

Run from this directory. The auth mount uses OpenBao's bound local service
account token and CA for TokenReview, not a stored reviewer credential.
The GitOps binding gives the OpenBao server SA only TokenReview create
permission. On subsequent bootstrap or recovery, compare existing
namespace/auth/policy/role metadata to this specification and create only
missing objects; review and explicitly approve any difference before updating.

4. Verify the API server's configured service-account audience (for example
   inspect the `--api-audiences` flag on the management API server; do not
   print a token). Set `MANAGEMENT_API_AUDIENCE` to that verified value.
   The provider uses its standard mounted service-account JWT. Bind the role
   to only that identity, namespace, and audience:

```sh
: "${MANAGEMENT_API_AUDIENCE:?set the verified API server audience}"
bao write auth/management/role/config-controller \
  bound_service_account_names=provider-vault-config \
  bound_service_account_namespaces=crossplane-system \
  audience="$MANAGEMENT_API_AUDIENCE" \
  token_policies=config-controller token_ttl=10m token_max_ttl=20m
```

The built-in default policy allows normal self-token operations. The
configuration policy grants only mount metadata and create/update/tune on
the two intended engine paths; it cannot read KV payloads, export Transit
keys, unmount an engine, change its own policy/role, or administer another
namespace. The provider skips child-token creation. Crossplane's standard
management-plane controller RBAC is a separate trust boundary; the
namespaced OpenBao provider configuration does not limit Kubernetes
permissions granted by the Crossplane RBAC manager.

5. End the privileged session without storing credentials in this repository.
   Wait for normal reconciliation. Verify both Mount resources are Ready
   and Synced and the engine metadata shows KV v2 and Transit. Check that
   subsequent reconciliations are stable and OpenBao backups cover the
   configuration. Key creation, tenant identities, secret values and state
   encryption are separate work.

## Recovery and removal

Preserve namespace, mount identity, retained keys, policies and independent
operator access across cluster recovery. Recreating or restoring OpenBao
must not require an already-working Transit key. Re-establish the Kubernetes
auth trust if the management cluster identity changes. Inspect restored
metadata before applying any missing bootstrap configuration.

Do not uninstall a provider while managed resources are active, automatically
unmount engines, or delete namespaces/keys as a Git revert. Flux orphaning and
Crossplane management policies deliberately omit destructive deletion;
an unhealthy configuration should be reviewed before any approved rollback.
