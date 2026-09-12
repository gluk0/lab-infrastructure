resource "local_sensitive_file" "kubeconfig" {
  content         = talos_cluster_kubeconfig.this.kubeconfig_raw
  filename        = "${path.module}/${var.bootstrap.output_dir}/kubeconfig"
  file_permission = "0600"
}

resource "local_sensitive_file" "talosconfig" {
  content         = data.talos_client_configuration.this.talos_config
  filename        = "${path.module}/${var.bootstrap.output_dir}/talosconfig"
  file_permission = "0600"
}

output "cluster_endpoint" {
  description = "Kubernetes API endpoint (Talos L2 VIP)."
  value       = local.cluster_endpoint
}

output "nodes" {
  description = "Node inventory — the replacement for network_detail.md / connect.sh."
  value = merge(
    { for k, m in module.control_plane : k => { role = "controlplane", ip = m.ipv4_address, vm_id = m.vm_id, node = m.node_name, mac = m.mac_address } },
    { for k, m in module.worker : k => { role = "worker", ip = m.ipv4_address, vm_id = m.vm_id, node = m.node_name, mac = m.mac_address } },
  )
}

output "schematic_id" {
  description = "Image Factory schematic ID (use with talosctl upgrade --image)."
  value       = talos_image_factory_schematic.this.id
}

output "installer_image" {
  description = "Installer image for talosctl upgrade."
  value       = data.talos_image_factory_urls.this.urls.installer
}

output "cluster_healthy" {
  description = "true when bootstrap.check_health is on and the Talos health check passed during this run; null when the gate is off."
  value       = var.bootstrap.check_health ? data.talos_cluster_health.this[0].id != "" : null
}

output "kubeconfig_path" {
  value = abspath(local_sensitive_file.kubeconfig.filename)
}

output "talosconfig_path" {
  value = abspath(local_sensitive_file.talosconfig.filename)
}

# DNS records to add to lab-network/dhcp.tf (config domain … ).
output "dns_records" {
  description = "Hostname → IP map for lab-network."
  value = merge(
    { "k8s" = var.cluster.vip },
    { for k, n in local.nodes : k => n.ip },
  )
}
