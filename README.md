# lab-infrastructure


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
