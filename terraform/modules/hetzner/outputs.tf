output "server_id" {
  value       = hcloud_server.server.id
  description = "Hetzner server ID"
}

output "server_ipv4" {
  value       = hcloud_server.server.ipv4_address
  description = "Public IPv4"
}
