variable "name" {
  description = "VM name (also used as the cloud-init hostname)."
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?$", var.name))
    error_message = "name must be a valid DNS label (lowercase, digits, hyphens)."
  }
}

variable "vm_id" {
  description = "Cluster-unique VMID."
  type        = number

  validation {
    condition     = var.vm_id >= 100 && var.vm_id <= 999999999
    error_message = "vm_id must be between 100 and 999999999."
  }
}

variable "node_name" {
  description = "Proxmox node the VM is placed on."
  type        = string
}

variable "description" {
  description = "Free-text description shown in the PVE UI."
  type        = string
  default     = "Managed by Terraform (lab-infrastructure)"
}

variable "tags" {
  description = "PVE tags."
  type        = list(string)
  default     = []
}

variable "cpu" {
  description = "CPU configuration."
  type = object({
    cores   = number
    sockets = optional(number, 1)
    type    = optional(string, "x86-64-v2-AES")
  })

  validation {
    condition     = var.cpu.cores >= 1
    error_message = "cpu.cores must be >= 1."
  }
}

variable "memory" {
  description = "Memory in MiB. floating_mb = 0 disables ballooning (recommended for Talos)."
  type = object({
    dedicated_mb = number
    floating_mb  = optional(number, 0)
  })

  validation {
    condition     = var.memory.dedicated_mb >= 512
    error_message = "memory.dedicated_mb must be >= 512."
  }
}

variable "media_disk_gb" {
  description = "Optional dedicated media disk on scsi1, excluded from VM backups."
  type        = number
  default     = null
}

variable "disk" {
  description = <<-EOT
    Primary boot disk. Exactly one of import_from (content_type=import, uncompressed image) or
    file_id (content_type=iso, e.g. decompressed .img) may be set; both null creates an empty disk.
  EOT
  type = object({
    datastore_id = optional(string, "local-lvm")
    size_gb      = number
    interface    = optional(string, "scsi0")
    import_from  = optional(string)
    file_id      = optional(string)
    discard      = optional(string, "on")
    ssd          = optional(bool, true)
    iothread     = optional(bool, true)
  })

  validation {
    condition     = var.disk.size_gb >= 8
    error_message = "disk.size_gb must be >= 8."
  }

  validation {
    condition     = !(var.disk.import_from != null && var.disk.file_id != null)
    error_message = "disk.import_from and disk.file_id are mutually exclusive."
  }
}

variable "network" {
  description = "Primary NIC. vlan_id = null means untagged on the bridge."
  type = object({
    bridge      = optional(string, "vmbr0")
    vlan_id     = optional(number)
    mac_address = optional(string)
    model       = optional(string, "virtio")
    firewall    = optional(bool, false)
  })
  default = {}
}

variable "cloud_init" {
  description = "Cloud-init (nocloud) drive. null = no cloud-init drive."
  type = object({
    datastore_id      = optional(string, "local-lvm")
    ipv4_cidr         = string
    ipv4_gateway      = string
    dns_servers       = optional(list(string), ["10.20.0.1"])
    dns_domain        = optional(string, "lan")
    username          = optional(string)
    ssh_keys          = optional(list(string), [])
    user_data_file_id = optional(string)
  })
  default = null

  validation {
    condition     = var.cloud_init == null ? true : can(cidrhost(var.cloud_init.ipv4_cidr, 0))
    error_message = "cloud_init.ipv4_cidr must be an IPv4 CIDR such as 10.20.0.21/24."
  }

  validation {
    condition = var.cloud_init == null ? true : !(
      var.cloud_init.user_data_file_id != null && (var.cloud_init.username != null || length(var.cloud_init.ssh_keys) > 0)
    )
    error_message = "cloud_init.user_data_file_id conflicts with username/ssh_keys."
  }
}

variable "agent_enabled" {
  description = "Enable the QEMU guest agent device (guest must run the agent)."
  type        = bool
  default     = true
}

variable "on_boot" {
  description = "Start the VM when the node boots."
  type        = bool
  default     = true
}

variable "startup" {
  description = "Boot ordering on the node. null = PVE default."
  type = object({
    order      = number
    up_delay   = optional(number, 0)
    down_delay = optional(number, 0)
  })
  default = null
}

variable "bios" {
  description = "seabios or ovmf. ovmf adds an EFI disk on the boot datastore."
  type        = string
  default     = "seabios"

  validation {
    condition     = contains(["seabios", "ovmf"], var.bios)
    error_message = "bios must be seabios or ovmf."
  }
}

variable "machine" {
  description = "QEMU machine type."
  type        = string
  default     = "q35"
}

variable "operating_system_type" {
  description = "PVE ostype."
  type        = string
  default     = "l26"
}

variable "serial_console" {
  description = "Add serial0 and make it the display (cloud images / Talos / NixOS console=ttyS0)."
  type        = bool
  default     = true
}

variable "stop_on_destroy" {
  description = "Hard stop instead of ACPI shutdown on destroy."
  type        = bool
  default     = true
}

variable "protection" {
  description = "PVE protection flag: blocks remove/destroy from the UI and API until cleared."
  type        = bool
  default     = false
}

variable "boot_order" {
  description = "Boot device order. Defaults to the primary disk interface."
  type        = list(string)
  default     = null
}
