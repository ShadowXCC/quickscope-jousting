# ── The budget: email at 50%, 80% and 100% of $10 a month, and when the forecast passes it ──
#
# A budget only warns; it never stops anything. The policy is what stops things. Alerts go to the
# addresses in budget.auto.tfvars (gitignored), checked against actual and forecast cost a few
# times a day by Cost Management.

resource "azurerm_consumption_budget_subscription" "monthly" {
  name            = "qsj-monthly"
  subscription_id = data.azurerm_subscription.this.id
  amount          = var.monthly_budget
  time_grain      = "Monthly"

  time_period {
    start_date = var.budget_start
  }

  dynamic "notification" {
    for_each = { actual-50 = 50, actual-80 = 80, actual-100 = 100 }
    content {
      enabled        = true
      threshold      = notification.value
      threshold_type = "Actual"
      operator       = "GreaterThanOrEqualTo"
      contact_emails = var.budget_emails
    }
  }

  notification {
    enabled        = true
    threshold      = 100
    threshold_type = "Forecasted"
    operator       = "GreaterThanOrEqualTo"
    contact_emails = var.budget_emails
  }

  lifecycle {
    # Azure moves the start forward on its own; only the amount and the alerts are ours to keep.
    ignore_changes = [time_period]
  }
}
