output "instance_id" { value = hcloud_server.this.id }
output "public_ip" { value = hcloud_server.this.ipv4_address }
output "private_ip" { value = hcloud_server.this.ipv4_address }
output "hostname" { value = hcloud_server.this.name }
