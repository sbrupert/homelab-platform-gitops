# The management ESO SA can request only explicitly configured short-lived
# storage runtime token roles. Individual runtime tokens remain per Workspace.
path "auth/token/create/tenant-storage-*" {
  capabilities = ["update"]
}
