# Endpoint / token come from PROXMOX_VE_ENDPOINT / PROXMOX_VE_API_TOKEN (see ../env.sh).
provider "proxmox" {
  insecure = var.proxmox_insecure
}

provider "talos" {}
