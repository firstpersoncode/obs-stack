# Root outputs (contract). Provider modules return the same shape.

output "instance_id" {
  description = "Provisioned instance id (null at root; use a provider module/example)."
  value       = null
}

output "public_ip" {
  description = "Public IP of the node (null at root; use a provider module/example)."
  value       = null
}

output "private_ip" {
  description = "Private IP of the node (null at root; use a provider module/example)."
  value       = null
}

output "hostname" {
  description = "Node hostname (null at root; use a provider module/example)."
  value       = var.name
}
