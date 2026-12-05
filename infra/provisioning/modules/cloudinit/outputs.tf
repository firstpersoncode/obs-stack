output "user_data" {
  description = "Rendered cloud-init user-data."
  value       = local.user_data
  sensitive   = true # may contain non-secret config but treat as sensitive
}

output "secret_path" {
  value = local.secret_path
}
