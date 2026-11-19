# The shared root (M25, docs/azure/BUILD.md): everything that is made once for the subscription or
# needs Microsoft Entra ID - the registry, the resource groups, every managed identity and what it
# may do, the admin apps, the SQL admin groups, the budget, the policy and the cost workbook.
#
# Applied by a person signed in with `tools/az.sh login` (an Owner who can create Entra apps and
# groups), never by CI: CI's identities are made here, and nothing should be able to raise its own
# rights. State lives in Azure Storage (tools/azure_bootstrap.sh made it).
terraform {
  required_version = ">= 1.17.0"
  required_providers {
    azurerm = { source = "hashicorp/azurerm", version = "5.14.0" }
    azuread = { source = "hashicorp/azuread", version = "3.10.0" }
    random  = { source = "hashicorp/random", version = "3.9.1" }
  }
  backend "azurerm" {
    # The rest (storage account, container) comes from ../backend.hcl, which the bootstrap wrote.
    key              = "shared.tfstate"
    use_azuread_auth = true
  }
}

# The subscription comes from ARM_SUBSCRIPTION_ID (tools/tf.sh reads deploy/terraform/azure.env).
provider "azurerm" {
  features {}
  storage_use_azuread = true
}

provider "azuread" {}
