module "control_plane" {
  source   = "../modules/proxmox-vm"
  for_each = var.control_planes

  name        = each.key
  vm_id       = each.value.vm_id
  node_name   = each.value.node
  description = "Talos ${var.cluster.talos_version} control plane (${var.cluster.name})"
  tags        = ["talos", "control-plane", "terraform"]

  cpu    = { cores = each.value.cores, type = var.vm_defaults.cpu_type }
  memory = { dedicated_mb = each.value.memory_mb, floating_mb = 0 }

  disk = {
    datastore_id = var.vm_defaults.datastore_id
    size_gb      = each.value.disk_gb
    import_from  = proxmox_download_file.talos[each.value.node].id
  }

  network = {
    bridge  = var.vm_defaults.bridge
    vlan_id = var.vm_defaults.vlan_id
  }

  cloud_init = {
    datastore_id = var.vm_defaults.datastore_id
    ipv4_cidr    = "${each.value.ip}/${var.vm_defaults.prefix_length}"
    ipv4_gateway = var.vm_defaults.gateway
    dns_servers  = var.vm_defaults.dns
    dns_domain   = var.vm_defaults.dns_domain
  }

  startup = { order = 2 }
}

module "worker" {
  source   = "../modules/proxmox-vm"
  for_each = var.workers

  name        = each.key
  vm_id       = each.value.vm_id
  node_name   = each.value.node
  description = "Talos ${var.cluster.talos_version} worker (${var.cluster.name})"
  tags        = ["talos", "worker", "terraform"]

  cpu    = { cores = each.value.cores, type = coalesce(each.value.cpu_type, var.vm_defaults.cpu_type) }
  memory = { dedicated_mb = each.value.memory_mb, floating_mb = 0 }

  disk = {
    datastore_id = var.vm_defaults.datastore_id
    size_gb      = each.value.disk_gb
    import_from  = proxmox_download_file.talos[each.value.node].id
  }

  media_disk_gb = each.value.media_disk_gb

  network = {
    bridge  = var.vm_defaults.bridge
    vlan_id = var.vm_defaults.vlan_id
  }

  cloud_init = {
    datastore_id = var.vm_defaults.datastore_id
    ipv4_cidr    = "${each.value.ip}/${var.vm_defaults.prefix_length}"
    ipv4_gateway = var.vm_defaults.gateway
    dns_servers  = var.vm_defaults.dns
    dns_domain   = var.vm_defaults.dns_domain
  }

  startup = { order = 3, up_delay = 30 }
}
