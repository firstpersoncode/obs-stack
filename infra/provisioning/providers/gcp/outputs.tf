output "instance_id" { value = google_compute_instance.this.instance_id }
output "public_ip" { value = google_compute_instance.this.network_interface[0].access_config[0].nat_ip }
output "private_ip" { value = google_compute_instance.this.network_interface[0].network_ip }
output "hostname" { value = google_compute_instance.this.name }
