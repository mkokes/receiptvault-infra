# Cognito user pool for the two household members: no self sign-up, email +
# password with required TOTP MFA, Sign in with Google, and a pre-sign-up
# Lambda that allowlists emails and links Google identities to native users.

variable "name" {
  type = string
}

variable "domain_prefix" {
  description = "Cognito managed login domain prefix (<prefix>.auth.us-east-1.amazoncognito.com)"
  type        = string
}

variable "callback_urls" {
  type = list(string)
}

variable "logout_urls" {
  type = list(string)
}

variable "allowed_emails" {
  type = list(string)
}

variable "google_client_id" {
  type = string
}

variable "google_client_secret" {
  type      = string
  sensitive = true
}

variable "lambda_dist_dir" {
  type = string
}

data "aws_region" "current" {}

module "pre_sign_up" {
  source     = "../lambda"
  name       = "${var.name}-pre-sign-up"
  source_dir = "${var.lambda_dist_dir}/preSignUp"
  timeout    = 5
  environment = {
    ALLOWED_EMAILS = join(",", var.allowed_emails)
  }
}

resource "aws_cognito_user_pool" "this" {
  name                     = var.name
  user_pool_tier           = "ESSENTIALS"
  username_attributes      = ["email"]
  auto_verified_attributes = ["email"]
  deletion_protection      = "ACTIVE"
  mfa_configuration        = "ON"

  software_token_mfa_configuration {
    enabled = true
  }

  admin_create_user_config {
    allow_admin_create_user_only = true
  }

  account_recovery_setting {
    recovery_mechanism {
      name     = "verified_email"
      priority = 1
    }
  }

  password_policy {
    minimum_length                   = 12
    require_lowercase                = false
    require_uppercase                = false
    require_numbers                  = false
    require_symbols                  = false
    temporary_password_validity_days = 7
  }

  user_attribute_update_settings {
    attributes_require_verification_before_update = ["email"]
  }

  lambda_config {
    pre_sign_up = module.pre_sign_up.arn
  }
}

resource "aws_iam_role_policy" "pre_sign_up_cognito" {
  name = "cognito-link-users"
  role = module.pre_sign_up.role_name
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Action = [
        "cognito-idp:ListUsers",
        "cognito-idp:AdminCreateUser",
        "cognito-idp:AdminLinkProviderForUser",
      ]
      Resource = aws_cognito_user_pool.this.arn
    }]
  })
}

resource "aws_lambda_permission" "pre_sign_up" {
  statement_id  = "AllowCognitoInvoke"
  action        = "lambda:InvokeFunction"
  function_name = module.pre_sign_up.function_name
  principal     = "cognito-idp.amazonaws.com"
  source_arn    = aws_cognito_user_pool.this.arn
}

resource "aws_cognito_identity_provider" "google" {
  user_pool_id  = aws_cognito_user_pool.this.id
  provider_name = "Google"
  provider_type = "Google"

  provider_details = {
    client_id        = var.google_client_id
    client_secret    = var.google_client_secret
    authorize_scopes = "openid email profile"
  }

  attribute_mapping = {
    email          = "email"
    email_verified = "email_verified"
    name           = "name"
    username       = "sub"
  }

  # Cognito adds read-only endpoint details after creation.
  lifecycle {
    ignore_changes = [provider_details["attributes_url"], provider_details["attributes_url_add_attributes"], provider_details["authorize_url"], provider_details["oidc_issuer"], provider_details["token_request_method"], provider_details["token_url"]]
  }
}

resource "aws_cognito_user_pool_domain" "this" {
  user_pool_id          = aws_cognito_user_pool.this.id
  domain                = var.domain_prefix
  managed_login_version = 2
}

# Public client for the PWA: authorization code + PKCE, no client secret.
resource "aws_cognito_user_pool_client" "web" {
  name                                 = "${var.name}-web"
  user_pool_id                         = aws_cognito_user_pool.this.id
  generate_secret                      = false
  allowed_oauth_flows_user_pool_client = true
  allowed_oauth_flows                  = ["code"]
  allowed_oauth_scopes                 = ["openid", "email", "profile"]
  callback_urls                        = var.callback_urls
  logout_urls                          = var.logout_urls
  supported_identity_providers         = ["COGNITO", aws_cognito_identity_provider.google.provider_name]
  explicit_auth_flows                  = ["ALLOW_REFRESH_TOKEN_AUTH", "ALLOW_USER_SRP_AUTH"]
  prevent_user_existence_errors        = "ENABLED"
  enable_token_revocation              = true

  # Long-lived refresh tokens so the phones rarely need to sign in again.
  access_token_validity  = 60
  id_token_validity      = 60
  refresh_token_validity = 365
  token_validity_units {
    access_token  = "minutes"
    id_token      = "minutes"
    refresh_token = "days"
  }
}

# Managed login v2 needs a branding style per client; use Cognito's defaults.
resource "aws_cognito_managed_login_branding" "web" {
  user_pool_id                = aws_cognito_user_pool.this.id
  client_id                   = aws_cognito_user_pool_client.web.id
  use_cognito_provided_values = true
}

locals {
  login_domain = "${aws_cognito_user_pool_domain.this.domain}.auth.${data.aws_region.current.region}.amazoncognito.com"
}

output "user_pool_id" {
  value = aws_cognito_user_pool.this.id
}

output "user_pool_arn" {
  value = aws_cognito_user_pool.this.arn
}

output "client_id" {
  value = aws_cognito_user_pool_client.web.id
}

output "issuer" {
  value = "https://${aws_cognito_user_pool.this.endpoint}"
}

output "login_domain" {
  value = local.login_domain
}

output "google_redirect_uri" {
  description = "Add to the Google OAuth client's authorized redirect URIs"
  value       = "https://${local.login_domain}/oauth2/idpresponse"
}
