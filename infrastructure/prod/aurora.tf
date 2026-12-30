#######################################################
### Platform Namespace and Cluster Service Accounts ###
#######################################################

resource "kubernetes_namespace" "aurora_platform_system" {
  metadata {
    name        = "platform-system"
    labels      = local.aurora_namespace_labels
    annotations = local.aurora_namespace_annotations
  }

  provider = kubernetes.aurora
}

# Manages Kubernetes Cluster Register.
#
# https://github.com/gccloudone-aurora-iac/terraform-kubernetes-cluster-register
#
module "aurora_argocd_cluster_sp" {
  source = "git::https://github.com/gccloudone-aurora-iac/terraform-kubernetes-cluster-register.git?ref=v1.0.0"

  service_account_name = "argocd-mgmt"
  namespace            = "platform-system"

  role_binding = {
    scope     = "cluster"
    role_name = "cluster-admin"
  }

  providers = { kubernetes = kubernetes.aurora }
}

resource "kubernetes_cluster_role" "aurora_bill_of_landing" {
  metadata {
    name = "bill-of-landing"
  }

  rule {
    api_groups = [""]
    resources  = ["namespaces"]
    verbs      = ["get", "list", "watch"]
  }

  provider = kubernetes.aurora
}

# Manages Kubernetes Cluster Register.
#
# https://github.com/gccloudone-aurora-iac/terraform-kubernetes-cluster-register
#
module "aurora_bill_of_landing_sp" {
  source = "git::https://github.com/gccloudone-aurora-iac/terraform-kubernetes-cluster-register.git?ref=v1.0.0"

  service_account_name = "bill-of-landing"
  namespace            = "platform-system"

  role_binding = {
    scope     = "cluster"
    role_name = "bill-of-landing"
  }

  providers = { kubernetes = kubernetes.aurora }
}

#################
### Key Vault ###
#################

resource "azurerm_resource_group" "argocd" {
  name     = module.platform_azure_resource_names.resource_group_name
  location = var.location

  tags = local.azure_tags
}

module "argocd_key_vault" {
  source = "git::https://github.com/gccloudone-aurora-iac/terraform-azure-key-vault.git?ref=v2.0.1"

  azure_resource_attributes = local.aurora_azure_resource_attributes

  naming_convention = "gc"
  user_defined      = "ARGO"

  resource_group_name = azurerm_resource_group.argocd.name

  sku_name                   = "premium"
  purge_protection_enabled   = true
  soft_delete_retention_days = 90

  public_network_access_enabled = false
  private_endpoints = [
    {
      sub_resource_name   = "vault"
      subnet_id           = module.aurora.vnet_subnets["infrastructure"].id
      private_dns_zone_id = null
    }
  ]

  tags = local.azure_tags
}

resource "azurerm_key_vault_access_policy" "cicd_runner_sp" {
  for_each     = toset(local.spn_object_ids)
  key_vault_id = module.argocd_key_vault.id
  tenant_id    = data.azurerm_client_config.this.tenant_id
  object_id    = each.value

  secret_permissions = [
    "Get",
    "List",
    "Set",
    "Delete",
    "Recover",
    "Backup",
    "Restore"
  ]
}

resource "azurerm_key_vault_access_policy" "argocd_kv_msi" {
  key_vault_id = module.argocd_key_vault.id
  tenant_id    = data.azurerm_client_config.this.tenant_id
  object_id    = azurerm_user_assigned_identity.argocd_vault_plugin.principal_id

  secret_permissions = [
    "Get",
    "List",
    "Set",
    "Delete",
    "Recover",
    "Backup",
    "Restore"
  ]
}

# ###########
# ### MSI ###
# ###########

resource "azurerm_user_assigned_identity" "argocd_vault_plugin" {
  name                = "${module.platform_azure_resource_names.managed_identity_name}-argocd"
  resource_group_name = azurerm_resource_group.argocd.name
  location            = var.location
  tags                = local.azure_tags
}

resource "azurerm_role_assignment" "argocd_vault_plugin_msi_managed_identity_operator" {
  scope                = azurerm_user_assigned_identity.argocd_vault_plugin.id
  role_definition_name = "Managed Identity Operator"
  principal_id         = module.aurora.cluster_kubelet_identity.object_id
}

resource "azurerm_key_vault_secret" "argocd_vault_plugin_msi_client_id" {
  name         = "${module.platform_azure_resource_names.key_vault_secret_name}-argocd-kv-aadpodidentity-client-id"
  value        = azurerm_user_assigned_identity.argocd_vault_plugin.client_id
  key_vault_id = module.argocd_key_vault.id
}

resource "azurerm_key_vault_secret" "argocd_vault_plugin_msi_resource_id" {
  name         = "${module.platform_azure_resource_names.key_vault_secret_name}-argocd-kv-aadpodidentity-resource-id"
  value        = azurerm_user_assigned_identity.argocd_vault_plugin.id
  key_vault_id = module.argocd_key_vault.id
}

# ######################
# ### ArgoCD Secrets ###
# ######################

# Manages the Aurora Environment ArgoCD secrets.
#
# https://github.com/gccloudone-aurora-iac/terraform-aurora-azure-environment-argo-secrets
#
module "aurora_argocd_secrets" {
  source = "git::https://github.com/gccloudone-aurora-iac/terraform-aurora-azure-environment-argo-secrets.git?ref=v2.3.2"

  azure_resource_attributes = local.aurora_azure_resource_attributes

  naming_convention = "gc"
  user_defined      = "ARGO"

  argocd_keyvault_id = module.argocd_key_vault.id

  load_balancer_subnet_name = module.aurora.vnet_subnets["loadbalancer"].name

  # Azure & Kubernetes cluster secrets
  azure_secrets = {
    tenant_id       = data.azurerm_client_config.this.tenant_id
    subscription_id = data.azurerm_client_config.this.subscription_id
  }
  kubernetes_cluster = {
    server = module.aurora.cluster_kubeconfig.0.host
    argocd_sa = {
      token  = module.aurora_argocd_cluster_sp.service_account_token_secret.data.token
      caData = module.aurora_argocd_cluster_sp.service_account_token_secret.data["ca.crt"]
    }
  }
  image_pull_secret = var.platform_component_secrets.image_pull_secret.credential

  # Workflow component secrets
  argo_workflow_secrets = {
    sso_service_principal = {
      client_id     = module.aurora.platform_infrastructure.argo_workflows_sso_sp.application_registration.client_id
      client_secret = module.aurora.platform_infrastructure.argo_workflows_sso_sp.application_registration_password.value
    }
    storage_account = {
      name     = module.aurora.platform_infrastructure.argo_workflows_storage_account_name
      endpoint = module.aurora.platform_infrastructure.argo_workflows_primary_blob_endpoint
      key      = module.aurora.platform_infrastructure.argo_workflows_primary_access_key
    }
  }

  # Security & Networking component secrets
  cert_manager_secrets = {
    aad_pod_identity = {
      client_id   = module.aurora.platform_infrastructure.cert_manager_identity_client_id
      resource_id = module.aurora.platform_infrastructure.cert_manager_identity_id
    }
  }
  velero_secrets = {
    aad_pod_identity = {
      client_id   = module.aurora.platform_infrastructure.velero_identity_client_id
      resource_id = module.aurora.platform_infrastructure.velero_identity_id
    }
    storage_account = {
      name                = module.aurora.platform_infrastructure.velero_storage_account_name
      resource_group_name = module.aurora.platform_infrastructure.backup_resource_group_name
    }
  }

  # Observability component secrets
  loki_secrets = var.platform_component_secrets.loki != null ? {
    username = var.platform_component_secrets.loki.username
    password = var.platform_component_secrets.loki.password
  } : null
  grafana_secrets = {
    admin_password = var.platform_component_secrets.grafana != null ? var.platform_component_secrets.grafana.admin_password : null
    sso_service_principal = {
      client_id     = module.aurora.platform_infrastructure.grafana_sso_sp.application_registration.client_id
      client_secret = module.aurora.platform_infrastructure.grafana_sso_sp.application_registration_password.value
    }
  }
  kiali_secrets = {
    grafana_token = var.platform_component_secrets.kiali.grafana_token
  }
  kubecost_secrets = {
    service_principal = {
      client_id     = module.aurora.platform_infrastructure.kubecost_sp.application_registration.client_id
      client_secret = module.aurora.platform_infrastructure.kubecost_sp.application_registration_password.value
    }
    token       = var.platform_component_secrets.kubecost.token
    product_key = var.platform_component_secrets.kubecost.product_key
  }

  bill_of_landing = {
    sa = {
      token  = module.aurora_bill_of_landing_sp.service_account_token_secret.data.token
      caData = module.aurora_bill_of_landing_sp.service_account_token_secret.data["ca.crt"]
    }
  }

  thanos_secrets = {
    identity_client_id   = module.aurora.platform_infrastructure.thanos_identity_client_id
    storage_account_name = module.aurora.platform_infrastructure.thanos_storage_account_name
  }

  depends_on = [
    module.aurora
  ]

  # Cross-subscription keyvault access fix
  # See https://github.com/hashicorp/terraform-provider-azurerm/issues/22064#issuecomment-1769799318
  # providers = { azurerm = azurerm.<sdlc> }
}

####################
### ArgoCD OIDC ###
####################

module "argocd_oidc_sp" {
  source = "git::https://github.com/gccloudone-aurora-iac/terraform-azure-service-principal.git?ref=v2.1.0"

  azure_resource_attributes = local.aurora_azure_resource_attributes

  naming_convention = "gc"
  user_defined      = "ARGO"

  owners = local.service_principal_owners

  web_redirect_uris = [
    "https://aur.aurora.${local.domain}/auth/callback",
    "https://sol.aurora.${local.domain}/auth/callback"
  ]

  group_membership_claims = ["All", "ApplicationGroup"]
  optional_claims = {
    access_tokens = [{
      name = "groups"
    }]
    id_tokens = [{
      name = "groups"
    }]
    saml2_tokens = [{
      name = "groups"
    }]
  }
}

resource "azurerm_key_vault_secret" "argocd_oidc_sp_client_id" {
  name         = "${module.aurora_azure_resource_names.key_vault_secret_name}-argocd-oidc-sp-client-id"
  value        = module.argocd_oidc_sp.application_registration.client_id
  key_vault_id = module.argocd_key_vault.id
}

resource "azurerm_key_vault_secret" "argocd_oidc_sp_client_secret" {
  name         = "${module.aurora_azure_resource_names.key_vault_secret_name}-argocd-oidc-sp-client-secret"
  value        = module.argocd_oidc_sp.application_registration_password.value
  key_vault_id = module.argocd_key_vault.id
}

###############################
### Management cluster only ###
###############################

# Management clusters run both Argo CD instances (platform and solution) and the
# Loki server. Remove everything below this banner for a cluster that doesn't.

#################################
### Argo CD Workload Identity ###
#################################

# Lets the platform Argo CD (argoFoundation, platform-management-system namespace) use the
# vault plugin identity from the Key Vault section above through workload identity.
#
# https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/federated_identity_credential
#
resource "azurerm_federated_identity_credential" "argocd_vault_plugin" {
  name                = "${module.solution_azure_resource_names.managed_identity_name}-argocd"
  resource_group_name = azurerm_resource_group.argocd.name
  audience            = ["api://AzureADTokenExchange"]
  issuer              = module.aurora.oidc_issuer_url
  parent_id           = azurerm_user_assigned_identity.argocd_vault_plugin.id
  subject             = "system:serviceaccount:platform-management-system:argocd-repo-server"
}

########################
### Solution Argo CD ###
########################

# Manages Aurora Resources Names.
#
# https://github.com/gccloudone-aurora-iac/terraform-aurora-azure-resource-names
#
module "solution_azure_resource_names" {
  source = "git::https://github.com/gccloudone-aurora-iac/terraform-aurora-azure-resource-names.git?ref=v2.0.0"

  naming_convention = "gc"
  user_defined      = "SOLUTION"

  name_attributes = local.aurora_azure_resource_attributes
}

# Identity for the solution Argo CD (argoSolution, platform-solution-system namespace).
# It gets no access to the platform Argo CD Key Vault; solutions are granted access separately.
#
# https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/user_assigned_identity
#
resource "azurerm_user_assigned_identity" "solution_argocd" {
  name                = "${module.solution_azure_resource_names.managed_identity_name}-argocd"
  resource_group_name = azurerm_resource_group.argocd.name
  location            = var.location

  tags = local.azure_tags
}

# https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/federated_identity_credential
#
resource "azurerm_federated_identity_credential" "solution_argocd" {
  name                = "${module.solution_azure_resource_names.managed_identity_name}-argocd"
  resource_group_name = azurerm_resource_group.argocd.name
  audience            = ["api://AzureADTokenExchange"]
  issuer              = module.aurora.oidc_issuer_url
  parent_id           = azurerm_user_assigned_identity.solution_argocd.id
  subject             = "system:serviceaccount:platform-solution-system:argocd-repo-server"
}

# Read by argoSolution.argocdInstance.workloadIdentity.clientId in the cluster config.
#
# https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/key_vault_secret
#
resource "azurerm_key_vault_secret" "solution_argocd_msi_client_id" {
  name         = "${module.platform_azure_resource_names.key_vault_secret_name}-argocd-kv-sol-workload-identity-client-id"
  value        = azurerm_user_assigned_identity.solution_argocd.client_id
  key_vault_id = module.argocd_key_vault.id

  depends_on = [
    azurerm_key_vault_access_policy.cicd_runner_sp
  ]
}

############
### Loki ###
############

# Loki stores its chunks in the Velero backup storage account.
# Manage Loki's container here and publish the account name and key to the ARGO Key Vault,
# so a recreated storage account (new keys) is picked up on the next apply.

# Reads the Velero storage account to get its access key.
#
# https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/data-sources/storage_account
#
data "azurerm_storage_account" "velero" {
  name                = module.aurora.platform_infrastructure.velero_storage_account_name
  resource_group_name = module.aurora.platform_infrastructure.backup_resource_group_name
}

# Manages the container Loki writes its chunks and index to.
#
# https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/storage_container
#
resource "azurerm_storage_container" "loki_chunks" {
  name                  = "chunks"
  storage_account_id    = module.aurora.platform_infrastructure.velero_storage_account_id
  container_access_type = "private"
}

# Publishes the storage account name for Loki to the ARGO Key Vault.
#
# https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/key_vault_secret
#
resource "azurerm_key_vault_secret" "loki_storage_account_name" {
  name         = "${module.platform_azure_resource_names.key_vault_secret_name}-loki-sa-name"
  value        = data.azurerm_storage_account.velero.name
  key_vault_id = module.argocd_key_vault.id
  content_type = "Storage account name used by Loki"

  depends_on = [
    azurerm_key_vault_access_policy.cicd_runner_sp
  ]
}

# Publishes the storage account key for Loki to the ARGO Key Vault.
#
# https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/key_vault_secret
#
resource "azurerm_key_vault_secret" "loki_storage_account_key" {
  name         = "${module.platform_azure_resource_names.key_vault_secret_name}-loki-sa-key"
  value        = data.azurerm_storage_account.velero.primary_access_key
  key_vault_id = module.argocd_key_vault.id
  content_type = "Storage account key used by Loki"

  depends_on = [
    azurerm_key_vault_access_policy.cicd_runner_sp
  ]
}
