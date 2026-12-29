############
### Loki ###
############

# Loki stores its chunks in the Velero backup storage account. This manages Loki's
# container there and publishes the account name and key to the Argo CD Key Vault, where
# the cluster config reads them (loki.logStorageLocation). A recreated storage account
# (new keys) is picked up on the next apply.

# Reads the Velero storage account to get its access key.
#
# https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/data-sources/storage_account
#
data "azurerm_storage_account" "velero" {
  name                = module.aurora.platform_infrastructure.velero_storage_account_name
  resource_group_name = module.aurora.platform_infrastructure.backup_resource_group_name
}

# Container Loki writes its chunks and index to.
#
# https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/storage_container
#
resource "azurerm_storage_container" "loki_chunks" {
  name                  = "chunks"
  storage_account_id    = module.aurora.platform_infrastructure.velero_storage_account_id
  container_access_type = "private"
}

# https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/key_vault_secret
#
resource "azurerm_key_vault_secret" "loki_storage_account_name" {
  name         = "${module.platform_azure_resource_names.key_vault_secret_name}-loki-storageaccountname"
  value        = data.azurerm_storage_account.velero.name
  key_vault_id = module.argocd_key_vault.id

  depends_on = [
    azurerm_key_vault_access_policy.cicd_runner_sp
  ]
}

# https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/key_vault_secret
#
resource "azurerm_key_vault_secret" "loki_storage_account_key" {
  name         = "${module.platform_azure_resource_names.key_vault_secret_name}-loki-storageaccountkey"
  value        = data.azurerm_storage_account.velero.primary_access_key
  key_vault_id = module.argocd_key_vault.id
  content_type = "Storage account key used by Loki"

  depends_on = [
    azurerm_key_vault_access_policy.cicd_runner_sp
  ]
}
