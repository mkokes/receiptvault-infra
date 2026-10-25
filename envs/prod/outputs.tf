# Read by scripts/ to configure and deploy the other repos. These identify
# resources but are not secrets.

output "app_url" {
  value = module.frontend.url
}

output "app_bucket" {
  value = module.frontend.bucket_name
}

output "distribution_id" {
  value = module.frontend.distribution_id
}

output "api_url" {
  value = module.api.url
}

output "receipts_bucket" {
  value = module.storage.bucket_name
}

output "user_pool_id" {
  value = module.auth.user_pool_id
}

output "user_pool_client_id" {
  value = module.auth.client_id
}

output "cognito_login_domain" {
  value = module.auth.login_domain
}

output "google_redirect_uri" {
  description = "Add to the Google OAuth client's authorized redirect URIs"
  value       = module.auth.google_redirect_uri
}

output "db_cluster_arn" {
  value = module.database.cluster_arn
}

output "db_secret_arn" {
  value = module.database.secret_arn
}

output "db_name" {
  value = module.database.database_name
}
