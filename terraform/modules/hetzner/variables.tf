variable "hcloud_token" {
  description = "Hetzner Cloud API token"
  type        = string
  sensitive   = true
}

variable "server_name" {
  description = "Server name"
  type        = string
}

variable "server_type" {
  description = "Hetzner server type"
  type        = string
}

variable "server_image" {
  description = "Base image that nixos-anywhere replaces"
  type        = string
}

variable "server_location" {
  description = "Hetzner location (e.g. nbg1, fsn1, hel1)"
  type        = string
}

variable "cloud_init_template_path" {
  description = "Path to cloud-init template file"
  type        = string
}

variable "deploy_ssh_public_key" {
  description = "Public SSH key used to log in during installation"
  type        = string
}

variable "extra_ssh_public_keys" {
  description = "Additional SSH public keys to inject via cloud-init"
  type        = list(string)
  default     = []
}
