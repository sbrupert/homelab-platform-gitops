# Applied in the platform namespace by the operator, not the controller.
# Only the two core engines are managed in the foundation. Grant future
# policy, role and key paths separately as the corresponding work is approved.
path "sys/mounts" {
  capabilities = ["read", "list"]
}
path "sys/mounts/kv" {
  capabilities = ["create", "read", "update", "sudo"]
}
path "sys/mounts/kv/tune" {
  capabilities = ["read", "update", "sudo"]
}
path "sys/mounts/transit" {
  capabilities = ["create", "read", "update", "sudo"]
}
path "sys/mounts/transit/tune" {
  capabilities = ["read", "update", "sudo"]
}
