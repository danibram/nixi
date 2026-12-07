resource "hcloud_ssh_key" "primary" {
  name       = "${var.server_name}-deploy"
  public_key = var.deploy_ssh_public_key
}

locals {
  ssh_pub_keys = concat([hcloud_ssh_key.primary.public_key], var.extra_ssh_public_keys)
}

resource "hcloud_server" "server" {
  name        = var.server_name
  server_type = var.server_type
  image       = var.server_image
  location    = var.server_location

  ssh_keys = [hcloud_ssh_key.primary.id]

  user_data = templatefile(var.cloud_init_template_path, {
    ssh_pub_keys = local.ssh_pub_keys
  })

  lifecycle {
    # These settings are applied at creation. Key changes must leave existing VMs in place.
    ignore_changes = [ssh_keys, user_data]
  }
}
