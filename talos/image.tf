locals {
  nodes      = merge(var.control_planes, var.workers)
  node_names = toset(distinct([for n in local.nodes : n.node]))
}

# Image Factory schematic: stock Talos + qemu-guest-agent so PVE can shut the VMs down gracefully.
resource "talos_image_factory_schematic" "this" {
  schematic = yamlencode({
    customization = {
      systemExtensions = {
        officialExtensions = var.cluster.extensions
      }
    }
  })
}

data "talos_image_factory_urls" "this" {
  talos_version = var.cluster.talos_version
  schematic_id  = talos_image_factory_schematic.this.id
  platform      = "nocloud"
  architecture  = "amd64"
}

# local-lvm / local are per-node datastores, so the image is downloaded once per node in use.
resource "proxmox_download_file" "talos" {
  for_each = local.node_names

  content_type            = "import"
  datastore_id            = var.vm_defaults.image_datastore_id
  node_name               = each.value
  url                     = data.talos_image_factory_urls.this.urls.disk_image
  file_name               = "talos-${var.cluster.talos_version}-${substr(talos_image_factory_schematic.this.id, 0, 12)}-nocloud-amd64.raw"
  decompression_algorithm = "gz"
  overwrite               = false
}
