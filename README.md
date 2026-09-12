# lab-infrastructure

Terraform for the Proxmox estate: a reusable VM module, a NixOS bastion, and a Talos Linux
Kubernetes cluster. Companion to [`lab-network`](../lab-network) (OpenWrt) and
[`lab-etc`](../lab-etc) (NixOS configs). Design and rationale: [PLAN.md](PLAN.md).

```
modules/proxmox-vm/   reusable VM module (API-only, cloud-init static IP, serial console, agent)
bastion/              root 1 — NixOS bastion VM via nixos-anywhere (own state)
talos/                root 2 — Talos control planes + workers + cluster bootstrap (own state)
scripts/              one-off PVE prerequisites (least-privilege token, CA trust)
```

Two roots on purpose: `terraform destroy` in `talos/` can never touch the bastion and vice versa.

## Estate facts (fill in during Phase 0)

| Item | Value |
|---|---|
| Proxmox version | `pveversion` → |
| Cluster | `pvecm status` → clustered? endpoint used: |
| `vmbr0` VLAN mode | VLAN-aware (`vlan_id = 20`) / untagged (`vlan_id = null`) → |
| `Import` content on `local` | enabled? |
| Existing VMIDs | `qm list` on all nodes → |

## Prerequisites

Laptop: `terraform ~> 1.15`, `nix` (flakes) for the bastion root, `talosctl`, `kubectl`, `pre-commit`,
`tflint` (optional).

Proxmox (once):

```sh
# 1. least-privilege identity for Terraform (prints the token once)
ssh root@10.20.0.10 'bash -s' < scripts/pve-bootstrap-terraform-access.sh
# 2. trust the PVE root CA so insecure=false works
scripts/pve-trust-ca.sh root@10.20.0.10
# 3. Datacenter → Storage → local → Content: add "Import" (PVE >= 8.4)
```

```sh
cp .env.example .env            # fill in PROXMOX_VE_API_TOKEN
source ./env.sh
```

## Bastion

```sh
cd bastion
cp terraform.tfvars.example terraform.tfvars   # check network.vlan_id
terraform init && terraform apply
# → Debian cloud image boots → nixos-anywhere kexec → disko → NixOS installed → reboot
terraform output -raw ssh_config_snippet >> ~/.ssh/config
ssh bastion
```

Changing the NixOS config: edit `../lab-etc`, then `terraform apply` again (runs `nixos-rebuild switch`
over SSH; no VM replacement). Changing the IP/keys: edit `lab-etc/hosts/bastion/vars.json` only.

## Talos cluster

```sh
cd talos
cp terraform.tfvars.example terraform.tfvars   # decide cni + vlan_id BEFORE the first apply
terraform init && terraform apply              # ~5 min
export TALOSCONFIG=$PWD/.out/talosconfig KUBECONFIG=$PWD/.out/kubeconfig
talosctl health
kubectl get nodes -o wide
terraform output dns_records                   # add to lab-network/dhcp.tf
```

Add a worker: add an entry to `workers` in `terraform.tfvars`, `terraform apply`.
Remove a worker: delete the entry, `terraform apply` — the provider drains and resets the node
(`on_destroy.reset`); then `kubectl delete node <name>`.

Upgrade Talos: bump `cluster.talos_version`, `terraform apply` (re-downloads the image, regenerates
config), then per node `talosctl upgrade -n <ip> --image $(terraform output -raw installer_image)`,
then `talosctl upgrade-k8s`.

## Layout of secrets / state

* Credentials only in `.env` (gitignored). `*.tfvars` gitignored; `.example` files committed.
* `talos/terraform.tfstate` contains the cluster PKI — treat as secret; back it up after each apply.
* `talos/.out/` holds kubeconfig/talosconfig (gitignored, 0600).

## Development

```sh
pre-commit install
pre-commit run -a        # terraform fmt/validate/tflint/docs, gitleaks, shellcheck
```
