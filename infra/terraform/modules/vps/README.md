# modules/vps — provider-agnostic VPS interface

This module defines the **contract** that every provider implementation under
`infra/terraform/providers/<name>/` must satisfy:

**Inputs:** `name, role, region, instance_type, image, ssh_public_key, ssh_allowed_cidr, vpc_cidr, user_data, tags`
**Outputs:** `instance_id, public_ip, private_ip, hostname, role`

Provider modules create the actual compute/firewall/DNS resources and boot the
node with the supplied cloud-init `user_data` (rendered by the swarm-manager /
swarm-worker modules using `infra/cloud-init/*.yaml.tftpl`).

The root `infra/terraform/main.tf` selects the provider module based on
`cloud_provider` (dev.tfvars => libvirt, prod.tfvars => hetzner/aws/azure),
so the same code provisions dev local VMs and prod cloud VPS.
