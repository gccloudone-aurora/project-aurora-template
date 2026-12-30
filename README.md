# Project Aurora Template

Template for deploying an Aurora environment: a private AKS cluster with its own virtual network, the Azure resources the Aurora platform components need, and the Argo CD secrets that connect the cluster to the management Argo CD.

## Layout

| Folder                     | Contents                                                                     |
|----------------------------|------------------------------------------------------------------------------|
| `infrastructure/prod/`     | Terraform for the cluster and its Azure resources. One copy per environment. |
| `infrastructure/non-prod/` | Placeholder. Use `prod/` as the starting point for every environment.        |
| `platform/`                | GitOps configuration for clusters, solutions and namespaces.                 |

The Terraform uses these modules:

- [terraform-kubernetes-azure-environment](https://github.com/gccloudone-aurora-iac/terraform-kubernetes-azure-environment) for the network, AKS cluster, PIM and platform infrastructure
- [terraform-aurora-azure-environment-argo-secrets](https://github.com/gccloudone-aurora-iac/terraform-aurora-azure-environment-argo-secrets) for the Argo CD Key Vault secrets
- [terraform-azure-key-vault](https://github.com/gccloudone-aurora-iac/terraform-azure-key-vault), [terraform-azure-service-principal](https://github.com/gccloudone-aurora-iac/terraform-azure-service-principal), [terraform-aurora-azure-resource-names](https://github.com/gccloudone-aurora-iac/terraform-aurora-azure-resource-names) and [terraform-kubernetes-cluster-register](https://github.com/gccloudone-aurora-iac/terraform-kubernetes-cluster-register)

## Prerequisites

- Terraform 1.11.1 or later, the Azure CLI and [kubelogin](https://azure.github.io/kubelogin/). The Kubernetes provider gets its token through `kubelogin` using your Azure CLI login.
- A storage account and container for the Terraform state (`backend.tf` uses the `azurerm` backend).
- These DNS zones in the same subscription, which the configuration reads but does not create:
  - the public zone for your domain (`var.domain`), used by cert-manager
  - `privatelink.canadacentral.azmk8s.io`
  - `privatelink.blob.core.windows.net`
  - `privatelink.vaultcore.azure.net`
- The identity that runs Terraform needs Owner on the subscription (it creates role assignments) and these Microsoft Graph application permissions for PIM on the cluster admins group:
  - `RoleManagementPolicy.ReadWrite.AzureADGroup`
  - `PrivilegedEligibilitySchedule.ReadWrite.AzureADGroup`

## Deploy

1. Copy `infrastructure/prod/` to a folder for your environment.

2. Fill in the placeholders:

   | File            | What to set                                                                                                                                            |
   |-----------------|--------------------------------------------------------------------------------------------------------------------------------------------------------|
   | `data.tf`       | `<FILLIN_RESOURCE_GROUP_NAME>`: the resource group of each DNS zone                                                                                    |
   | `locals.tf`     | `owner`: object ID of the owner of the cluster admins Entra group                                                                                      |
   | `locals.tf`     | `vnet_address_space` and each subnet's `address_prefixes` (the `XX.XXX.X.X` values). A `/22` fits the default subnets, including the `/23` pod subnet. |
   | `locals.tf`     | Grafana `admin` groups and the namespace annotations (optional)                                                                                        |
   | `kubernetes.tf` | `node_pools` sizes and limits, if the defaults don't fit                                                                                               |

3. Copy the example variable files and fill them in:

   ```bash
   cp terraform.tfvars.example terraform.tfvars                  # environment, tags, domain
   cp kubernetes.auto.tfvars.example kubernetes.auto.tfvars      # DNS servers, service principals, PIM approvers
   cp aurora.auto.tfvars.example aurora.auto.tfvars              # platform tags and component secrets
   ```

   Terraform loads all three automatically. `aurora.auto.tfvars` holds secrets; `.gitignore` excludes the real files, so don't rename them to something it doesn't cover.

4. Initialize with your state backend and apply:

   ```bash
   az login
   terraform init \
     -backend-config="resource_group_name=<state-rg>" \
     -backend-config="storage_account_name=<state-account>" \
     -backend-config="container_name=<state-container>" \
     -backend-config="key=<environment>.tfstate"
   terraform plan -out tfplan
   terraform apply tfplan
   ```

5. Create the Argo CD Key Vault secrets that Terraform can't generate (next section).

## Secrets to create by hand

The cluster config in `platform/clusters/` reads its settings from the Argo CD Key Vault (`<FILLIN_ARGO_KV>`). Terraform creates most of those secrets. Create these yourself after the first apply, each named `<prefix>-<suffix>`, where `<prefix>` is the prefix of the secrets Terraform created in the same vault (`<FILLIN_ARGO_KV_PREFIX>`):

| Suffix                                                                      | Value                                                                    |
|-----------------------------------------------------------------------------|--------------------------------------------------------------------------|
| `cluster-admins`                                                            | Object ID of the `<…>-AKS-cluster-admins` Entra group the module creates |
| `github-username`, `github-password`                                        | Credentials Argo CD uses to read your Git repositories                   |
| `grafana-owner-name`, `grafana-owner-email`                                 | Primary Grafana contact                                                  |
| `grafana-owner2-name`, `grafana-owner2-email`                               | Secondary Grafana contact                                                |
| `grafana-dev-name`, `grafana-dev-email`                                     | Development team contact                                                 |
| `grafana-trivy-webhook-auth`                                                | Authentication for the Trivy webhook into Grafana                        |
| `alertmanager-msteamsv2-prod-critical`, `alertmanager-msteamsv2-prod-major` | Microsoft Teams webhook URLs for critical and major prod alerts          |

## Notes

- **Management cluster:** the template's cluster config runs both Argo CD instances (platform and solution), the Loki server and Thanos Query. The `Management cluster only` sections at the end of `aurora.tf` create the workload identities for both Argo CD instances and Loki's storage container and secrets (`-loki-sa-name`, `-loki-sa-key`). For a cluster that doesn't run them, delete everything after that banner and turn those components off in the cluster config.
- **Network:** the module creates the virtual network and subnets. It requires the `RouteServerSubnet`, `apiserver`, `loadbalancer`, `gateway`, `system`, `general` and `infrastructure` subnets; the template also adds a `pod` subnet for Azure CNI.
- **Pod subnet ID:** `pod_subnet_id` is built from the module's resource names, because the node pools that use it are inputs to the same module that creates the subnet. If you change `user_defined` or the naming convention in `kubernetes.tf`, update `aks_azure_resource_names` in `resource_names.tf` to match.
- **API server VNet integration** is enabled. On an existing cluster that doesn't have it, turning it on is one-way and needs an `az aks stop` and `az aks start` right after the apply.
- **Cluster admins:** users and groups in `cluster_admins` are made eligible through PIM. Service principals in `spn_object_ids` are added as direct members, because they can't complete MFA to activate.
