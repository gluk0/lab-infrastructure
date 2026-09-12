variable "proxmox_insecure" {
  description = "Skip TLS verification of the PVE API. Keep false and trust pve-root-ca.pem (scripts/pve-trust-ca.sh)."
  type        = bool
  default     = false
}

variable "lab_etc_path" {
  description = "Path to the lab-etc checkout (flake with nixosConfigurations.bastion)."
  type        = string
  default     = "../../lab-etc"
}

variable "node_name" {
  description = "Proxmox node hosting the bastion."
  type        = string
  default     = "pve-03"
}

variable "vm_id" {
  description = "VMID for the bastion."
  type        = number
  default     = 101
}

variable "vm" {
  description = "Bastion VM sizing. 2 GB RAM is the minimum for the nixos-anywhere kexec phase."
  type = object({
    cores        = optional(number, 2)
    memory_mb    = optional(number, 2048)
    disk_gb      = optional(number, 20)
    datastore_id = optional(string, "local-lvm")
    cpu_type     = optional(string, "x86-64-v2-AES")
  })
  default = {}
}

variable "network" {
  description = "Bridge / VLAN for the bastion NIC. vlan_id = null when vmbr0 carries VLAN 20 untagged."
  type = object({
    bridge  = optional(string, "vmbr0")
    vlan_id = optional(number)
  })
  default = {}
}

variable "install_image" {
  description = "Stock cloud image booted first; nixos-anywhere kexecs into NixOS from it."
  type = object({
    url          = optional(string, "https://cloud.debian.org/images/cloud/trixie/latest/debian-13-genericcloud-amd64.qcow2")
    file_name    = optional(string, "debian-13-genericcloud-amd64.qcow2")
    datastore_id = optional(string, "local")
    content_type = optional(string, "import") # "iso" on PVE < 8.4 (then file_name must end in .img)
    username     = optional(string, "debian") # cloud image default user with passwordless sudo
  })
  default = {}
}

variable "nixos_anywhere" {
  description = "Behaviour of the nixos-anywhere install/deploy module."
  type = object({
    enabled         = optional(bool, true)
    debug_logging   = optional(bool, false)
    build_on_remote = optional(bool, false)
  })
  default = {}
}
