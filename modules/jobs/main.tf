# Nightly retention job: EventBridge Scheduler invokes a Lambda that deletes
# receipts (rows and images) that entered the archive more than 3 years ago.

variable "name" {
  type = string
}

variable "lambda_dist_dir" {
  type = string
}

variable "schedule_expression" {
  description = "When the retention job runs"
  type        = string
  default     = "cron(0 3 * * ? *)"
}

variable "schedule_timezone" {
  type    = string
  default = "America/Chicago"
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

module "retention" {
  source     = "../lambda"
  name       = "${var.name}-retention"
  source_dir = "${var.lambda_dist_dir}/retention"
  timeout    = 300
  environment = {
    DB_CLUSTER_ARN  = var.db_cluster_arn
    DB_SECRET_ARN   = var.db_secret_arn
    DB_NAME         = var.db_name
    RECEIPTS_BUCKET = var.receipts_bucket_name
  }
  policy_statements = [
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
    {
      Effect   = "Allow"
      Action   = "s3:DeleteObject"
      Resource = "${var.receipts_bucket_arn}/receipts/*"
    },
  ]
}

resource "aws_iam_role" "scheduler" {
  name = "${var.name}-scheduler"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "scheduler.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy" "scheduler" {
  name = "invoke-retention"
  role = aws_iam_role.scheduler.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = "lambda:InvokeFunction"
      Resource = module.retention.arn
    }]
  })
}

resource "aws_scheduler_schedule" "retention" {
  name                         = "${var.name}-retention"
  schedule_expression          = var.schedule_expression
  schedule_expression_timezone = var.schedule_timezone

  flexible_time_window {
    mode = "OFF"
  }

  target {
    arn      = module.retention.arn
    role_arn = aws_iam_role.scheduler.arn
    retry_policy {
      maximum_retry_attempts = 2
    }
  }
}

output "retention_function_name" {
  value = module.retention.function_name
}
