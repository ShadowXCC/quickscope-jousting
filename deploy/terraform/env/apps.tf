# ── Container Apps: the service (scales to zero, at most one replica), the migration and the janitor ──

resource "azurerm_container_app_environment" "cae" {
  count                      = var.host_environment == null ? 1 : 0
  name                       = "cae-qsj-${var.env}-${local.region}"
  resource_group_name        = local.rg
  location                   = local.location
  logs_destination           = "log-analytics"
  log_analytics_workspace_id = azurerm_log_analytics_workspace.logs.id
  # Consumption only: no dedicated profiles, no VNet, nothing billed while nothing runs. Azure adds this
  # one Consumption profile itself, and names it on every app and job; said here so plans stay quiet.
  workload_profile {
    name                  = "Consumption"
    workload_profile_type = "Consumption"
  }
  tags = local.tags
}

# dev runs inside prod's environment (var.host_environment): one environment per subscription here.
data "azurerm_container_app_environment" "host" {
  count               = var.host_environment == null ? 0 : 1
  name                = var.host_environment.name
  resource_group_name = var.host_environment.resource_group
}

locals {
  cae_id      = var.host_environment == null ? azurerm_container_app_environment.cae[0].id : data.azurerm_container_app_environment.host[0].id
  cae_domain  = var.host_environment == null ? azurerm_container_app_environment.cae[0].default_domain : data.azurerm_container_app_environment.host[0].default_domain
  app_name    = "ca-qsj-${var.env}-${local.region}"
  service_url = "https://${local.app_name}.${local.cae_domain}"
  sql_conn = { for r in ["service", "migrate"] : r => join(";", [
    "Server=tcp:${azurerm_mssql_server.sql.fully_qualified_domain_name},1433",
    "Database=${azapi_resource.db.name}",
    "Authentication=Active Directory Managed Identity",
    "User Id=${local.id[r].client_id}",
    "Encrypt=True",
    # A paused free database takes about a minute to wake.
    "Connect Timeout=90",
  ]) }

  # What the service and the janitor know about game servers.
  servers_env = {
    Servers__Provisioner         = "aci"
    Servers__Image               = "${local.acr}/qsj-server:${local.build}"
    Servers__MaxAtOnce           = tostring(var.max_servers)
    Servers__Aci__SubscriptionId = local.shared.subscription_id
    Servers__Aci__ResourceGroup  = local.servers
    Servers__Aci__Location       = local.location
    Servers__Aci__PullIdentityId = local.id.pull.id
    Servers__Aci__RegistryServer = local.acr
    Servers__Aci__ClientId       = local.id.service.client_id
    AZURE_CLIENT_ID              = local.id.service.client_id
  }

  service_env = merge(local.servers_env, {
    Qsj__Environment       = var.env
    Qsj__PublicUrl         = local.service_url
    KeyVault__Uri          = azurerm_key_vault.kv.vault_uri
    Admin__TenantId        = local.shared.tenant_id
    Admin__ClientId        = local.shared.admin_apps[var.env].client_id
    Admin__AppIdUri        = local.shared.admin_apps[var.env].app_id_uri
    Game__Build            = local.build
    Game__MinBuild         = var.min_build == "" ? local.build : var.min_build
    ConnectionStrings__Sql = local.sql_conn.service
  })
}

resource "azurerm_container_app" "service" {
  name                         = local.app_name
  resource_group_name          = local.rg
  container_app_environment_id = local.cae_id
  workload_profile_name        = "Consumption"
  revision_mode                = "Single"
  tags                         = local.tags

  identity {
    type         = "UserAssigned"
    identity_ids = [local.id.service.id]
  }

  registry {
    server   = local.acr
    identity = local.id.service.id
  }

  secret {
    name  = "appinsights"
    value = azurerm_application_insights.app.connection_string
  }

  ingress {
    external_enabled           = true
    target_port                = 8080
    transport                  = "auto"
    allow_insecure_connections = false
    traffic_weight {
      latest_revision = true
      percentage      = 100
    }
  }

  template {
    # Zero when nobody calls (free), one at most: the queues (M26) live in memory.
    min_replicas = 0
    max_replicas = 1

    container {
      name   = "service"
      image  = "${local.acr}/qsj-service:${local.build}"
      cpu    = 0.25
      memory = "0.5Gi"

      dynamic "env" {
        for_each = local.service_env
        content {
          name  = env.key
          value = env.value
        }
      }
      env {
        name        = "APPLICATIONINSIGHTS_CONNECTION_STRING"
        secret_name = "appinsights"
      }

      # /healthz never touches the database, so a probe never wakes it.
      liveness_probe {
        transport = "HTTP"
        port      = 8080
        path      = "/healthz"
      }
      readiness_probe {
        transport = "HTTP"
        port      = 8080
        path      = "/healthz"
      }
    }
  }
}

# The migration: run by a deploy (tools/azure_deploy.sh, the Deploy workflow) after the images are
# pushed and before traffic needs the new schema. Its identity is in the SQL admin group.
resource "azurerm_container_app_job" "migrate" {
  name                         = "caj-qsj-${var.env}-migrate"
  resource_group_name          = local.rg
  location                     = local.location
  container_app_environment_id = local.cae_id
  workload_profile_name        = "Consumption"
  replica_timeout_in_seconds   = 600
  replica_retry_limit          = 1
  tags                         = local.tags

  manual_trigger_config {
    parallelism              = 1
    replica_completion_count = 1
  }

  identity {
    type         = "UserAssigned"
    identity_ids = [local.id.migrate.id]
  }

  registry {
    server   = local.acr
    identity = local.id.migrate.id
  }

  template {
    container {
      name   = "migrate"
      image  = "${local.acr}/qsj-service:${local.build}"
      args   = ["--migrate"]
      cpu    = 0.25
      memory = "0.5Gi"
      env {
        name  = "ConnectionStrings__Sql"
        value = local.sql_conn.migrate
      }
      env {
        name  = "AZURE_CLIENT_ID"
        value = local.id.migrate.client_id
      }
      env {
        name  = "Sql__ServiceIdentityName"
        value = local.id.service.name
      }
      env {
        name  = "Sql__ServiceIdentityClientId"
        value = local.id.service.client_id
      }
    }
  }
}

# The janitor: every quarter hour, remove game servers that finished or outlived their lifetime.
# It reads only the servers' tags, never the database, so it never wakes a paused one.
resource "azurerm_container_app_job" "janitor" {
  name                         = "caj-qsj-${var.env}-janitor"
  resource_group_name          = local.rg
  location                     = local.location
  container_app_environment_id = local.cae_id
  workload_profile_name        = "Consumption"
  replica_timeout_in_seconds   = 300
  replica_retry_limit          = 0
  tags                         = local.tags

  schedule_trigger_config {
    cron_expression          = "*/15 * * * *"
    parallelism              = 1
    replica_completion_count = 1
  }

  identity {
    type         = "UserAssigned"
    identity_ids = [local.id.service.id]
  }

  registry {
    server   = local.acr
    identity = local.id.service.id
  }

  template {
    container {
      name   = "janitor"
      image  = "${local.acr}/qsj-service:${local.build}"
      args   = ["--janitor"]
      cpu    = 0.25
      memory = "0.5Gi"
      dynamic "env" {
        for_each = local.servers_env
        content {
          name  = env.key
          value = env.value
        }
      }
    }
  }
}

# The environment became optional at M25 (var.host_environment); prod's state knew it without an index.
moved {
  from = azurerm_container_app_environment.cae
  to   = azurerm_container_app_environment.cae[0]
}
