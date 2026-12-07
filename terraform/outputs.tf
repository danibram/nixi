output "server_ipv4" {
  value       = module.hoth.server_ipv4
  description = "Public IPv4 of hoth"
}

output "server_id" {
  value       = module.hoth.server_id
  description = "Hetzner server ID"
}
