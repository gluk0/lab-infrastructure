locals {
  cluster_endpoint = "https://${var.cluster.vip}:6443"
  cp_ips           = [for n in var.control_planes : n.ip]
  worker_ips       = [for n in var.workers : n.ip]
  first_cp_ip      = var.control_planes[sort(keys(var.control_planes))[0]].ip

  patch_common = templatefile("${path.module}/patches/common.yaml.tftpl", {
    install_disk  = var.cluster.install_disk
    install_image = data.talos_image_factory_urls.this.urls.installer
    ntp_servers   = var.cluster.ntp_servers
    dns_servers   = var.vm_defaults.dns
    pod_cidr      = var.cluster.pod_cidr
    service_cidr  = var.cluster.service_cidr
    cni           = var.cluster.cni
  })

  patch_controlplane = templatefile("${path.module}/patches/controlplane.yaml.tftpl", {
    vip                                = var.cluster.vip
    allow_scheduling_on_control_planes = var.cluster.allow_scheduling_on_control_planes
  })
}

resource "talos_machine_secrets" "this" {
  talos_version = var.cluster.talos_version
}

data "talos_machine_configuration" "controlplane" {
  cluster_name       = var.cluster.name
  cluster_endpoint   = local.cluster_endpoint
  machine_type       = "controlplane"
  machine_secrets    = talos_machine_secrets.this.machine_secrets
  talos_version      = var.cluster.talos_version
  kubernetes_version = var.cluster.kubernetes_version
  config_patches     = [local.patch_common, local.patch_controlplane]
}

data "talos_machine_configuration" "worker" {
  cluster_name       = var.cluster.name
  cluster_endpoint   = local.cluster_endpoint
  machine_type       = "worker"
  machine_secrets    = talos_machine_secrets.this.machine_secrets
  talos_version      = var.cluster.talos_version
  kubernetes_version = var.cluster.kubernetes_version
  config_patches     = [local.patch_common]
}

data "talos_client_configuration" "this" {
  cluster_name         = var.cluster.name
  client_configuration = talos_machine_secrets.this.client_configuration
  endpoints            = local.cp_ips
  nodes                = concat(local.cp_ips, local.worker_ips)
}

resource "talos_machine_configuration_apply" "controlplane" {
  for_each = var.control_planes

  client_configuration        = talos_machine_secrets.this.client_configuration
  machine_configuration_input = data.talos_machine_configuration.controlplane.machine_configuration
  node                        = each.value.ip
  config_patches = [
    templatefile("${path.module}/patches/node.yaml.tftpl", { hostname = each.key })
  ]

  on_destroy = {
    graceful = false # a CP being removed usually means the cluster is going too
    reboot   = false
    reset    = true
  }

  depends_on = [module.control_plane]
}

resource "talos_machine_configuration_apply" "worker" {
  for_each = var.workers

  client_configuration        = talos_machine_secrets.this.client_configuration
  machine_configuration_input = data.talos_machine_configuration.worker.machine_configuration
  node                        = each.value.ip
  config_patches = concat(
    [templatefile("${path.module}/patches/node.yaml.tftpl", { hostname = each.key })],
    each.value.media_disk_gb == null ? [] : [
      templatefile("${path.module}/patches/media.yaml.tftpl", { size_gb = each.value.media_disk_gb })
    ]
  )

  # Removing a worker from tfvars drains + resets it so the node leaves cleanly.
  on_destroy = {
    graceful = true
    reboot   = false
    reset    = true
  }

  depends_on = [module.worker, talos_machine_bootstrap.this]
}

resource "talos_machine_bootstrap" "this" {
  node                 = local.first_cp_ip
  client_configuration = talos_machine_secrets.this.client_configuration

  depends_on = [talos_machine_configuration_apply.controlplane]
}

resource "talos_cluster_kubeconfig" "this" {
  node                 = local.first_cp_ip
  endpoint             = var.cluster.vip
  client_configuration = talos_machine_secrets.this.client_configuration

  depends_on = [talos_machine_bootstrap.this]
}

data "talos_cluster_health" "this" {
  count = var.bootstrap.check_health ? 1 : 0

  client_configuration = talos_machine_secrets.this.client_configuration
  control_plane_nodes  = local.cp_ips
  worker_nodes         = local.worker_ips
  endpoints            = local.cp_ips

  timeouts = { read = "10m" }

  depends_on = [
    talos_machine_configuration_apply.controlplane,
    talos_machine_configuration_apply.worker,
    talos_machine_bootstrap.this,
  ]
}
