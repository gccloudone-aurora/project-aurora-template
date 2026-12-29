#######################
### Azure Defaults ###
#######################

variable "tags" {
  type = any
}

variable "env" {}
variable "group" {}
variable "project" {}

variable "location" {
  description = "The Azure region where the resources should exist."
  type        = string
  nullable    = false
  default     = "Canada Central"
}

variable "domain" {
  type = any
}

variable "spn_object_ids" {
  type = list(string)
}

variable "pim_approvers" {
  description = "Object ID of the Entra group that approves PIM activations for the cluster admins group. Null means no approval is required."
  type        = string
  default     = null
}

#######################
### Aurora Defaults ###
#######################

# variable "location" {
#   description = "The Azure region where the resources should exist."
#   type        = string
#   nullable    = false
#   default     = "Canada Central"
# }

variable "aurora_common_azure_tags" {
  description = "Common Aurora tags for use on Azure resources."
  type        = map(string)
}

#####################
### Subscriptions ###
#####################

# variable "<sdlc>_subscription_id" {
#   description = "The subscription ID of the <sdlc> subscription."
#   type        = string
#   nullable    = false
# }

######################
### Common Network ###
######################

variable "dns_server_ip_addresses" {
  description = "The IP addresses of the DNS servers used by the cluster."
  type        = list(string)
}

# variable "firewall_ip_address" {
#   description = "The IP address of the hub firewall."
#   type        = string
# }

#######################
### Argo CD Secrets ###
#######################

variable "platform_component_secrets" {
  description = "The secrets that require user input and that are used to create the platform components using Argo CD. The Argo CD Vault Plugin tool is used."
  type = object({
    image_pull_secret = object({
      credential = string
    })
    grafana = optional(object({
      admin_password = string
    }))
    loki = optional(object({
      username = string
      password = string
    }))
    kiali = object({
      grafana_token = string
    })
    kubecost = object({
      token       = string
      product_key = string
    })
  })
  sensitive = true
}
