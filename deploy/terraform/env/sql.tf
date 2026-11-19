# ── Azure SQL: the free offer (100,000 vCore-seconds and 32 GB a month, per database, for good) ──
#
# In Central US (var.sql_location): East US 2 refused this subscription at M25.
#
# Entra-only: no SQL logins, no passwords. The server's admin is an Entra group (you and the
# migration's identity, from the shared root); the service's identity becomes a database user that
# can read and write rows when the migration job runs.

resource "azurerm_mssql_server" "sql" {
  name                = "sql-qsj-${var.env}-cus-${random_string.suffix.result}"
  resource_group_name = local.rg
  # Central US, not the rest's East US 2: see var.sql_location. A resource may sit in another region
  # than its group; the group's region only says where its metadata is kept.
  location            = var.sql_location
  version             = "12.0"
  minimum_tls_version = "1.2"
  tags                = local.tags

  azuread_administrator {
    login_username              = local.shared.sql_admin_groups[var.env].name
    object_id                   = local.shared.sql_admin_groups[var.env].object_id
    azuread_authentication_only = true
  }
}

# Container Apps on the consumption plan have no fixed outbound address without a VNet (which costs),
# so the database admits Azure's own address space and relies on Entra sign-in for who gets in.
# docs/azure/ARCHITECTURE.md weighs this.
resource "azurerm_mssql_firewall_rule" "azure" {
  name             = "AllowAllWindowsAzureIps"
  server_id        = azurerm_mssql_server.sql.id
  start_ip_address = "0.0.0.0"
  end_ip_address   = "0.0.0.0"
}

# Through azapi, the provider for ARM itself: azurerm 5.14 has no argument for the free offer.
resource "azapi_resource" "db" {
  type      = "Microsoft.Sql/servers/databases@2025-01-01"
  name      = "qsj"
  parent_id = azurerm_mssql_server.sql.id
  location  = var.sql_location
  tags      = local.tags
  body = {
    # As Azure stores it: "GP_S_Gen5" with a capacity, not the request's "GP_S_Gen5_2" (M25's plan drifted).
    sku = { name = "GP_S_Gen5", tier = "GeneralPurpose", family = "Gen5", capacity = 2 }
    properties = {
      useFreeLimit = true
      # When the month's free vCore-seconds are spent, pause until the next month rather than bill.
      freeLimitExhaustionBehavior      = "AutoPause"
      autoPauseDelay                   = var.sql_auto_pause_minutes
      minCapacity                      = 0.5
      maxSizeBytes                     = 34359738368
      requestedBackupStorageRedundancy = "Local"
      zoneRedundant                    = false
      collation                        = "SQL_Latin1_General_CP1_CI_AS"
    }
  }
  response_export_values = ["properties.status", "properties.useFreeLimit"]
}
