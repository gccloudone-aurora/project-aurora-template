data "azurerm_subscription" "this" {}

###########
### DNS ###
###########
# These DNS zones must already exist; this configuration reads them but does not create them.
# Set resource_group_name on each to the resource group that holds that zone.

# Public zone that cert-manager uses for DNS-01 validation. Must match var.domain.

data "azurerm_dns_zone" "cert_manager" {
  name                = var.domain
  resource_group_name = "<FILLIN_RESOURCE_GROUP_NAME>"
}

# Private zone for the private AKS API server in this region.
data "azurerm_private_dns_zone" "aks_api_server" {
  name                = "privatelink.canadacentral.azmk8s.io"
  resource_group_name = "<FILLIN_RESOURCE_GROUP_NAME>"
}

# Private zones for the platform storage account and Key Vault private endpoints.
data "azurerm_private_dns_zone" "blob_storage" {
  name                = "privatelink.blob.core.windows.net"
  resource_group_name = "<FILLIN_RESOURCE_GROUP_NAME>"
}

data "azurerm_private_dns_zone" "keyvault" {
  name                = "privatelink.vaultcore.azure.net"
  resource_group_name = "<FILLIN_RESOURCE_GROUP_NAME>"
}

###########
### AAD ###
###########

data "azurerm_client_config" "this" {}

# data "azuread_group" "aurora_general_cluster_user" {
#   object_id        = "XXXXX-XXXX-XXXX-XXXX-XXXXX"
#   security_enabled = true
# }

# data "azuread_user" "aad_service_principal_owners" {
#   for_each            = { for index, user in local.service_principal_owner_names : index => user }
#   user_principal_name = each.value
# }
