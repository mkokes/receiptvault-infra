data "aws_caller_identity" "current" {}

locals {
  name       = "receiptvault"
  account_id = data.aws_caller_identity.current.account_id
  app_origin = "https://${var.domain_name}"
  origins    = concat([local.app_origin], var.dev_origins)

  receipts_bucket = "${local.name}-receipts-${local.account_id}"
}

module "storage" {
  source          = "../../modules/storage"
  bucket_name     = local.receipts_bucket
  allowed_origins = local.origins
}

module "database" {
  source         = "../../modules/database"
  name           = local.name
  engine_version = var.aurora_engine_version
}

module "auth" {
  source               = "../../modules/auth"
  name                 = local.name
  domain_prefix        = var.cognito_domain_prefix
  callback_urls        = [for o in local.origins : "${o}/auth/callback"]
  logout_urls          = [for o in local.origins : "${o}/"]
  allowed_emails       = var.allowed_emails
  google_client_id     = var.google_client_id
  google_client_secret = var.google_client_secret
  lambda_dist_dir      = var.lambda_dist_dir
}

module "api" {
  source               = "../../modules/api"
  name                 = local.name
  lambda_dist_dir      = var.lambda_dist_dir
  cors_origins         = local.origins
  jwt_issuer           = module.auth.issuer
  jwt_audience         = [module.auth.client_id]
  user_pool_id         = module.auth.user_pool_id
  user_pool_arn        = module.auth.user_pool_arn
  allowed_emails       = var.allowed_emails
  receipts_bucket_name = module.storage.bucket_name
  receipts_bucket_arn  = module.storage.bucket_arn
  db_cluster_arn       = module.database.cluster_arn
  db_secret_arn        = module.database.secret_arn
  db_name              = module.database.database_name
}

module "jobs" {
  source               = "../../modules/jobs"
  name                 = local.name
  lambda_dist_dir      = var.lambda_dist_dir
  receipts_bucket_name = module.storage.bucket_name
  receipts_bucket_arn  = module.storage.bucket_arn
  db_cluster_arn       = module.database.cluster_arn
  db_secret_arn        = module.database.secret_arn
  db_name              = module.database.database_name
}

module "frontend" {
  source             = "../../modules/frontend"
  domain_name        = var.domain_name
  bucket_name        = "${local.name}-app-${local.account_id}"
  cloudflare_zone_id = var.cloudflare_zone_id
  api_origin         = module.api.url
  auth_origin        = "https://${module.auth.login_domain}"
  receipts_bucket_origins = [
    "https://${local.receipts_bucket}.s3.amazonaws.com",
    "https://${local.receipts_bucket}.s3.us-east-1.amazonaws.com",
  ]
}

# Alerts so a bug or a leaked token can't quietly run up costs.
resource "aws_budgets_budget" "monthly" {
  name         = "${local.name}-monthly"
  budget_type  = "COST"
  limit_amount = "15"
  limit_unit   = "USD"
  time_unit    = "MONTHLY"

  dynamic "notification" {
    for_each = [10, 15]
    content {
      comparison_operator        = "GREATER_THAN"
      notification_type          = "ACTUAL"
      threshold                  = notification.value
      threshold_type             = "ABSOLUTE_VALUE"
      subscriber_email_addresses = [var.budget_alert_email]
    }
  }

  notification {
    comparison_operator        = "GREATER_THAN"
    notification_type          = "FORECASTED"
    threshold                  = 15
    threshold_type             = "ABSOLUTE_VALUE"
    subscriber_email_addresses = [var.budget_alert_email]
  }
}
