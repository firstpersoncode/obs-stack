output "instance_id" { value = digitalocean_droplet.this.id }
output "public_ip" { value = digitalocean_droplet.this.ipv4_address }
output "private_ip" { value = digitalocean_droplet.this.ipv4_address_private }
output "hostname" { value = digitalocean_droplet.this.name }
