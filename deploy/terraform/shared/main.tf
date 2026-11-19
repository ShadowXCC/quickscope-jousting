data "azurerm_client_config" "me" {}
data "azuread_client_config" "me" {}

# Made by tools/azure_bootstrap.sh with the state storage, before Terraform could run.
data "azurerm_resource_group" "shared" {
  name = "rg-qsj-shared"
}

locals {
  tags = { project = "qsj", managed_by = "terraform" }
  # Three digits of the region for names: eastus2 -> eus2.
  region = "eus2"
}

# ── The registry: one for both environments (ACR Basic is the main fixed cost, ~$5 a month) ──

resource "random_string" "acr" {
  length  = 6
  upper   = false
  special = false
}

resource "azurerm_container_registry" "acr" {
  name                = "acrqsj${random_string.acr.result}"
  resource_group_name = data.azurerm_resource_group.shared.name
  location            = var.location
  sku                 = "Basic"
  # No username and password: everything pulls and pushes with a managed identity.
  admin_enabled = false
  tags          = local.tags
}

# ── Resource groups: the app's, and one holding only game servers ──

resource "azurerm_resource_group" "env" {
  for_each = toset(var.envs)
  name     = "rg-qsj-${each.key}"
  location = var.location
  tags     = merge(local.tags, { env = each.key })
}

resource "azurerm_resource_group" "servers" {
  for_each = toset(var.envs)
  name     = "rg-qsj-${each.key}-servers"
  location = var.location
  tags     = merge(local.tags, { env = each.key })
}

# The state storage account the bootstrap made, for CI's read and deploy's write.
data "azurerm_storage_account" "tfstate" {
  name                = regex("storage_account_name\\s*=\\s*\"([^\"]+)\"", file("${path.module}/../backend.hcl"))[0]
  resource_group_name = data.azurerm_resource_group.shared.name
}
