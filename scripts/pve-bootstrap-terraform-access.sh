#!/usr/bin/env bash
# Creates a least-privilege Proxmox identity for Terraform. Idempotent.
# Run ONCE on any node of the cluster as root:
#   ssh root@10.20.0.10 'bash -s' < scripts/pve-bootstrap-terraform-access.sh
#
# Prints the API token exactly once (Proxmox never shows it again). Put it in .env as
#   PROXMOX_VE_API_TOKEN='terraform@pve!provider=<uuid>'
set -euo pipefail

ROLE="Terraform"
USER="terraform@pve"
TOKEN="provider"

# Privileges required by bpg/proxmox for VM lifecycle, cloud-init and download-url imports.
# NOTE: VM.Monitor is not a valid PVE privilege (verified against the live cluster's
# /access/roles); VM console/monitor access is covered by VM.Console, which we don't need here.
PRIVS="Datastore.Allocate Datastore.AllocateSpace Datastore.AllocateTemplate Datastore.Audit \
Pool.Allocate Pool.Audit SDN.Use Sys.Audit Sys.Console Sys.Modify User.Modify \
VM.Allocate VM.Audit VM.Clone VM.Config.CDROM VM.Config.Cloudinit VM.Config.CPU VM.Config.Disk \
VM.Config.HWType VM.Config.Memory VM.Config.Network VM.Config.Options VM.Migrate VM.PowerMgmt \
VM.GuestAgent.Audit VM.GuestAgent.Unrestricted"

if pveum role list --output-format json | grep -q "\"roleid\":\"${ROLE}\""; then
  echo "role ${ROLE} exists; updating privileges"
  pveum role modify "${ROLE}" -privs "${PRIVS}"
else
  pveum role add "${ROLE}" -privs "${PRIVS}"
fi

if pveum user list --output-format json | grep -q "\"userid\":\"${USER}\""; then
  echo "user ${USER} exists"
else
  pveum user add "${USER}" --comment "Terraform (lab-infrastructure)"
fi

pveum aclmod / -user "${USER}" -role "${ROLE}"

if pveum user token list "${USER}" --output-format json | grep -q "\"tokenid\":\"${TOKEN}\""; then
  echo "token ${USER}!${TOKEN} already exists; to rotate: pveum user token remove ${USER} ${TOKEN}"
else
  echo "creating token ${USER}!${TOKEN} — record the value now, it is shown only once:"
  # privsep 0: token has the same (already limited) permissions as the user.
  pveum user token add "${USER}" "${TOKEN}" --privsep 0 --comment "lab-infrastructure"
fi
