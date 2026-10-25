variable "domain_name" {
  type    = string
  default = "receiptvault.martykokes.com"
}

variable "cloudflare_zone_id" {
  description = "Zone ID for martykokes.com (Cloudflare dashboard → domain → Overview)"
  type        = string
}

variable "allowed_emails" {
  description = "The only email addresses that can sign in"
  type        = list(string)

  validation {
    condition     = length(var.allowed_emails) > 0 && alltrue([for e in var.allowed_emails : e == lower(e)])
    error_message = "Provide at least one email, all lowercase."
  }
}

variable "google_client_id" {
  description = "OAuth client ID from Google Cloud Console"
  type        = string
}

variable "google_client_secret" {
  description = "Set with TF_VAR_google_client_secret; never commit it"
  type        = string
  sensitive   = true
}

variable "cognito_domain_prefix" {
  description = "Globally unique prefix for <prefix>.auth.us-east-1.amazoncognito.com"
  type        = string
  default     = "receiptvault-martykokes"
}

variable "dev_origins" {
  description = "Local dev server origins allowed by CORS and as sign-in callbacks"
  type        = list(string)
  default     = ["http://localhost:5173"]
}

variable "budget_alert_email" {
  description = "Where AWS Budgets sends the $10 and $15 alerts"
  type        = string
}

variable "aurora_engine_version" {
  description = "Must support scaling to 0 ACU. Check: aws rds describe-db-engine-versions --engine aurora-postgresql --query \"DBEngineVersions[].EngineVersion\""
  type        = string
  default     = "16.8"
}

variable "lambda_dist_dir" {
  description = "Build output of receiptvault-api, relative to envs/prod"
  type        = string
  default     = "../../../receiptvault-api/dist"
}
