# PLAN — lab-infrastructure (Proxmox VMs, Talos Kubernetes) + lab-etc (NixOS bastion)

Status: **planning only — nothing implemented yet.** This document is the brief for the
implementation prompt. Sections marked ⚠️ **CONFIRM** are assumptions made because you
weren't available to answer; correct them before implementing.

Related repos (all under `/home/rich/repos_`):

| Repo | Role after this plan |
|---|---|
| `lab-network` | OpenWrt UCI config (done). Needs small follow-ups: DNS names + firewall tightening. |
| `lab-infrastructure` | **New.** Terraform: reusable `proxmox-vm` module, `bastion` root, `talos` root. |
| `lab-etc` | **New.** Nix flake: NixOS configuration for the bastion VM (`nixosConfigurations.bastion`). |
| `homelab` | Legacy Ansible. Retire VM/K8s parts; keep (trimmed) only for Proxmox *host* and Pi config. |

---

## 1. Goals

1. Provision all VMs on the Proxmox estate with Terraform, replacing the Ansible `proxmox_vm_create`
   / `proxmox_vm_template` / `k8s-*` roles.
2. One **generic, reusable `proxmox-vm` module** for anything repeated (CPU/mem/disk/NIC/cloud-init/agent);
   everything per-VM is driven from **`terraform.tfvars`** (a map of VMs), not HCL edits.
3. Kubernetes on **Talos Linux** (immutable, API-driven, no SSH, no kubeadm/apt/containerd babysitting).
4. A **NixOS bastion VM** (`bastion`, 10.20.0.5) — minimal, key-only SSH jump host for the Proxmox
   estate, declaratively configured from `lab-etc`.
5. Same operating conventions as `lab-network`: `.env` + `env.sh`, `terraform.tfvars` gitignored with a
   committed `.example`, local state, pre-commit.

Non-goals (explicitly out of scope for this pass): Proxmox *host* OS config (repos, e1000e fix,
`/etc/network/interfaces`), Pi-hole / pi-a WireGuard, in-cluster workloads (Flux stays in
`gluk0/homelab-cluster`), persistent storage for k8s (Longhorn/NFS — later).

---

## 2. Critical evaluation of the old `homelab` (Ansible) setup

Ordered by severity. Items marked **→ fixed by plan** are addressed by the new design; the rest are
follow-ups for the `homelab`/`lab-network` repos.

### Security

| # | Issue | Evidence | Impact | Disposition |
|---|---|---|---|---|
| S1 | Terraform/Ansible API identity is **`root@pam!ansible` with `--privsep 0`** | `playbooks/proxmox-create-api-token.yml` | Full-root token; a leaked `.env` = total compromise of all 3 hypervisors | **→ fixed**: dedicated `terraform@pve` user + least-privilege role (§6.1) |
| S2 | Root SSH **password auth** to Proxmox nodes via `PROXMOX_PASS` env; Pi passwords in `.env` | `inventory/hosts.yml` (`ansible_ssh_pass`), `lab-network/.env` also contains `PROXMOX_PASS` and Pi creds despite being the network repo | Passwords sprayed across repos/env files | Follow-up: key-only root SSH on pve nodes; purge unrelated creds from `lab-network/.env` |
| S3 | `proxmox_verify_ssl: false` everywhere | `group_vars/proxmox/vars.yml` | MITM on the API is trivial on a shared L2 (home VLAN can forward to homelab) | **→ improved**: trust `pve-root-ca.pem` locally; `insecure` is an explicit tfvar defaulting to `false` |
| S4 | Router firewall: `home → homelab` forwarding fully open; homelab zone `input ACCEPT` | `lab-network/firewall.tf` | Any Wi-Fi client (guest phone, IoT) can reach Proxmox :8006, k8s :6443, Talos :50000 | Follow-up in `lab-network` (§9): restrict home→homelab to bastion:22 + published ingress |
| S5 | `homelab.local` as search domain | `group_vars/all.yml` | `.local` is reserved for mDNS; causes resolution weirdness on macOS/systemd-resolved | **→ fixed**: use `lan` (what the router already serves) now; consider `lab.internal` later |
| S6 | Vault workflow is `decrypt → edit → encrypt` on a tracked file | `Makefile` encrypt/decrypt targets | One forgotten re-encrypt commits plaintext | **→ fixed**: no secrets in repo; `.env` gitignored; `gitleaks` in pre-commit |

### Correctness / idempotency

| # | Issue | Evidence | Disposition |
|---|---|---|---|
| C1 | **K8s prep applied to the hypervisor, not the VMs**: `roles/proxmox` disables swap, loads `br_netfilter`, writes k8s sysctls on the *Proxmox host* | `roles/proxmox/tasks/main.yml` lines 107–127 | Gone with Talos (VM OS is immutable) |
| C2 | Two competing template roles with different IDs/names (`ubuntu-2404-cloudinit` vs `ubuntu-2404-k8s-template`), one of which **force-destroys VM 9000 on every run** | `roles/proxmox` vs `roles/proxmox_vm_template` ("Force cleanup…") | No templates at all: VMs import a disk image directly |
| C3 | Cloud-init user-data snippet is generated but **never attached** to any VM; hostname hard-coded `k8s-node` | `templates/cloud-init-user-data.yml.j2`, `create_vm.yml` uses `ciuser/sshkeys/ipconfig` only | Dead code; removed |
| C4 | Heavy `shell:` + `failed_when: false` / `ignore_errors` masks failures (`qm resize`, `qm set`, `growpart`, flannel wait) | throughout | Terraform provider handles resize/disk/boot declaratively |
| C5 | VLAN handling is inconsistent: template sets `tag=20`, docs say VMs use `vmbr0` **untagged**, pve-02 has extra `vmbr0v10/v20` bridges | `network_detail.md` "Network Configuration Notes" | ⚠️ **CONFIRM** in Phase 0 (§10). Module takes nullable `vlan_id` so either works |
| C6 | `pve_cluster_enabled: false` in inventory but a cluster playbook exists and README step 4 creates one | `hosts.yml` vs `setup-proxmox-cluster.yml` | ⚠️ **CONFIRM**: plan assumes a **3-node cluster** (single API endpoint). Fallback in §6.2 |
| C7 | Docs drift: `k8s-worker-03` on pve-03 in inventory; docs say pve-03 idle; `connect.sh` lists cp-02/cp-03 that don't exist | `hosts.yml`, `network_detail.md`, `scripts/connect.sh` | Terraform state + `terraform output` become the source of truth; `connect.sh` replaced by `~/.ssh/config` `ProxyJump` |

### Kubernetes

| # | Issue | Disposition |
|---|---|---|
| K1 | kubeadm **1.30.2 pinned** (EOL June 2025), Flannel pulled from `releases/latest` (unpinned), `fix-cni-network` playbook exists because it broke | Talos pins Talos+K8s versions in one place; upgrades are `talosctl upgrade` / `upgrade-k8s` |
| K2 | Single control plane, no VIP; workers join by re-creating tokens each run | 3 control planes + Talos L2 VIP (10.20.0.20) |
| K3 | Unbalanced sizing: pve-01 runs cp + worker (1-core worker!), pve-03 idle | One CP + one worker per node (§5.3) |
| K4 | Ubuntu cloud-init nodes = mutable OS, apt, SSH, unattended-upgrades vs. kubelet pins | Talos: no SSH, no shell, no package manager |

### Hardware / ops (keep in mind, not solved here)

* **e1000e "Hardware Unit Hang" on pve-01** (`docs/pve01_e1000e_fix.md`) is a manual fix. It will
  take down a Talos CP + worker with it. Put the `ethtool --set-priv-flags eno1 s0ix-enabled off` hook
  under config management for the *hosts* (trimmed `homelab` Ansible), and check pve-02/03 have the
  same I219-V. Talos + a 3-CP quorum makes this survivable; the old 1-CP cluster wasn't.
* DNS for infra pointed at Pi-hole (10.20.0.3) with 1.1.1.1 fallback. If pi-b is down, nodes silently
  fall to Cloudflare and lose `.lan` names. For infra VMs use the **router (10.20.0.1)** as primary
  (it's the DHCP/DNS authority in `lab-network`), Pi-hole optional secondary.

### `lab-network` nits spotted in passing (not in scope, but cheap)

* `wireless.tf` declares `openwrt_service "wireless"` with `name = "network"` — same service name as
  `network.tf`'s. Two resources restarting the same service on different triggers; probably intended
  (wifi is under `network` reload) but consider `wifi reload` semantics or merge triggers.
* `variables.tf` default `openwrt_remote = "http://…"` but the tfvars example uses `https://`.
* `.env` contains `PROXMOX_PASS`, Pi creds — unrelated to this repo; move out.

---

## 3. Target architecture

### 3.1 Estate

⚠️ **CONFIRM**: Plan assumes the estate is still **3 × Lenovo M720Q (4c / 16 GB / local-lvm)**:
`pve-01` 10.20.0.10, `pve-02` 10.20.0.11, `pve-03` 10.20.0.12, in one Proxmox cluster. The
dual-socket Xeon chassis in the photo is **not** assumed to be a Proxmox node. If it is (e.g. `pve-04`),
the design doesn't change — add a node to `proxmox_nodes` in tfvars and place VMs on it; sizing in
§5.3 would be revisited (it would become the natural home for the workers).

```
                    Internet ── Plusnet (bridge) ── GL.iNet OpenWrt (10.20.0.1 / 192.168.10.1)
                                                        │ eth1 trunk (VLAN10 home, VLAN20 homelab)
                                                     switch
     ┌──────────────┬──────────────┬──────────────┬──────┴───────┬──────────────┐
   pi-a .2        pi-b .3        pve-01 .10     pve-02 .11     pve-03 .12
   WireGuard      Pi-hole        ┌─────────┐    ┌─────────┐    ┌─────────┐
   (unchanged)    (unchanged)    │cp-01 .21│    │cp-02 .22│    │cp-03 .23│   ← Talos CP, VIP .20
                                 │wk-01 .31│    │wk-02 .32│    │wk-03 .33│   ← Talos workers
                                 └─────────┘    └─────────┘    │bastion.5│   ← NixOS jump host
                                                               └─────────┘
```

### 3.2 IP plan (10.20.0.0/24, DHCP pool is .50–.99 per `lab-network/dhcp.tf`)

| Host | IP | VMID | Node | Notes |
|---|---|---|---|---|
| router | .1 | — | — | gateway, DNS (`lan` domain) |
| pi-a / pi-b | .2 / .3 | — | — | unchanged |
| **bastion** | **.5** | **101** | pve-03 | NixOS; only SSH ingress point for admin |
| pve-01/02/03 | .10–.12 | — | — | unchanged |
| **k8s API VIP** | **.20** | — | floats | Talos shared L2 VIP |
| talos-cp-01..03 | .21–.23 | 201–203 | pve-01..03 | 1 per node |
| talos-wk-01..03 | .31–.33 | 301–303 | pve-01..03 | 1 per node |
| (reserved) | .34–.49 | 3xx | — | future workers, just add to tfvars |

VMID convention: `1xx` infra, `2xx` control plane, `3xx` workers. IDs are cluster-unique so the old
per-node offsets are unnecessary. All IPs static via Proxmox cloud-init (`ip_config`) → **Terraform owns
addressing**; `lab-network` only needs DNS `domain` records (§9).

### 3.3 Repo layout

```
lab-infrastructure/
├── PLAN.md                         # this file
├── README.md
├── .pre-commit-config.yaml         # currently EMPTY — populate (terraform_fmt/validate, tflint, gitleaks)
├── .gitignore                      # same as lab-network + .out/
├── .env.example / env.sh           # PROXMOX_VE_ENDPOINT, PROXMOX_VE_API_TOKEN (bpg reads these natively)
├── modules/
│   └── proxmox-vm/                 # THE reusable module (§4)
│       ├── main.tf  variables.tf  outputs.tf  versions.tf  README.md
├── bastion/                        # root 1: NixOS bastion (own state)
│   ├── versions.tf provider.tf variables.tf main.tf outputs.tf
│   ├── terraform.tfvars.example
├── talos/                          # root 2: Talos VMs + cluster bootstrap (own state)
│   ├── versions.tf provider.tf variables.tf
│   ├── image.tf                    # Image Factory schematic + download
│   ├── vms.tf                      # for_each over var.control_planes / var.workers → module.proxmox-vm
│   ├── cluster.tf                  # talos_* resources
│   ├── outputs.tf                  # kubeconfig/talosconfig → .out/ (gitignored)
│   ├── patches/                    # Talos machine-config patches (yaml, templatefile'd)
│   └── terraform.tfvars.example
└── scripts/
    ├── pve-bootstrap-terraform-access.sh   # idempotent pveum: role + user + token (run once, as root@pam)
    └── pve-trust-ca.sh                     # fetch /etc/pve/pve-root-ca.pem into local trust store

lab-etc/
├── flake.nix  flake.lock           # inputs: nixpkgs (25.05 stable), disko, (sops-nix optional later)
├── hosts/bastion/
│   ├── default.nix                 # imports modules below, hostname, users, static network
│   ├── disko.nix                   # GPT + ESP/ext4 (or single-disk BIOS/GRUB), 20 GB virtio/scsi
│   ├── hardware.nix                # qemu-guest profile, virtio modules, serial console
│   └── vars.json                   # {ip, gateway, dns, ssh_keys…} — single source of truth, read by BOTH flake and terraform
├── modules/
│   ├── base.nix                    # nix settings, gc, timezone Europe/London, journald, minimal pkgs
│   ├── ssh-hardening.nix           # key-only, no root pw, no X11, AllowTcpForwarding yes (jump), AllowUsers
│   ├── firewall.nix                # nftables, allow 22/tcp only (51820/udp behind a flag)
│   └── admin-tools.nix             # talosctl, kubectl, k9s, helm, git, tmux, dig, mtr, tcpdump
├── .pre-commit-config.yaml         # nixfmt-rfc-style, statix, deadnix, gitleaks
└── README.md
```

Why two Terraform roots: blast radius. `terraform destroy` in `talos/` must never touch the bastion,
and the bastion must be rebuildable without the cluster noticing. Both share the module and the same
`.env`. (A third root for the Proxmox user/token was considered and rejected: Terraform managing its
own credential is a chicken-and-egg problem; a 20-line idempotent `pveum` script is clearer.)

---

## 4. The reusable module: `modules/proxmox-vm`

Wraps a single `proxmox_virtual_environment_vm` (bpg). Callers `for_each` over a tfvars map and merge
per-VM overrides onto a shared `defaults` object, so adding a worker is one tfvars entry.

Provider: `bpg/proxmox` `~> 0.113` (0.113.1 published 2026-09-11). Note bpg is mid-rename:
use `proxmox_virtual_environment_vm` (stable; `proxmox_vm` is explicitly "DO NOT USE") and the new
`proxmox_download_file` (the `proxmox_virtual_environment_download_file` name is deprecated).

### 4.1 Interface (sketch — final types in implementation)

```hcl
variable "name"        { type = string }
variable "vm_id"       { type = number }
variable "node_name"   { type = string }
variable "description" { type = string, default = "Managed by Terraform (lab-infrastructure)" }
variable "tags"        { type = list(string), default = [] }

variable "cpu"    { type = object({ cores = number, type = optional(string, "x86-64-v2-AES") }) }
variable "memory" { type = object({ dedicated_mb = number, floating_mb = optional(number, 0) }) }  # 0 = no balloon (Talos)

variable "disk" {
  type = object({
    datastore_id = optional(string, "local-lvm")
    size_gb      = number
    interface    = optional(string, "scsi0")
    import_from  = optional(string)   # id of proxmox_download_file (content_type = "import")  — preferred
    file_id      = optional(string)   # legacy: "local:iso/foo.img" when PVE < 8.4
    discard      = optional(string, "on")
    ssd          = optional(bool, true)
  })
}

variable "network" {
  type = object({
    bridge      = optional(string, "vmbr0")
    vlan_id     = optional(number)     # null = untagged; see C5
    mac_address = optional(string)
    model       = optional(string, "virtio")
  })
}

variable "cloud_init" {                # null = no cloud-init drive
  type = object({
    datastore_id = optional(string, "local-lvm")
    ipv4_cidr    = string              # "10.20.0.21/24"
    ipv4_gateway = string
    dns_servers  = optional(list(string), ["10.20.0.1"])
    dns_domain   = optional(string, "lan")
    username     = optional(string)
    ssh_keys     = optional(list(string), [])
    user_data_file_id = optional(string)   # snippet id (needs SSH on provider) — unused by default
  })
  default = null
}

variable "agent_enabled"   { type = bool,   default = true }
variable "on_boot"         { type = bool,   default = true }
variable "startup"         { type = object({ order = number, up_delay = optional(number, 0) }), default = null }
variable "bios"            { type = string, default = "seabios" }   # "ovmf" adds efi_disk
variable "machine"         { type = string, default = "q35" }
variable "serial_console"  { type = bool,   default = true }        # serial0 + vga serial0
variable "stop_on_destroy" { type = bool,   default = true }
variable "protection"      { type = bool,   default = false }       # set true for bastion

output "vm_id"          { }
output "name"           { }
output "ipv4_address"   { }   # from cloud_init.ipv4_cidr (deterministic; don't depend on guest agent)
output "mac_address"    { }
```

Design rules for the module:

* **No provisioners, no SSH.** Everything via the PVE API. (bpg only needs SSH for snippets/direct
  file uploads, which we avoid.)
* **Deterministic IPs**: output the configured address, never the agent-reported one, so `talos/`
  can depend on it before the VM is up.
* `lifecycle { ignore_changes = [ initialization[0].user_account ] }`-style guards only where PVE
  is known to rewrite attributes (add during implementation based on plan noise).
* Validation blocks: `vm_id` in 100–999999, `size_gb >= 8`, `ipv4_cidr` is a CIDR.
* Module README with a copy-pasteable `for_each` example.

### 4.2 Root-level pattern (both roots)

```hcl
# terraform.tfvars (gitignored) — everything you'd want to tweak lives here
proxmox_endpoint = "https://10.20.0.10:8006/"
vm_defaults = { cpu_type = "x86-64-v2-AES", datastore_id = "local-lvm", bridge = "vmbr0", vlan_id = null, gateway = "10.20.0.1", dns = ["10.20.0.1"] }

control_planes = {
  "talos-cp-01" = { vm_id = 201, node = "pve-01", ip = "10.20.0.21", cores = 2, memory_mb = 3072, disk_gb = 20 }
  "talos-cp-02" = { vm_id = 202, node = "pve-02", ip = "10.20.0.22", cores = 2, memory_mb = 3072, disk_gb = 20 }
  "talos-cp-03" = { vm_id = 203, node = "pve-03", ip = "10.20.0.23", cores = 2, memory_mb = 3072, disk_gb = 20 }
}
workers = {
  "talos-wk-01" = { vm_id = 301, node = "pve-01", ip = "10.20.0.31", cores = 4, memory_mb = 8192, disk_gb = 50 }
  # …
}
```

```hcl
# vms.tf
module "control_plane" {
  source   = "../modules/proxmox-vm"
  for_each = var.control_planes
  name = each.key; vm_id = each.value.vm_id; node_name = each.value.node
  cpu    = { cores = each.value.cores, type = var.vm_defaults.cpu_type }
  memory = { dedicated_mb = each.value.memory_mb }
  disk   = { size_gb = each.value.disk_gb, import_from = proxmox_download_file.talos[each.value.node].id }
  network    = { bridge = var.vm_defaults.bridge, vlan_id = var.vm_defaults.vlan_id }
  cloud_init = { ipv4_cidr = "${each.value.ip}/24", ipv4_gateway = var.vm_defaults.gateway, dns_servers = var.vm_defaults.dns }
  tags = ["talos", "control-plane"]
}
```

---

## 5. Talos Kubernetes (`talos/` root)

Provider: `siderolabs/talos` `~> 0.11` (0.11.0 stable; 0.12 in beta). Talos **v1.14.0** (latest
stable at time of writing) and its default Kubernetes version; pin both as tfvars.

### 5.1 Image

* Use **Image Factory** with a schematic that adds `siderolabs/qemu-guest-agent` (graceful shutdown,
  IP reporting in the PVE UI). `talos_image_factory_schematic` resource → id;
  `data.talos_image_factory_urls` (platform `nocloud`, arch `amd64`) → `urls.disk_image` rather than
  hand-building the URL; `nocloud-amd64.raw.gz` artefact (verified available for v1.14.0).
  bpg `proxmox_download_file` with
  `decompression_algorithm = "gz"`, `content_type = "import"` (PVE ≥ 8.4; else `iso` + `.img` name —
  Phase 0 check), **one per node** (local datastores aren't shared).
* `install.image = factory.talos.dev/installer/<schematic>:v1.14.0` in the machine config so
  upgrades keep the extension.
* Platform `nocloud` → Talos reads hostname/static IP from the Proxmox cloud-init drive the module
  creates. No DHCP dependency, no MAC reservations.

### 5.2 Cluster resources

```
talos_machine_secrets
data.talos_machine_configuration   (×2: controlplane, worker; cluster_endpoint = https://10.20.0.20:6443)
talos_machine_configuration_apply  for_each node — node = ip, config_patches = [common, role, per-node]
talos_machine_bootstrap            on talos-cp-01 (depends on all CP applies)
talos_cluster_kubeconfig           → local_sensitive_file .out/kubeconfig
data.talos_client_configuration    → local_sensitive_file .out/talosconfig
data.talos_cluster_health          (optional gate; can be flaky on first bootstrap — make it a tfvar)
```

Patches (`talos/patches/*.yaml.tftpl`):

* `common`: `machine.install.disk: /dev/sda`, `install.image` (above), `time.servers` (router or
  pool.ntp.org), `network.nameservers`, `kubelet.extraArgs` (none initially), `sysctls` none.
* `controlplane`: `machine.network.interfaces[0].deviceSelector.physical: true` + `vip.ip: 10.20.0.20`;
  `cluster.allowSchedulingOnControlPlanes: false` (⚠️ **CONFIRM** — see §5.3 alt).
* `per-node`: `machine.network.hostname`.
* CNI: **Talos default (Flannel) + kube-proxy** for the first cut. Rationale: minimal moving parts,
  matches what you know, one less thing to debug on first bootstrap. Cilium is a real upgrade
  (kube-proxy replacement, Hubble, netpol) but changing CNI later means a rebuild — so ⚠️ **CONFIRM**
  before bootstrap: if you want Cilium, set `cluster.network.cni.name: none`, `proxy.disabled: true`,
  and install Cilium via Flux as the very first Kustomization (documented in the runbook).
* Storage class: none in this pass (`local-path-provisioner` or Longhorn via Flux later).

Ordering: `talos_machine_configuration_apply` `depends_on = [module.control_plane, module.worker]`.
Talos nodes come up in maintenance mode within ~30 s; the provider retries.

### 5.3 Sizing (per 4c/16 GB node; pve-03 is 32 GB — confirmed 2027-01-02)

| VM | vCPU | RAM | Disk | Notes |
|---|---|---|---|---|
| talos-cp-01/02 | 2 | 3 GB | 20 GB | etcd + apiserver only; Talos minimum is 2 GB |
| talos-wk-01/02 | 4 | 8 GB | 50 GB | CPU overcommit is fine; RAM is not |
| talos-cp-03 | 2 | **4 GB** | 20 GB | pve-03 is 32 GB; headroom for etcd/apiserver |
| talos-wk-03 | 4 | **16 GB** | 50 GB | Hosts the Monty KubeVirt VM (8 Gi guest) + virt-launcher + system pods |
| bastion (pve-03 only) | 2 | 2 GB | 20 GB | 2 GB needed for nixos-anywhere kexec; negligible on a 32 GB host |
| **Total pve-01/02** | 6 | **11 GB** | | leaves ~5 GB for PVE host |
| **Total pve-03** | 8 | **22 GB** | | leaves ~10 GB for PVE host |

Sizes live in `talos/terraform.tfvars.example` / `bastion/terraform.tfvars.example`
(copy to the gitignored `terraform.tfvars`). Memory changes need a VM reboot after apply.

Alternative if 6 VMs feels heavy: **3 control planes with `allowSchedulingOnControlPlanes: true`**
(3 × 4c/10 GB), no dedicated workers. Fewer VMs, same HA. Trade-off: workloads share nodes with etcd.
Either shape is a tfvars change; the HCL is identical.

### 5.4 Outputs / handoff

* `.out/kubeconfig`, `.out/talosconfig` (gitignored, `0600`). Copy to bastion with `scp` (Phase 3) so
  `kubectl`/`talosctl` work from there; later: sops-nix.
* `terraform output -json nodes` → name/ip/vmid table, replaces `network_detail.md` and `connect.sh`.
* Flux bootstrap (`homelab/flux/install-flux.sh` → `gluk0/homelab-cluster`) is run **manually once**
  after Phase 3, not from Terraform.

---

## 6. Proxmox prerequisites & access

### 6.1 Least-privilege Terraform identity (replaces S1)

`scripts/pve-bootstrap-terraform-access.sh`, run once on any cluster node as root (idempotent):

```
pveum role add Terraform -privs "Datastore.Allocate Datastore.AllocateSpace Datastore.AllocateTemplate \
  Datastore.Audit Pool.Allocate Sys.Audit Sys.Console Sys.Modify SDN.Use VM.Allocate VM.Audit VM.Clone \
  VM.Config.CDROM VM.Config.Cloudinit VM.Config.CPU VM.Config.Disk VM.Config.HWType VM.Config.Memory \
  VM.Config.Network VM.Config.Options VM.Migrate VM.Monitor VM.PowerMgmt User.Modify"
pveum user add terraform@pve
pveum aclmod / -user terraform@pve -role Terraform
pveum user token add terraform@pve provider --privsep 0     # token inherits the *limited* user's perms
```

Result goes into `lab-infrastructure/.env` as `PROXMOX_VE_API_TOKEN='terraform@pve!provider=<uuid>'`
(bpg reads `PROXMOX_VE_ENDPOINT`, `PROXMOX_VE_API_TOKEN`, `PROXMOX_VE_INSECURE` natively — no
`TF_VAR_` plumbing needed). Privilege list to be re-checked against the bpg 0.113 docs during
implementation (`Sys.Modify` + `Sys.Audit` are required by `download_file`).

### 6.2 Cluster vs. standalone

Assumed: **clustered**, single `endpoint = https://10.20.0.10:8006/`, `node_name` selects placement.
If Phase 0 finds standalone nodes: three `provider "proxmox" { alias = "pve01" … }` blocks and one
module call per node (Terraform can't `for_each` providers). Design the roots so the VM maps are
grouped by node to make that swap mechanical.

### 6.3 Other node-side prerequisites (Phase 0 checklist)

* `pveversion` ≥ 8.4 → enable **Import** content type on `local` (Datacenter → Storage → local →
  Content). Otherwise use the `iso` + `.img` workaround in the module (`file_id`).
* Confirm `vmbr0` config on each node (`cat /etc/network/interfaces`): VLAN-aware? Is the host IP on
  `vmbr0` or `vmbr0.20`? Decides `vm_defaults.vlan_id` (null vs 20). Make all three nodes identical
  (pve-02's `vmbr0v10/v20` bridges are a smell).
* `qm list` on all nodes — record any existing VMIDs to avoid collisions (old 100/101/201/301 and
  template 9000 will need destroying; **back up anything you care about first**).
* Free space on `local-lvm` per node (need ≈ 75 GB/node for the plan above).
* Root CA: `scp pve-01:/etc/pve/pve-root-ca.pem` → trust locally (`scripts/pve-trust-ca.sh`), so
  `insecure = false`. Endpoint must then be a name/IP present in the node cert SAN (IP is, by default).

---

## 7. NixOS bastion (`bastion/` root + `lab-etc`)

### 7.1 Provisioning approach — decision

Two viable paths were evaluated:

| | **A. nixos-anywhere (chosen)** | B. Pre-built image |
|---|---|---|
| Flow | TF creates VM from a stock **Debian 13 genericcloud** image (URL → `proxmox_download_file`, cloud-init SSH key). TF then calls the `nixos-anywhere//terraform/all-in-one` module: kexec into NixOS installer → disko partitions → install flake → on later applies runs `nixos-rebuild switch` when the flake output changes. | `nix build` a qcow2 (nixos-generators), get it onto the node, `import_from`, then `nixos-rebuild --target-host` for changes. |
| Terraform-only? | Yes — single `terraform apply` from zero to configured bastion | No — image must be hosted/scp'd; the `import` content type upload path without SSH is unproven |
| Config drift | None: what's running is always `nixosConfigurations.bastion` | Image ≠ flake unless rebuilt every time |
| Cost | Needs `nix` on the laptop (needed anyway); first install ~5–10 min; kexec needs ~2 GB RAM | Faster boot; more plumbing |

Path A is chosen. Fallback to B if kexec misbehaves under KVM on the M720Qs (it normally doesn't).
`instance_id = <vm_id>` so re-creating the VM re-installs, but config changes don't.

### 7.2 Single source of truth: `lab-etc/hosts/bastion/vars.json`

```json
{ "hostname": "bastion", "ip": "10.20.0.5", "prefix": 24, "gateway": "10.20.0.1",
  "dns": ["10.20.0.1"], "domain": "lan", "interface": "ens18",
  "admin_user": "rich", "ssh_authorized_keys": ["ssh-ed25519 AAAA… rich@laptop"] }
```

* Flake reads it with `builtins.fromJSON (builtins.readFile ./vars.json)` → static networking, users.
* `bastion/main.tf` reads it with `jsondecode(file(var.lab_etc_path + "/hosts/bastion/vars.json"))`
  → VM IP for `cloud_init`, `target_host` for nixos-anywhere. `lab_etc_path` is a tfvar
  (default `../../lab-etc`). No `special_args`, so the flake stays buildable standalone
  (`nix build .#nixosConfigurations.bastion.config.system.build.toplevel`).

### 7.3 NixOS configuration (minimal bastion)

* `nixpkgs` **25.05** stable, flakes enabled, `nix.gc.automatic`, `nix.optimise`.
* `hardware.nix`: `profiles/qemu-guest.nix`, `services.qemuGuest.enable = true`, virtio,
  `boot.kernelParams = ["console=ttyS0,115200"]` (matches module `serial_console`).
* `disko.nix`: single disk `/dev/sda`, GPT, 512 M ESP + ext4 root; `boot.loader.grub` with EFI **or**
  BIOS — align with module `bios` (default `seabios` → GRUB BIOS on GPT with a 1 M BIOS-boot partition;
  simplest, no OVMF/efidisk).
* `ssh-hardening.nix`: `PasswordAuthentication false`, `KbdInteractiveAuthentication false`,
  `PermitRootLogin prohibit-password` (needed by nixos-anywhere/`nixos-rebuild --target-host root@`),
  `AllowUsers root rich`, `X11Forwarding false`, `AllowTcpForwarding yes` (jump), `AllowAgentForwarding no`
  (use `ProxyJump`, not agent forwarding), `GatewayPorts no`, `MaxAuthTries 3`, `LogLevel VERBOSE`,
  ed25519 host key only, `ClientAliveInterval 300`.
* `firewall.nix`: `networking.nftables.enable`, allow `22/tcp` only. `51820/udp` behind an option
  (`lab.wireguard.enable = false`) for a future move of WireGuard off pi-a.
* `users`: `rich` in `wheel`, `security.sudo.wheelNeedsPassword = false`, `mutableUsers = false`,
  keys from `vars.json`; root has the same keys (deploy path).
* `admin-tools.nix`: `talosctl kubectl k9s kubernetes-helm git tmux vim dig mtr tcpdump jq yq`.
  **No** terraform on the bastion — the laptop stays the control machine (applying `lab-network`
  from inside the network is deliberate; see its README).
* `services.fail2ban` — **not** included (key-only auth, behind WireGuard/LAN). Add if ever exposed.
* `system.autoUpgrade` — off by default; you deploy via `terraform apply` in `bastion/` (which runs
  `nixos-rebuild switch`) or `nixos-rebuild switch --flake ../lab-etc#bastion --target-host root@10.20.0.5`.
* Timezone `Europe/London`, `networking.domain = "lan"`, `networking.search = ["lan"]`.

### 7.4 Client side

Replace `homelab/scripts/connect.sh` with `~/.ssh/config`:

```
Host bastion
  HostName 10.20.0.5
  User rich
  IdentityFile ~/.ssh/id_ed25519_homelab
Host pve-01 pve-02 pve-03 10.20.0.*
  ProxyJump bastion
  IdentityFile ~/.ssh/id_ed25519_homelab
```

(`Match` on WireGuard vs LAN can skip the jump when local — optional.)

---

## 8. Secrets, state, hygiene

* **Secrets**: only in `.env` (gitignored; loaded by `env.sh` exactly like `lab-network`). Contents:
  `PROXMOX_VE_ENDPOINT`, `PROXMOX_VE_API_TOKEN`, optionally `PROXMOX_VE_INSECURE`. Nothing else.
* **State** contains Talos PKI + kubeconfig ⇒ treat `*.tfstate` as secret. Local state, gitignored,
  same as `lab-network`. ⚠️ **CONFIRM** whether to add a remote backend later (HCP Terraform free tier,
  or S3-compatible R2/B2). At minimum: `cp *.tfstate` into an encrypted backup after each apply.
* `.gitignore`: `.terraform/`, `*.tfstate*`, `*.tfvars` (not `*.example`), `.env`, `.out/`, `crash.log`.
* **pre-commit** (`lab-infrastructure`): `terraform_fmt`, `terraform_validate`, `terraform_docs`
  (module README), `tflint`, `gitleaks`, `end-of-file-fixer`, `trailing-whitespace`. The existing file is
  0 bytes — this is the content it should get. (`lab-etc`): `nixfmt-rfc-style`, `statix`, `deadnix`,
  `gitleaks`.
* Versions pinned: `terraform ~> 1.15`, `bpg/proxmox ~> 0.113`, `siderolabs/talos ~> 0.11`,
  `hashicorp/local`, `hashicorp/null` as needed; `.terraform.lock.hcl` committed.

---

## 9. Cross-repo follow-ups (`lab-network`)

Not blocking Phase 1–3 but should land alongside:

1. **DNS names** in `dhcp.tf`: `config domain` entries for `bastion`, `talos-cp-0{1,2,3}`,
   `talos-wk-0{1,2,3}`, `k8s` (→ .20), `pve-0{1,2,3}` so `talosctl -n talos-cp-01.lan` and
   `https://k8s.lan:6443` work. (Keep `option domain 'lan'` — fixes S5 for free.)
2. **Firewall tightening** (S4): change `home → homelab` forwarding to explicit rules:
   `home → 10.20.0.5:22/tcp` (bastion) and `home → <ingress VIP>:80,443` once there is one. Drop the
   blanket `forwarding home_to_homelab`. Keep `homelab → wan`, `homelab → home` (or restrict too).
3. Move `PROXMOX_PASS`/Pi creds out of `lab-network/.env`.

And in `homelab` (Ansible): delete `roles/proxmox_vm_*`, `roles/k8s-*`, `playbooks/*k8s*`,
`playbooks/create_vm_template.yml`, `scripts/connect.sh`, `docs/network_detail.md`; keep
`setup-proxmox.yml` (host repos/DNS/NTP, **add the e1000e hook**), `setup-proxmox-cluster.yml`,
`setup-pis.yml`. Rename to `lab-hosts` if you want the naming to line up.

---

## 10. Implementation phases (each has an acceptance test)

### Phase 0 — Discovery & prerequisites (manual, ~1 h)

- [ ] Resolve every ⚠️ **CONFIRM**: estate (§3.1), cluster (§6.2), VLAN mode (§6.3), cluster shape &
      CNI (§5.3, §5.2), state backend (§8).
- [ ] On pve-01: `pveversion -v | head -1`, `pvecm status`, `cat /etc/network/interfaces`,
      `pvesm status`, `qm list` (all nodes). Record in `README.md` "Estate facts".
- [ ] Enable `Import` content on `local` (if PVE ≥ 8.4).
- [ ] Run `scripts/pve-bootstrap-terraform-access.sh`; populate `lab-infrastructure/.env`.
- [ ] Trust PVE root CA locally.
- [ ] Laptop tooling: `nix` (Determinate installer, flakes on), `talosctl`, `kubectl`, `tflint`.
      (Currently missing: nix, talosctl, kubectl, tflint. Present: terraform 1.15.9, pre-commit.)
- [ ] Destroy legacy VMs 100/101/201/301 and template 9000 after backing up anything needed.
- **Accept**: `curl -s --cacert pve-root-ca.pem -H "Authorization: PVEAPIToken=$PROXMOX_VE_API_TOKEN" https://10.20.0.10:8006/api2/json/nodes | jq '.data[].node'` lists all nodes.

### Phase 1 — Scaffold `lab-infrastructure` + module

- [ ] `git init`, `.gitignore`, `.env.example`, `env.sh`, `.pre-commit-config.yaml` (populate), `README.md`.
- [ ] `modules/proxmox-vm` per §4 with `validation` blocks and README (terraform-docs).
- [ ] `terraform validate` + `tflint` clean; `pre-commit run -a` clean.
- **Accept**: a throwaway root with one Debian cloud-image VM plans, applies, gets its static IP,
      reports the agent, destroys cleanly. (Delete the throwaway root afterwards.)

### Phase 2 — `lab-etc` flake + `bastion/` root

- [ ] `lab-etc`: flake with `nixosConfigurations.bastion` per §7.3, `vars.json`, disko, pre-commit.
      `nix flake check` and `nix build .#nixosConfigurations.bastion.config.system.build.toplevel` pass.
- [ ] `bastion/`: Debian 13 genericcloud `proxmox_download_file` (pve-03), `module.proxmox-vm`
      (vm_id 101, `protection = true`, `startup.order = 1`), `nixos-anywhere//terraform/all-in-one`
      wired to `../../lab-etc`, `target_host` from `vars.json`.
- [ ] `terraform apply` → VM boots Debian → kexec → NixOS installed → reboot → `ssh rich@10.20.0.5`.
- [ ] Change something trivial in the flake (e.g. add `htop`), `terraform apply` again → `nixos-rebuild
      switch` runs, no VM replacement.
- [ ] Add `~/.ssh/config` `ProxyJump`; `ssh pve-01` via bastion works from the home VLAN.
- [ ] `lab-network`: add `bastion` DNS record.
- **Accept**: `ssh -J bastion root@10.20.0.10 hostname` → `pve-01`; `nmap -p- 10.20.0.5` shows only 22.

### Phase 3 — `talos/` root

- [ ] `image.tf`: schematic (qemu-guest-agent) + `proxmox_download_file` per node.
- [ ] `vms.tf`: `control_planes` + `workers` maps → module, per §4.2 / §5.3.
- [ ] `patches/`, `cluster.tf`, `outputs.tf` per §5.2. `cluster_health` gated by a tfvar (off first run).
- [ ] `terraform apply` (expect ~5 min). `talosctl --talosconfig .out/talosconfig -n 10.20.0.21 health`.
- [ ] `KUBECONFIG=.out/kubeconfig kubectl get nodes -o wide` → 6 Ready nodes; VIP reachable:
      `curl -k https://10.20.0.20:6443/version`.
- [ ] Power off pve-01 for 2 minutes → API still answers on the VIP, etcd healthy (`talosctl etcd members`).
- [ ] `scp .out/{kubeconfig,talosconfig} bastion:` ; `ssh bastion kubectl get nodes` works.
- [ ] Add a 4th worker **only by editing tfvars**; apply; node joins. Remove it; apply; node gone
      (Talos provider handles `talosctl reset`? — no: document the manual `talosctl reset` +
      `kubectl delete node` step before removing from tfvars; that's a known provider limitation).
- [ ] `lab-network`: DNS records for nodes + `k8s`.
- [ ] Flux bootstrap (manual, existing script) against the new cluster.
- **Accept**: all of the above green; `terraform plan` in both roots is empty (no drift).

### Phase 4 — Retire legacy & harden

- [ ] Trim `homelab` per §9; add e1000e hook to `setup-proxmox.yml`; update its README to point here.
- [ ] `lab-network` firewall tightening (S4).
- [ ] Purge creds from `lab-network/.env`.
- [ ] Decide/implement remote state or a backup routine.
- [ ] Write `RUNBOOK.md`: Talos upgrade (`talosctl upgrade --image …` per node, then
      `upgrade-k8s`), rebuild bastion (`terraform taint`/`-replace` on the VM ⇒ reinstall), add/remove
      worker, rotate the PVE token, recover if `pve-01` (API endpoint) is down (point `endpoint` at
      another node — state is cluster-scoped so this is safe).

---

## 11. Risks & mitigations

| Risk | Mitigation |
|---|---|
| Wrong VLAN assumption → VMs boot with no network | Phase 0 check; `vlan_id` is a single tfvar; test with the Phase 1 throwaway VM first |
| `import` content type unsupported (PVE < 8.4) | Module supports `file_id` path; `download_file` with `.img` in `iso` |
| bpg resource rename churn before v1.0 | Pin `~> 0.113`; module isolates the resource so a rename is one file |
| Talos `cluster_health` data source flaps during bootstrap | Off by default via tfvar; use `talosctl health` manually |
| Kexec fails in nixos-anywhere | Fallback path B (§7.1); or boot the NixOS ISO and run `nixos-anywhere` against it |
| pve-01 e1000e hang during bootstrap | Bootstrap from pve-02's API endpoint if it happens; fix the host hook in Phase 4 |
| Memory pressure on 16 GB hosts | Sizing leaves ≥ 3 GB; no ballooning on Talos; watch `free -m` on hosts after Phase 3; fall back to the 3-CP-only shape |
| State loss = lose Talos PKI | Backup after apply; `talosctl gen secrets` recovery is a rebuild — hence remote state question |

---

## 12. Decision log (defaults chosen in your absence — confirm or override)

| # | Decision | Default | Alternatives |
|---|---|---|---|
| D1 | Estate | 3 × M720Q, clustered; Xeon box not included; **pve-03 has 32 GB** (confirmed 2027-01-02), pve-01/02 16 GB | add `pve-04` |
| D2 | Cluster shape | 3 CP + 3 workers; pve-01/02: CP 3 G + wk 8 G, **pve-03: CP 4 G + wk 16 G** (32 GB host, hosts Monty) | 3 schedulable CPs only |
| D3 | CNI | Talos default Flannel + kube-proxy | Cilium (decide **before** first bootstrap) |
| D4 | Bastion install | nixos-anywhere from Debian cloud image | pre-built qcow2 |
| D5 | Bastion placement | pve-03 (historically idle), VMID 101, 2c/2G/20G | any |
| D6 | WireGuard | stays on pi-a | move to bastion (flag exists) |
| D7 | Address ownership | Terraform static via cloud-init; DNS names in `lab-network` | DHCP reservations |
| D8 | DNS for infra | router 10.20.0.1 primary | Pi-hole primary |
| D9 | Domain | `lan` (already served) | `lab.internal` |
| D10 | Terraform roots | two (`bastion/`, `talos/`) sharing one module | single root |
| D11 | State | local, gitignored, backed up | HCP / S3-compatible remote |
| D12 | TLS to PVE | trust `pve-root-ca.pem`; `insecure=false` | `insecure=true` as before |
| D13 | Proxmox host config | stays in (trimmed) Ansible, out of scope here | bpg `node_*` resources later |
