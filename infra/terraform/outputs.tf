locals {
  manager_nodes = concat(
    [for n in module.libvirt_manager : { id = n.instance_id, public_ip = n.public_ip, private_ip = n.private_ip, hostname = n.hostname, role = n.role }],
    [for n in module.hetzner_manager : { id = n.instance_id, public_ip = n.public_ip, private_ip = n.private_ip, hostname = n.hostname, role = n.role }],
    [for n in module.aws_manager : { id = n.instance_id, public_ip = n.public_ip, private_ip = n.private_ip, hostname = n.hostname, role = n.role }],
    [for n in module.azure_manager : { id = n.instance_id, public_ip = n.public_ip, private_ip = n.private_ip, hostname = n.hostname, role = n.role }],
    [for n in module.digitalocean_manager : { id = n.instance_id, public_ip = n.public_ip, private_ip = n.private_ip, hostname = n.hostname, role = n.role }],
  )
  worker_nodes = concat(
    [for n in module.libvirt_worker : { id = n.instance_id, public_ip = n.public_ip, private_ip = n.private_ip, hostname = n.hostname, role = n.role }],
    [for n in module.hetzner_worker : { id = n.instance_id, public_ip = n.public_ip, private_ip = n.private_ip, hostname = n.hostname, role = n.role }],
    [for n in module.aws_worker : { id = n.instance_id, public_ip = n.public_ip, private_ip = n.private_ip, hostname = n.hostname, role = n.role }],
    [for n in module.azure_worker : { id = n.instance_id, public_ip = n.public_ip, private_ip = n.private_ip, hostname = n.hostname, role = n.role }],
    [for n in module.digitalocean_worker : { id = n.instance_id, public_ip = n.public_ip, private_ip = n.private_ip, hostname = n.hostname, role = n.role }],
  )
}

output "cloud_provider" { value = var.cloud_provider }
output "environment" { value = var.environment }
output "managers" { value = local.manager_nodes }
output "workers" { value = local.worker_nodes }
output "manager_public_ip" {
  value = length(local.manager_nodes) > 0 ? local.manager_nodes[0].public_ip : null
}
output "swarm_join_hint" {
  value = length(local.manager_nodes) > 0 ? "ssh deploy@${local.manager_nodes[0].public_ip} 'docker node ls'" : "no manager"
}
