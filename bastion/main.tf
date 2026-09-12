locals {
  # Single source of truth shared with the NixOS flake.
  vars      = jsondecode(file("${var.lab_etc_path}/hosts/bastion/vars.json"))
  flake_dir = abspath(var.lab_etc_path)
  ipv4_cidr = "${local.vars.ip}/${local.vars.prefix}"
}

resource "proxmox_download_file" "install_image" {
  content_type = var.install_image.content_type
  datastore_id = var.install_image.datastore_id
  node_name    = var.node_name
  url          = var.install_image.url
  file_name    = var.install_image.file_name
  overwrite    = false
}

module "vm" {
  source = "../modules/proxmox-vm"

  name        = local.vars.hostname
  vm_id       = var.vm_id
  node_name   = var.node_name
  description = "NixOS bastion / SSH jump host. Config: lab-etc#bastion"
  tags        = ["bastion", "nixos", "terraform"]

  cpu    = { cores = var.vm.cores, type = var.vm.cpu_type }
  memory = { dedicated_mb = var.vm.memory_mb }

  disk = {
    datastore_id = var.vm.datastore_id
    size_gb      = var.vm.disk_gb
    import_from  = var.install_image.content_type == "import" ? proxmox_download_file.install_image.id : null
    file_id      = var.install_image.content_type == "iso" ? proxmox_download_file.install_image.id : null
  }

  network = {
    bridge  = var.network.bridge
    vlan_id = var.network.vlan_id
  }

  # Used only by the throwaway Debian boot; NixOS afterwards takes its addressing from vars.json.
  cloud_init = {
    datastore_id = var.vm.datastore_id
    ipv4_cidr    = local.ipv4_cidr
    ipv4_gateway = local.vars.gateway
    dns_servers  = local.vars.dns
    dns_domain   = local.vars.domain
    username     = var.install_image.username
    ssh_keys     = local.vars.ssh_authorized_keys
  }

  startup    = { order = 1, up_delay = 10 }
  protection = true
}

module "nixos" {
  source = "github.com/nix-community/nixos-anywhere//terraform/all-in-one?ref=1.13.0"
  count  = var.nixos_anywhere.enabled ? 1 : 0

  nixos_system_attr      = "path:${local.flake_dir}#nixosConfigurations.bastion.config.system.build.toplevel"
  nixos_partitioner_attr = "path:${local.flake_dir}#nixosConfigurations.bastion.config.system.build.diskoScript"

  target_host  = module.vm.ipv4_address
  install_user = var.install_image.username # Debian, passwordless sudo
  target_user  = "root"                     # NixOS afterwards

  instance_id = "${module.vm.vm_id}-${module.vm.mac_address}"

  debug_logging   = var.nixos_anywhere.debug_logging
  build_on_remote = var.nixos_anywhere.build_on_remote

  depends_on = [module.vm]
}
