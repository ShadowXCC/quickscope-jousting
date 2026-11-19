# ── The cost workbook: this month's spend by resource group, by service and by day ──
#
# An Azure Monitor workbook (Portal > Monitor > Workbooks > "QSJ costs") whose queries ask Cost
# Management's query API directly, through the ARM data source, for the subscription it is opened
# against. Nothing is exported or stored: it reads what Cost Management already holds (which lags
# usage by up to a day).

locals {
  cost_query = { for name, group in {
    by_group   = { type = "Dimension", name = "ResourceGroupName" }
    by_service = { type = "Dimension", name = "ServiceName" }
    } : name => jsonencode({
      type      = "ActualCost"
      timeframe = "MonthToDate"
      dataset = {
        granularity = "None"
        aggregation = { totalCost = { name = "Cost", function = "Sum" } }
        grouping    = [group]
      }
  }) }

  cost_daily = jsonencode({
    type      = "ActualCost"
    timeframe = "MonthToDate"
    dataset = {
      granularity = "Daily"
      aggregation = { totalCost = { name = "Cost", function = "Sum" } }
    }
  })

  # One workbook item that POSTs a Cost Management query and turns its rows into a table.
  arm_item = { for name, spec in {
    by_group   = { title = "Month to date, by resource group", body = local.cost_query.by_group, cols = ["Cost", "Resource group", "Currency"], viz = "table" }
    by_service = { title = "Month to date, by service", body = local.cost_query.by_service, cols = ["Cost", "Service", "Currency"], viz = "table" }
    daily      = { title = "Each day this month", body = local.cost_daily, cols = ["Cost", "Day", "Currency"], viz = "barchart" }
    } : name => {
    type = 3
    name = name
    content = {
      version = "KqlItem/1.0"
      title   = spec.title
      query = jsonencode({
        version   = "ARMEndpoint/1.0"
        method    = "POST"
        path      = "/subscriptions/{Subscription:id}/providers/Microsoft.CostManagement/query"
        urlParams = [{ key = "api-version", value = "2023-03-01" }]
        headers   = []
        data      = spec.body
        transformers = [{
          type = "jsonpath"
          settings = {
            tablePath = "$.properties.rows"
            columns   = [for i, c in spec.cols : { path = "$[${i}]", columnid = c }]
          }
        }]
      })
      size          = 0
      queryType     = 12
      visualization = spec.viz
    }
  } }
}

resource "random_uuid" "workbook" {}

resource "azurerm_application_insights_workbook" "costs" {
  name                = random_uuid.workbook.result
  resource_group_name = data.azurerm_resource_group.shared.name
  location            = var.location
  display_name        = "QSJ costs"
  description         = "Spend this month by resource group, service and day, against the $${var.monthly_budget} budget."
  category            = "workbook"
  tags                = local.tags
  data_json = jsonencode({
    version = "Notebook/1.0"
    items = concat([
      {
        type = 9
        name = "parameters"
        content = {
          version = "KqlParameterItem/1.0"
          parameters = [{
            id           = "subscription", version = "KqlParameterItem/1.0", name = "Subscription", type = 6
            isRequired   = true, value = data.azurerm_subscription.this.id
            typeSettings = { includeAll = false }
          }]
          style = "pills"
        }
      },
      {
        type    = 1
        name    = "intro"
        content = { json = "## Quickscope Jousting: costs\nThe budget is **$${var.monthly_budget} a month**, with emails at 50%, 80% and 100% and on forecast. Cost Management lags usage by up to a day. What each line should cost is in docs/azure/ARCHITECTURE.md." }
      },
    ], values(local.arm_item))
  })
}
