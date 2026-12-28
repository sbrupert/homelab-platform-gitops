# Operator-owned trust in the platform OpenBao namespace. This role may create
# policies and token issuance roles in its prefix, which is administrative
# authority: constrain the trusted controller and review the policy before use.
path "transit/keys/tenant-storage-*" {
  capabilities = ["create", "read", "update"]
}
path "sys/policies/acl/tenant-storage-*" {
  capabilities = ["create", "read", "update"]
}
path "auth/token/roles/tenant-storage-*" {
  capabilities = ["create", "read", "update"]
}
path "sys/mounts" {
  capabilities = ["read", "list"]
}

# The pinned Vault clients perform a token self-lookup before provider operations.
path "auth/token/lookup-self" {
  capabilities = ["read"]
}
