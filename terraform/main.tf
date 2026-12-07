module "hoth" {
  source = "./modules/hetzner"

  hcloud_token             = var.hcloud_token
  server_name              = var.server_name
  server_type              = var.server_type
  server_image             = var.server_image
  server_location          = var.server_location
  deploy_ssh_public_key    = trimspace(file("${path.module}/../hosts/hoth/deploy_key.pub"))
  extra_ssh_public_keys    = var.extra_ssh_public_keys
  cloud_init_template_path = "${path.module}/cloud-init-base.yaml.tpl"
}

resource "local_file" "hoth_network" {
  filename        = "${path.module}/hoth-network.json"
  content         = "${jsonencode({ ipv4 = module.hoth.server_ipv4 })}\n"
  file_permission = "0644"
}
