variable "proxmox_insecure" {
  description = "Skip TLS verification of the PVE API. Keep false and trust pve-root-ca.pem (scripts/pve-trust-ca.sh)."
  type        = bool
  default     = false
}

variable "cluster" {
  description = "Cluster identity and versions. Pin talos_version and kubernetes_version explicitly."
  type = object({
    name                               = optional(string, "homelab")
    vip                                = string           # shared L2 VIP for the Kubernetes API, e.g. 10.20.0.20
    talos_version                      = string           # e.g. v1.14.0
    kubernetes_version                 = optional(string) # null = Talos default for that release
    pod_cidr                           = optional(string, "10.244.0.0/16")
    service_cidr                       = optional(string, "10.96.0.0/12")
    cni                                = optional(string, "flannel") # "flannel" (Talos default) or "none" (install Cilium via Flux)
    allow_scheduling_on_control_planes = optional(bool, false)
    extensions                         = optional(list(string), ["siderolabs/qemu-guest-agent"])
    install_disk                       = optional(string, "/dev/sda")
    ntp_servers                        = optional(list(string), ["10.20.0.1"])
  })

  validation {
    condition     = can(regex("^v[0-9]+\\.[0-9]+\\.[0-9]+$", var.cluster.talos_version))
    error_message = "cluster.talos_version must look like v1.14.0."
  }

  validation {
    condition     = contains(["flannel", "none"], var.cluster.cni)
    error_message = "cluster.cni must be flannel or none."
  }
}

variable "vm_defaults" {
  description = "Shared VM settings applied to every node unless overridden per node."
  type = object({
    cpu_type           = optional(string, "x86-64-v2-AES")
    datastore_id       = optional(string, "local-lvm")
    image_datastore_id = optional(string, "local")
    bridge             = optional(string, "vmbr0")
    vlan_id            = optional(number)
    prefix_length      = optional(number, 24)
    gateway            = string
    dns                = optional(list(string), ["10.20.0.1"])
    dns_domain         = optional(string, "lan")
  })
}

variable "control_planes" {
  description = "Control-plane nodes keyed by hostname. One per Proxmox node for HA."
  type = map(object({
    vm_id     = number
    node      = string
    ip        = string
    cores     = optional(number, 2)
    memory_mb = optional(number, 3072)
    disk_gb   = optional(number, 20)
  }))

  validation {
    condition     = length(var.control_planes) == 1 || length(var.control_planes) == 3 || length(var.control_planes) == 5
    error_message = "control_planes must have 1, 3 or 5 members (etcd quorum)."
  }
}

variable "workers" {
  description = "Worker nodes keyed by hostname. Add/remove entries to scale."
  type = map(object({
    vm_id         = number
    node          = string
    ip            = string
    cores         = optional(number, 4)
    cpu_type      = optional(string)
    memory_mb     = optional(number, 8192)
    disk_gb       = optional(number, 50)
    media_disk_gb = optional(number)
  }))
  default = {}
}

variable "bootstrap" {
  description = "Bootstrap behaviour. Leave check_health=false on the first apply; enable afterwards as a drift gate."
  type = object({
    check_health = optional(bool, false)
    output_dir   = optional(string, ".out")
  })
  default = {}
}
