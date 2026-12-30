# lab-infrastructure

## Proxmox web UI

| Node | LAN URL |
| --- | --- |
| `pve-01` | https://10.20.0.10:8006/ |
| `pve-02` | https://10.20.0.11:8006/ |
| `pve-03` | https://10.20.0.12:8006/ |

## Bastion

```sh
cd bastion
terraform init && terraform apply
terraform output -raw ssh_config_snippet >> ~/.ssh/config
ssh bastion
```

## Talos cluster

```sh
cd talos
terraform apply     
export TALOSCONFIG=$PWD/.out/talosconfig KUBECONFIG=$PWD/.out/kubeconfig
talosctl health
kubectl get nodes -o wide
terraform output dns_records             
```
## Development

```sh
pre-commit install
pre-commit run -a
```
