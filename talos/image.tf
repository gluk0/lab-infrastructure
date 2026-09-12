locals {
  nodes      = merge(var.control_planes, var.workers)
  node_names = toset(distinct([for n in local.nodes : n.node]))
}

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

resource "proxmox_download_file" "talos" {
  for_each = local.node_names

  content_type   = "import"
  datastore_id   = var.vm_defaults.image_datastore_id
  node_name      = each.value
  url            = replace(data.talos_image_factory_urls.this.urls.disk_image, ".raw.xz", ".raw")
  file_name      = "talos-${var.cluster.talos_version}-${substr(talos_image_factory_schematic.this.id, 0, 12)}-nocloud-amd64.raw"
  overwrite      = false
  upload_timeout = 1800 # uncompressed nocloud raw image is a few GB; 10min default is too short
}
