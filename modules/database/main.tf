# Aurora Serverless v2 PostgreSQL that scales to 0 ACU when idle, reached only
# through the RDS Data API. The master password is generated and stored in
# Secrets Manager by RDS. The cluster sits in the default VPC with a security
# group that allows no inbound traffic; the Data API doesn't need any.

variable "name" {
  type = string
}

variable "engine_version" {
  description = "Aurora PostgreSQL version that supports scaling to zero (16.3+ or 17.4+)"
  type        = string
}

variable "database_name" {
  type    = string
  default = "receiptvault"
}

variable "max_capacity" {
  description = "Max ACUs; 2 is plenty for two users"
  type        = number
  default     = 2
}

variable "seconds_until_auto_pause" {
  type    = number
  default = 300
}

data "aws_vpc" "default" {
  default = true
}

data "aws_subnets" "default" {
  filter {
    name   = "vpc-id"
    values = [data.aws_vpc.default.id]
  }
  filter {
    name   = "default-for-az"
    values = ["true"]
  }
}

resource "aws_db_subnet_group" "this" {
  name       = var.name
  subnet_ids = data.aws_subnets.default.ids
}

resource "aws_security_group" "this" {
  name        = "${var.name}-db"
  description = "Aurora for ${var.name}; no inbound access, Data API only"
  vpc_id      = data.aws_vpc.default.id
}

resource "aws_rds_cluster" "this" {
  cluster_identifier          = var.name
  engine                      = "aurora-postgresql"
  engine_mode                 = "provisioned"
  engine_version              = var.engine_version
  database_name               = var.database_name
  master_username             = "rvadmin"
  manage_master_user_password = true
  enable_http_endpoint        = true

  db_subnet_group_name   = aws_db_subnet_group.this.name
  vpc_security_group_ids = [aws_security_group.this.id]

  storage_encrypted         = true
  backup_retention_period   = 7
  preferred_backup_window   = "07:00-08:00"
  copy_tags_to_snapshot     = true
  deletion_protection       = true
  skip_final_snapshot       = false
  final_snapshot_identifier = "${var.name}-final"

  serverlessv2_scaling_configuration {
    min_capacity             = 0
    max_capacity             = var.max_capacity
    seconds_until_auto_pause = var.seconds_until_auto_pause
  }
}

resource "aws_rds_cluster_instance" "this" {
  identifier          = "${var.name}-1"
  cluster_identifier  = aws_rds_cluster.this.id
  instance_class      = "db.serverless"
  engine              = aws_rds_cluster.this.engine
  engine_version      = aws_rds_cluster.this.engine_version
  publicly_accessible = false
}

output "cluster_arn" {
  value = aws_rds_cluster.this.arn
}

output "secret_arn" {
  value = aws_rds_cluster.this.master_user_secret[0].secret_arn
}

output "database_name" {
  value = aws_rds_cluster.this.database_name
}
