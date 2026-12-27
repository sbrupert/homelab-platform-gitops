# Append to the existing operator-owned config-controller mount policy.
# These exact paths allow provisioning only this synthetic retained key.
path "transit/keys/workspace-proof-01" {
  capabilities = ["create", "read", "update"]
  denied_parameters = {
    "exportable" = [true, "true"]
    "allow_plaintext_backup" = [true, "true"]
    "deletion_allowed" = [true, "true"]
  }
}
path "transit/keys/workspace-proof-01/config" {
  capabilities = ["read", "update"]
  denied_parameters = {
    "exportable" = [true, "true"]
    "allow_plaintext_backup" = [true, "true"]
    "deletion_allowed" = [true, "true"]
  }
}
