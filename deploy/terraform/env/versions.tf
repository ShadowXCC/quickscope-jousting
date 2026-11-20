# The environment root (M25, docs/azure/BUILD.md): one environment's service, database, vault,
# logs and jobs, from one root for both dev and prod. Which one is the backend key and the
# variables file:
#
#   tools/tf.sh -chdir=deploy/terraform/env init -backend-config=../backend.hcl -backend-config=key=env-prod.tfstate
#   tools/tf.sh -chdir=deploy/terraform/env apply -var-file=prod.tfvars -var image_tag=0.26.1
#
# tools/azure_deploy.sh does both. Applied by the deploy workflow's identity (Contributor on this
# environment's resource group, nothing more) or by you. It grants no roles: the shared root did.
terraform {
  required_version = ">= 1.17.0"
  required_providers {
    azurerm = { source = "hashicorp/azurerm", version = "5.14.0" }
    azapi   = { source = "azure/azapi", version = "2.14.0" }
    random  = { source = "hashicorp/random", version = "3.9.1" }
  }
  backend "azurerm" {
    use_azuread_auth = true
  }
}

provider "azurerm" {
  features {
    key_vault {
      # dev is destroyed and made again; a soft-deleted vault would hold its name for a week.
      purge_soft_delete_on_destroy = true
    }
  }
  storage_use_azuread = true
}

provider "azapi" {}
