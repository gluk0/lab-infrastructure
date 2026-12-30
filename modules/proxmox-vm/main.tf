locals {
  ipv4_address = var.cloud_init == null ? null : split("/", var.cloud_init.ipv4_cidr)[0]
  boot_order   = coalesce(var.boot_order, [var.disk.interface])
}

resource "proxmox_virtual_environment_vm" "this" {
  name        = var.name
  vm_id       = var.vm_id
  node_name   = var.node_name
  description = var.description
  tags        = var.tags

  bios          = var.bios
  machine       = var.machine
  scsi_hardware = "virtio-scsi-single"
  boot_order    = local.boot_order

  on_boot         = var.on_boot
  stop_on_destroy = var.stop_on_destroy
  protection      = var.protection

  agent {
    enabled = var.agent_enabled
  }

  cpu {
    cores   = var.cpu.cores
    sockets = var.cpu.sockets
    type    = var.cpu.type
  }

  memory {
    dedicated = var.memory.dedicated_mb
    floating  = var.memory.floating_mb
  }

  operating_system {
    type = var.operating_system_type
  }

  dynamic "efi_disk" {
    for_each = var.bios == "ovmf" ? [1] : []
    content {
      datastore_id      = var.disk.datastore_id
      file_format       = "raw"
      type              = "4m"
      pre_enrolled_keys = false
    }
  }

  disk {
    datastore_id = var.disk.datastore_id
    interface    = var.disk.interface
    size         = var.disk.size_gb
    import_from  = var.disk.import_from
    file_id      = var.disk.file_id
    discard      = var.disk.discard
    ssd          = var.disk.ssd
    iothread     = var.disk.iothread
    file_format  = "raw"
  }

  dynamic "disk" {
    for_each = var.media_disk_gb == null ? [] : [var.media_disk_gb]
    content {
      datastore_id = var.disk.datastore_id
      interface    = "scsi1"
      size         = disk.value
      file_format  = "raw"
      serial       = "LABMEDIA02"
      discard      = "on"
      ssd          = true
      iothread     = true
      backup       = false
    }
  }

  network_device {
    bridge      = var.network.bridge
    vlan_id     = var.network.vlan_id
    mac_address = var.network.mac_address
    model       = var.network.model
    firewall    = var.network.firewall
  }

  dynamic "initialization" {
    for_each = var.cloud_init == null ? [] : [var.cloud_init]
    content {
      datastore_id = initialization.value.datastore_id

      dns {
        servers = initialization.value.dns_servers
        domain  = initialization.value.dns_domain
      }

      ip_config {
        ipv4 {
          address = initialization.value.ipv4_cidr
          gateway = initialization.value.ipv4_gateway
        }
      }

      dynamic "user_account" {
        for_each = initialization.value.user_data_file_id == null && (initialization.value.username != null || length(initialization.value.ssh_keys) > 0) ? [1] : []
        content {
          username = initialization.value.username
          keys     = initialization.value.ssh_keys
        }
      }

      user_data_file_id = initialization.value.user_data_file_id
    }
  }

  dynamic "serial_device" {
    for_each = var.serial_console ? [1] : []
    content {
      device = "socket"
    }
  }

  dynamic "vga" {
    for_each = var.serial_console ? [1] : []
    content {
      type = "serial0"
    }
  }

  dynamic "startup" {
    for_each = var.startup == null ? [] : [var.startup]
    content {
      order      = startup.value.order
      up_delay   = startup.value.up_delay
      down_delay = startup.value.down_delay
    }
  }

  lifecycle {
    # PVE regenerates the cloud-init drive and may rewrite the imported-disk reference after import.
    ignore_changes = [
      disk[0].file_id,
      disk[0].import_from,
    ]
  }
}
