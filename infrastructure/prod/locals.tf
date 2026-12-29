locals {
  aurora_azure_resource_attributes = {
    department_code = substr(var.env, 0, 2)
    owner           = var.group
    project         = var.project
    environment     = substr(var.env, 2, 1)
    location        = var.location
    instance        = 0
  }

  azure_tags = merge(var.tags, var.aurora_common_azure_tags)

  domain = var.domain

  custom_ca_trust_certificates_base64 = null
  cluster_admins_group_object_id      = null
  dns_servers                         = var.dns_server_ip_addresses
  ddos_protection_plan_id             = null

  spn_object_ids = var.spn_object_ids
  # Only used by the commented-out azuread_user data source in data.tf.
  service_principal_owner_names = [
    "full.name@ssc-spc.gc.ca"
  ]
  service_principal_owners = var.spn_object_ids

  # Object ID of the user or service principal that owns the cluster admins Entra group.
  owner = "XXXXXXXX-XXXX-XXXX-XXXX-XXXXXXXXXXXX"

  # Helper
  # subnets_map = {
  #   for k, s in data.azurerm_subnet.this :
  #   k => {
  #     id   = s.id
  #     name = s.name
  #   }
  # }

  # Network
  vnet_address_space = ["XX.XXX.X.X/22"]
  vnet_peers         = []
  vnet_id            = null
  subnets = {
    RouteServerSubnet = {
      address_prefixes      = ["XX.XXX.X.X/27"]
      associate_route_table = false
      create_nsg            = false
    }
    apiserver = {
      address_prefixes        = ["XX.XXX.X.X/27"]
      service_delegation_name = "Microsoft.ContainerService/managedClusters"
    }
    infrastructure = {
      address_prefixes = ["XX.XXX.X.X/26"]
    }
    loadbalancer = {
      address_prefixes = ["XX.XXX.X.X/27"]
    }
    gateway = {
      address_prefixes = ["XX.XXX.X.X/27"]
    }
    system = {
      address_prefixes  = ["XX.XXX.X.X/27"]
      service_endpoints = ["Microsoft.Storage"]
    }
    general = {
      address_prefixes  = ["XX.XXX.X.X/24"]
      service_endpoints = ["Microsoft.Storage", "Microsoft.KeyVault", "Microsoft.Sql"]
    }
    pod = {
      address_prefixes        = ["XX.XXX.X.X/23"]
      service_endpoints       = ["Microsoft.Storage", "Microsoft.KeyVault", "Microsoft.Sql"]
      service_delegation_name = "Microsoft.ContainerService/managedClusters"
    }
  }
  subnets_ids = null

  # ID of the "pod" subnet above. Built from names because the network is created inside
  # module.aurora (v5.2.0 network module: resource group "<rg>-network", VNet "<vnet>").
  pod_subnet_id = "/subscriptions/${data.azurerm_client_config.this.subscription_id}/resourceGroups/${module.aks_azure_resource_names.resource_group_name}-network/providers/Microsoft.Network/virtualNetworks/${module.aks_azure_resource_names.virtual_network_name}/subnets/pod"

  # Data Sources
  environment_data_sources = {
    dns_zone_id = {
      azmk8s       = data.azurerm_private_dns_zone.aks_api_server.id
      cert_manager = data.azurerm_dns_zone.cert_manager.id
      blob_storage = data.azurerm_private_dns_zone.blob_storage.id
      keyvault     = data.azurerm_private_dns_zone.keyvault.id
    }
    active_directory = {
      service_principal_id = {
        # DevOps S.P.
        cicd_runner = data.azurerm_client_config.this.client_id
        # Cluster Admins Owner(s)
        cluster_admins_owners = concat([local.owner], local.spn_object_ids)
      }
      group_id = {
        # Object ID of an Entra group for general (non-admin) cluster users. "" = none.
        aurora_general_cluster_user = ""
      }
      tenant_id       = data.azurerm_client_config.this.tenant_id
      subscription_id = data.azurerm_client_config.this.subscription_id
    }
  }

  # Platform
  grafana_sp = {
    members = {
      # Entra groups that get Grafana admin, as name = object ID.
      # e.g. GcPc_RBAC_SSC-Aurora-Developers = "00000000-0000-0000-0000-000000000000"
      admin = {}
      viewer = {
        # aurora_general_cluster_user = data.azuread_group.aurora_general_cluster_user.object_id
      }
    }
  }
}

##################
### Kubernetes ###
##################

locals {
  # Annotations for the platform namespaces: onboarding ticket or link, and the names of
  # the project lead and technical lead.
  aurora_namespace_annotations = {
    "project.ssc-spc.gc.ca/onboarding"     = ""
    "project.ssc-spc.gc.ca/lead"           = ""
    "project.ssc-spc.gc.ca/technical-lead" = ""
    "project.ssc-spc.gc.ca/git-group"      = "https://github.com/gccloudone-aurora"
  }

  aurora_namespace_labels = {
    "project.ssc-spc.gc.ca/name"         = "Aurora"
    "finance.ssc-spc.gc.ca/workload-id"  = "00001"
    "project.ssc-spc.gc.ca/team"         = "Aurora"
    "project.ssc-spc.gc.ca/division"     = "HSB"
    "project.ssc-spc.gc.ca/frc"          = "00000"
    "project.ssc-spc.gc.ca/pe"           = "00000"
    "project.ssc-spc.gc.ca/ato-received" = "false"
    "project.ssc-spc.gc.ca/project-id"   = "00000"
    "namespace.ssc-spc.gc.ca/purpose"    = "system"
  }

  namespace_metadata = {
    annotations = local.aurora_namespace_annotations
    labels      = local.aurora_namespace_labels
  }
}
