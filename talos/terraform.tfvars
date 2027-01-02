proxmox_insecure = false

cluster = {
name = "homelab"
vip = "10.20.0.20"
talos_version = "v1.14.0"
kubernetes_version = "v1.35.0"

cni = "none" # CNI is installed from git (Flannel, see lab-cluster repo)
allow_scheduling_on_control_planes = false
ntp_servers = ["10.20.0.1"]
}

vm_defaults = {
cpu_type = "x86-64-v2-AES"
datastore_id = "local-lvm"
image_datastore_id = "local"
bridge = "vmbr0"
vlan_id = null
gateway = "10.20.0.1"
dns = ["10.20.0.1"]
dns_domain = "lan"
}

control_planes = {
"talos-cp-01" = { vm_id = 201, node = "pve-01", ip = "10.20.0.21", cores = 2, memory_mb = 3072, disk_gb = 20 }
"talos-cp-02" = { vm_id = 202, node = "pve-02", ip = "10.20.0.22", cores = 2, memory_mb = 3072, disk_gb = 20 }
"talos-cp-03" = { vm_id = 203, node = "pve-03", ip = "10.20.0.23", cores = 2, memory_mb = 4096, disk_gb = 20 }
}

workers = {
"talos-wk-01" = { vm_id = 301, node = "pve-01", ip = "10.20.0.31", cores = 4, memory_mb = 8192, disk_gb = 92, cpu_type = "host" }
"talos-wk-02" = { vm_id = 302, node = "pve-02", ip = "10.20.0.32", cores = 4, memory_mb = 8192, disk_gb = 50, media_disk_gb = 42 }
"talos-wk-03" = { vm_id = 303, node = "pve-03", ip = "10.20.0.33", cores = 4, memory_mb = 16384, disk_gb = 50, cpu_type = "host" }
}

bootstrap = {
check_health = false # flip to true after the first successful apply
output_dir = ".out"
}
