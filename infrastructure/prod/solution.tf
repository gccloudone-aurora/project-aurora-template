#################################
### Argo CD Workload Identity ###
#################################

# Lets the platform Argo CD (argoFoundation, platform-management-system namespace) use the
# vault plugin identity from argocd.tf through workload identity.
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
