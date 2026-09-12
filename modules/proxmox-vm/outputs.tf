output "vm_id" {
  description = "VMID."
  value       = proxmox_virtual_environment_vm.this.vm_id
}

output "name" {
  description = "VM name."
  value       = proxmox_virtual_environment_vm.this.name
}

output "node_name" {
  description = "Node the VM lives on."
  value       = proxmox_virtual_environment_vm.this.node_name
}

output "ipv4_address" {
  description = "Configured (not agent-reported) IPv4 address; null when no cloud-init drive. Safe to depend on before boot."
  value       = local.ipv4_address
}

output "mac_address" {
  description = "MAC address of the primary NIC."
  value       = proxmox_virtual_environment_vm.this.network_device[0].mac_address
}
