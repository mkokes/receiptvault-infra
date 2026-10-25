# HTTP API with a Cognito JWT authorizer in front of the receipt API Lambda,
# plus the extraction worker it invokes asynchronously.

variable "name" {
  type = string
}

variable "lambda_dist_dir" {
  type = string
}

variable "cors_origins" {
  type = list(string)
}

variable "jwt_issuer" {
  type = string
}

variable "jwt_audience" {
  description = "Cognito app client IDs whose access tokens are accepted"
  type        = list(string)
}

variable "user_pool_id" {
  type = string
}

variable "user_pool_arn" {
  type = string
}

variable "allowed_emails" {
  type = list(string)
}

variable "receipts_bucket_name" {
  type = string
}

variable "receipts_bucket_arn" {
  type = string
}

variable "db_cluster_arn" {
  type = string
}

variable "db_secret_arn" {
  type = string
}

variable "db_name" {
  type = string
}

variable "throttle_rate_limit" {
  description = "Steady-state requests per second across the API"
  type        = number
  default     = 10
}

variable "throttle_burst_limit" {
  type    = number
  default = 20
}

locals {
  db_env = {
    DB_CLUSTER_ARN = var.db_cluster_arn
    DB_SECRET_ARN  = var.db_secret_arn
    DB_NAME        = var.db_name
  }

  data_api_statements = [
    {
      Effect = "Allow"
      Action = [
        "rds-data:ExecuteStatement",
        "rds-data:BatchExecuteStatement",
        "rds-data:BeginTransaction",
        "rds-data:CommitTransaction",
        "rds-data:RollbackTransaction",
      ]
      Resource = var.db_cluster_arn
    },
    {
      Effect   = "Allow"
      Action   = "secretsmanager:GetSecretValue"
      Resource = var.db_secret_arn
    },
  ]

  receipts_objects = "${var.receipts_bucket_arn}/receipts/*"
}

module "worker" {
  source      = "../lambda"
  name        = "${var.name}-worker"
  source_dir  = "${var.lambda_dist_dir}/worker"
  timeout     = 60
  memory_size = 512
  environment = merge(local.db_env, {
    RECEIPTS_BUCKET = var.receipts_bucket_name
  })
  policy_statements = concat(local.data_api_statements, [
    {
      Effect   = "Allow"
      Action   = "textract:AnalyzeExpense"
      Resource = "*"
    },
    {
      # Textract reads the image with the worker's credentials.
      Effect   = "Allow"
      Action   = "s3:GetObject"
      Resource = local.receipts_objects
    },
  ])
}

# Failed extractions are marked failed and retried by the user, not by Lambda.
resource "aws_lambda_function_event_invoke_config" "worker" {
  function_name                = module.worker.function_name
  maximum_retry_attempts       = 0
  maximum_event_age_in_seconds = 3600
}

module "api" {
  source      = "../lambda"
  name        = "${var.name}-api"
  source_dir  = "${var.lambda_dist_dir}/api"
  timeout     = 29 # HTTP API integrations time out at 30 seconds
  memory_size = 512
  environment = merge(local.db_env, {
    RECEIPTS_BUCKET      = var.receipts_bucket_name
    WORKER_FUNCTION_NAME = module.worker.function_name
    USER_POOL_ID         = var.user_pool_id
    ALLOWED_EMAILS       = join(",", var.allowed_emails)
  })
  policy_statements = concat(local.data_api_statements, [
    {
      # GetObject also covers HeadObject; Put is presigned for uploads.
      Effect   = "Allow"
      Action   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
      Resource = local.receipts_objects
    },
    {
      # Lets HeadObject return 404 rather than 403 for a page not uploaded yet.
      Effect    = "Allow"
      Action    = "s3:ListBucket"
      Resource  = var.receipts_bucket_arn
      Condition = { StringLike = { "s3:prefix" = ["receipts/*"] } }
    },
    {
      Effect   = "Allow"
      Action   = "lambda:InvokeFunction"
      Resource = module.worker.arn
    },
    {
      Effect   = "Allow"
      Action   = "cognito-idp:AdminGetUser"
      Resource = var.user_pool_arn
    },
  ])
}

resource "aws_apigatewayv2_api" "this" {
  name          = var.name
  protocol_type = "HTTP"

  cors_configuration {
    allow_origins = var.cors_origins
    allow_methods = ["GET", "POST", "PATCH", "DELETE", "OPTIONS"]
    allow_headers = ["authorization", "content-type"]
    max_age       = 3600
  }
}

resource "aws_apigatewayv2_authorizer" "cognito" {
  api_id           = aws_apigatewayv2_api.this.id
  name             = "cognito"
  authorizer_type  = "JWT"
  identity_sources = ["$request.header.Authorization"]

  jwt_configuration {
    issuer   = var.jwt_issuer
    audience = var.jwt_audience
  }
}

resource "aws_apigatewayv2_integration" "api" {
  api_id                 = aws_apigatewayv2_api.this.id
  integration_type       = "AWS_PROXY"
  integration_uri        = module.api.invoke_arn
  payload_format_version = "2.0"
}

resource "aws_apigatewayv2_route" "this" {
  for_each = toset([
    "POST /uploads",
    "POST /receipts",
    "GET /receipts",
    "GET /receipts/{id}",
    "PATCH /receipts/{id}",
    "DELETE /receipts/{id}",
    "GET /me",
  ])

  api_id             = aws_apigatewayv2_api.this.id
  route_key          = each.value
  target             = "integrations/${aws_apigatewayv2_integration.api.id}"
  authorization_type = "JWT"
  authorizer_id      = aws_apigatewayv2_authorizer.cognito.id
}

resource "aws_cloudwatch_log_group" "access" {
  name              = "/aws/apigateway/${var.name}"
  retention_in_days = 30
}

resource "aws_apigatewayv2_stage" "default" {
  api_id      = aws_apigatewayv2_api.this.id
  name        = "$default"
  auto_deploy = true

  default_route_settings {
    throttling_rate_limit  = var.throttle_rate_limit
    throttling_burst_limit = var.throttle_burst_limit
  }

  access_log_settings {
    destination_arn = aws_cloudwatch_log_group.access.arn
    format = jsonencode({
      requestId = "$context.requestId"
      time      = "$context.requestTime"
      route     = "$context.routeKey"
      status    = "$context.status"
      latencyMs = "$context.responseLatency"
      sub       = "$context.authorizer.claims.sub"
      error     = "$context.authorizer.error"
    })
  }
}

resource "aws_lambda_permission" "api" {
  statement_id  = "AllowApiGatewayInvoke"
  action        = "lambda:InvokeFunction"
  function_name = module.api.function_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_apigatewayv2_api.this.execution_arn}/*/*"
}

output "url" {
  value = aws_apigatewayv2_api.this.api_endpoint
}
