# The management ESO SA can request only explicitly configured short-lived
# storage runtime token roles. Individual runtime tokens remain per Workspace.
path "auth/token/create/tenant-storage-*" {
  capabilities = ["update"]
}

# The pinned Vault clients perform a token self-lookup before provider operations.
path "auth/token/lookup-self" {
  capabilities = ["read"]
}
