variable "env" {
  description = "dev or prod."
  type        = string
  validation {
    condition     = contains(["dev", "prod"], var.env)
    error_message = "env is dev or prod."
  }
}

variable "image_tag" {
  description = "The build to run: the tag of both images in the registry, and the build every ticket names."
  type        = string
}

variable "min_build" {
  description = "The oldest game build allowed to sign in. Empty: the same as image_tag."
  type        = string
  default     = ""
}

variable "max_servers" {
  description = "The default cap on game servers at once (an admin can change it at run time)."
  type        = number
  default     = 4
}

variable "sql_auto_pause_minutes" {
  description = "Idle minutes before the free database pauses. 60 is the free offer's own."
  type        = number
  default     = 60
}

variable "log_daily_quota_gb" {
  description = "Log Analytics stops taking logs for the day past this. 0.15 GB a day stays inside the 5 GB a month free."
  type        = number
  default     = 0.15
}

variable "sql_location" {
  description = <<-EOT
    Where the database lives. Not East US 2: Azure SQL refused to provision there for this
    subscription ("Provisioning is restricted in this region", 2026-11-19), and SQL's capabilities API
    showed Central US, West US 3 and Canada Central open. Central US was chosen (33 ms from East US 2,
    in the US). The free offer then holds every free database of the subscription to this region.
  EOT
  type        = string
  default     = "centralus"
}

variable "host_environment" {
  description = <<-EOT
    Run in another environment's Container Apps environment instead of making one. This subscription
    may have only one Container Apps environment in all (MaxNumberOfGlobalEnvironmentsInSubExceeded,
    found at M25), and prod's is it, so dev's app and jobs run inside prod's (decided during the
    build). dev keeps its own database, vault and Application Insights; its console logs land in the
    host's workspace. Tearing dev down never touches the host. Empty: make one (prod).
  EOT
  type = object({
    name           = string
    resource_group = string
  })
  default = null
}
