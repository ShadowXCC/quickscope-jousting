variable "location" {
  description = "The one region everything lives in. The free SQL offer is region-locked per subscription."
  type        = string
  default     = "eastus2"
}

variable "sql_location" {
  description = "The one other region allowed, for SQL alone: East US 2 refused this subscription's SQL server (M25)."
  type        = string
  default     = "centralus"
}

variable "envs" {
  description = "The environments: prod stays up, dev is stood up to test infrastructure and torn down after."
  type        = list(string)
  default     = ["dev", "prod"]
}

variable "github_repo" {
  description = "owner/name of the GitHub repository whose workflows may sign in to Azure."
  type        = string
  default     = "ShadowXCC/quickscope-jousting"
}

variable "github_subject_repo" {
  description = <<-EOT
    How this repository appears at the start of its OIDC subject. GitHub gave it immutable subject
    claims (M25), which name the owner and repository by their numeric ids as well as their names, so
    a rename cannot hand the identity to a new repository of the old name. tools/azure_github.sh prints
    it as sub_claim_prefix.
  EOT
  type        = string
  default     = "ShadowXCC@16102246/quickscope-jousting@1464640352"
}

variable "monthly_budget" {
  description = "The monthly ceiling in the billing currency, once the credit is gone (decided at planning)."
  type        = number
  default     = 10
}

variable "budget_emails" {
  description = "Who gets the budget alerts. Set in budget.auto.tfvars, which is gitignored: never in the repo."
  type        = list(string)
}

variable "budget_start" {
  description = "The first month the budget counts, the first of a month, RFC 3339."
  type        = string
  default     = "2026-11-01T00:00:00Z"
}
