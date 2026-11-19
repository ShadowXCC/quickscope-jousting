# ── Azure Policy: guards against expensive mistakes (decided at Start M25) ──
#
# Three denials at subscription scope. A deny is checked when a resource is created or changed,
# before anything is billed, so the request fails with RequestDisallowedByPolicy and costs nothing.
#   1. East US 2 only (resources and resource groups; "global" resources such as budgets pass), but
#      for SQL, which may also be in Central US: East US 2 refused this subscription's SQL server at
#      M25, and the user chose Central US for the database alone
#   2. no expensive services this build never uses
#   3. no costly SKUs of the services it does use
# Cost tags are not required (decided at Start M25).

data "azurerm_subscription" "this" {}

locals {
  builtin = {
    allowed_locations    = "/providers/Microsoft.Authorization/policyDefinitions/e56962a6-4747-49cd-b67b-bf8b01975c4c"
    allowed_rg_locations = "/providers/Microsoft.Authorization/policyDefinitions/e765b5de-1225-4ba3-bd56-1ac6695af988"
    not_allowed_types    = "/providers/Microsoft.Authorization/policyDefinitions/6c112d4e-5bc7-47ae-a041-ea2d9dccd749"
  }

  # Each one is a service that can cost tens to thousands a month, and none is part of this build.
  # docs/azure/ARCHITECTURE.md says why each alternative was passed over.
  expensive_types = [
    "Microsoft.Compute/virtualMachines",
    "Microsoft.Compute/virtualMachineScaleSets",
    "Microsoft.Compute/dedicatedHosts",
    "Microsoft.ContainerService/managedClusters",
    "Microsoft.Web/serverFarms",
    "Microsoft.DocumentDB/databaseAccounts",
    "Microsoft.Sql/managedInstances",
    "Microsoft.DBforPostgreSQL/flexibleServers",
    "Microsoft.DBforMySQL/flexibleServers",
    "Microsoft.Cache/redis",
    "Microsoft.Network/azureFirewalls",
    "Microsoft.Network/applicationGateways",
    "Microsoft.Network/virtualNetworkGateways",
    "Microsoft.Network/expressRouteCircuits",
    "Microsoft.Network/bastionHosts",
    "Microsoft.Network/natGateways",
    "Microsoft.Network/ddosProtectionPlans",
    "Microsoft.Network/frontDoors",
    "Microsoft.Cdn/profiles",
    "Microsoft.ApiManagement/service",
    "Microsoft.Synapse/workspaces",
    "Microsoft.Databricks/workspaces",
    "Microsoft.HDInsight/clusters",
    "Microsoft.Kusto/clusters",
    "Microsoft.MachineLearningServices/workspaces",
    "Microsoft.CognitiveServices/accounts",
    "Microsoft.OperationalInsights/clusters",
    "Microsoft.AVS/privateClouds",
  ]

  # The costly SKUs of what the build does use. Each is "deny if this type and any of these".
  sku_rules = {
    acr-basic-only = {
      display = "Container registries: Basic only"
      rule = {
        if = { allOf = [
          { field = "type", equals = "Microsoft.ContainerRegistry/registries" },
          { field = "Microsoft.ContainerRegistry/registries/sku.name", notEquals = "Basic" },
        ] }
        then = { effect = "deny" }
      }
    }
    sql-serverless-small = {
      display = "SQL databases: serverless General Purpose, at most 2 vCores (the free offer)"
      rule = {
        if = { allOf = [
          { field = "type", equals = "Microsoft.Sql/servers/databases" },
          { field = "name", notEquals = "master" },
          { anyOf = [
            { field = "Microsoft.Sql/servers/databases/sku.tier", notEquals = "GeneralPurpose" },
            # A request may name the size ("GP_S_Gen5_2"); Azure stores the family and a capacity.
            { field = "Microsoft.Sql/servers/databases/sku.name", notIn = ["GP_S_Gen5", "GP_S_Gen5_1", "GP_S_Gen5_2"] },
            { allOf = [
              { field = "Microsoft.Sql/servers/databases/sku.capacity", exists = true },
              { field = "Microsoft.Sql/servers/databases/sku.capacity", notIn = [1, 2] },
            ] },
          ] },
        ] }
        then = { effect = "deny" }
      }
    }
    aci-small = {
      display = "Container Instances: at most 2 vCPU and 4 GB a container, in the usual sizes"
      # Raw JSON, and equality against an allow-list holding both 1 and 1.0. Found by the M25 probe:
      # a size arrives as an integer (1, from .NET) or a float (1.0, from the Azure CLI); Policy will not
      # order an integer against a float ("greater": 2 failed on every float), string() refuses floats,
      # and jsonencode() cannot write 1.0. Equality is not that strict.
      json = <<-JSON
        {
          "if": { "allOf": [
            { "field": "type", "equals": "Microsoft.ContainerInstance/containerGroups" },
            { "anyOf": [
              { "count": {
                  "field": "Microsoft.ContainerInstance/containerGroups/containers[*]",
                  "where": { "field": "Microsoft.ContainerInstance/containerGroups/containers[*].resources.requests.cpu",
                             "notIn": [0.1, 0.2, 0.25, 0.5, 0.75, 1, 1.0, 1.5, 2, 2.0] } },
                "greater": 0 },
              { "count": {
                  "field": "Microsoft.ContainerInstance/containerGroups/containers[*]",
                  "where": { "field": "Microsoft.ContainerInstance/containerGroups/containers[*].resources.requests.memoryInGB",
                             "notIn": [0.1, 0.2, 0.25, 0.5, 0.75, 1, 1.0, 1.5, 2, 2.0, 3, 3.0, 4, 4.0] } },
                "greater": 0 }
            ] }
          ] },
          "then": { "effect": "deny" }
        }
      JSON
    }
    sql-region-is-for-sql = {
      display = "The second region is for SQL alone"
      rule = {
        if = { allOf = [
          { field = "location", equals = var.sql_location },
          { field = "type", notLike = "Microsoft.Sql/*" },
        ] }
        then = { effect = "deny" }
      }
    }
    storage-standard-only = {
      display = "Storage accounts: Standard LRS or ZRS only"
      rule = {
        if = { allOf = [
          { field = "type", equals = "Microsoft.Storage/storageAccounts" },
          { field = "Microsoft.Storage/storageAccounts/sku.name", notIn = ["Standard_LRS", "Standard_ZRS"] },
        ] }
        then = { effect = "deny" }
      }
    }
    logs-pay-per-gb = {
      display = "Log Analytics: pay per GB, never a commitment tier"
      rule = {
        if = { allOf = [
          { field = "type", equals = "Microsoft.OperationalInsights/workspaces" },
          { field = "Microsoft.OperationalInsights/workspaces/sku.name", notIn = ["pergb2018", "PerGB2018"] },
        ] }
        then = { effect = "deny" }
      }
    }
  }
}

resource "azurerm_policy_definition" "sku" {
  for_each     = local.sku_rules
  name         = "qsj-${each.key}"
  display_name = "QSJ: ${each.value.display}"
  policy_type  = "Custom"
  mode         = "All"
  policy_rule  = try(each.value.json, jsonencode(each.value.rule))
  metadata     = jsonencode({ category = "Cost" })
}

# One initiative (a policy set), so the guards are assigned, seen and exempted as one.
resource "azurerm_policy_set_definition" "guards" {
  name         = "qsj-cost-guards"
  display_name = "QSJ: cost guards"
  description  = "Guards against expensive resources burning the budget (docs/azure/ARCHITECTURE.md)."
  policy_type  = "Custom"
  metadata     = jsonencode({ category = "Cost" })

  policy_definition_reference {
    reference_id         = "allowedLocations"
    policy_definition_id = local.builtin.allowed_locations
    parameter_values     = jsonencode({ listOfAllowedLocations = { value = [var.location, var.sql_location] } })
  }
  policy_definition_reference {
    reference_id         = "allowedResourceGroupLocations"
    policy_definition_id = local.builtin.allowed_rg_locations
    parameter_values     = jsonencode({ listOfAllowedLocations = { value = [var.location] } })
  }
  policy_definition_reference {
    reference_id         = "notAllowedTypes"
    policy_definition_id = local.builtin.not_allowed_types
    parameter_values     = jsonencode({ listOfResourceTypesNotAllowed = { value = local.expensive_types } })
  }
  dynamic "policy_definition_reference" {
    for_each = azurerm_policy_definition.sku
    content {
      reference_id         = policy_definition_reference.key
      policy_definition_id = policy_definition_reference.value.id
    }
  }
}

resource "azurerm_subscription_policy_assignment" "guards" {
  name                 = "qsj-cost-guards"
  display_name         = "QSJ: cost guards"
  subscription_id      = data.azurerm_subscription.this.id
  policy_definition_id = azurerm_policy_set_definition.guards.id
  non_compliance_message {
    content = "Blocked by the QSJ cost guards: East US 2 only (and Central US for SQL), no expensive services, no costly SKUs. See docs/azure/ARCHITECTURE.md."
  }
}
