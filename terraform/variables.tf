variable "hcloud_token" {
  description = "Hetzner Cloud API token"
  type        = string
  sensitive   = true
}

variable "server_name" {
  description = "Server name"
  type        = string
  default     = "hoth"
}

variable "server_type" {
  description = "Hetzner server type"
  type        = string
  default     = "cx23"
}

variable "server_image" {
  description = "Base image that nixos-anywhere replaces"
  type        = string
  default     = "ubuntu-22.04"
}

variable "server_location" {
  description = "Hetzner location (e.g. nbg1, fsn1, hel1)"
  type        = string
  default     = "nbg1"
}

variable "extra_ssh_public_keys" {
  description = "Additional SSH public keys to inject via cloud-init (optional)"
  type        = list(string)
  default     = []
}
