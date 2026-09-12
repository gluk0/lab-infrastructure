# proxmox-vm

Opinionated wrapper around `proxmox_virtual_environment_vm` (bpg/proxmox) for a single
cloud-image-backed VM: virtio-scsi-single, q35, serial console, QEMU agent, static IPv4 via the
Proxmox cloud-init (nocloud) drive. No provisioners, no SSH — API only.

Callers `for_each` over a tfvars map so that adding a VM is a tfvars change.

<!-- BEGIN_TF_DOCS -->
<!-- END_TF_DOCS -->
