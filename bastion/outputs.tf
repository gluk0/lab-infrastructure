output "bastion" {
  description = "Bastion VM facts."
  value = {
    name  = module.vm.name
    vm_id = module.vm.vm_id
    node  = module.vm.node_name
    ip    = module.vm.ipv4_address
    mac   = module.vm.mac_address
  }
}

output "ssh_config_snippet" {
  description = "Paste into ~/.ssh/config to use the bastion as a jump host."
  value       = <<-EOT
    Host bastion
      HostName ${module.vm.ipv4_address}
      User ${local.vars.admin_user}
      IdentityFile ~/.ssh/id_ed25519_homelab

    Host pve-01 pve-02 pve-03 talos-* 10.20.0.*
      ProxyJump bastion
      IdentityFile ~/.ssh/id_ed25519_homelab
  EOT
}
