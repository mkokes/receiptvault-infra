# Private receipts image bucket. Images are reached only through presigned
# URLs. Versioning stays off so deleted images are really gone, and a lifecycle
# rule expires anything the nightly retention job misses.

variable "bucket_name" {
  type = string
}

variable "allowed_origins" {
  description = "Origins allowed to PUT and GET images with presigned URLs"
  type        = list(string)
}

variable "backstop_expiration_days" {
  description = "Retention period plus a grace period (3 years + 30 days)"
  type        = number
  default     = 1125
}

resource "aws_s3_bucket" "receipts" {
  bucket = var.bucket_name
}

resource "aws_s3_bucket_public_access_block" "receipts" {
  bucket                  = aws_s3_bucket.receipts.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_ownership_controls" "receipts" {
  bucket = aws_s3_bucket.receipts.id
  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "receipts" {
  bucket = aws_s3_bucket.receipts.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_cors_configuration" "receipts" {
  bucket = aws_s3_bucket.receipts.id
  cors_rule {
    allowed_methods = ["PUT", "GET", "HEAD"]
    allowed_origins = var.allowed_origins
    allowed_headers = ["content-type", "content-length"]
    expose_headers  = ["etag"]
    max_age_seconds = 3600
  }
}

resource "aws_s3_bucket_lifecycle_configuration" "receipts" {
  bucket = aws_s3_bucket.receipts.id

  rule {
    id     = "retention-backstop"
    status = "Enabled"
    filter {
      prefix = "receipts/"
    }
    expiration {
      days = var.backstop_expiration_days
    }
  }

  rule {
    id     = "abort-incomplete-uploads"
    status = "Enabled"
    filter {}
    abort_incomplete_multipart_upload {
      days_after_initiation = 7
    }
  }
}

resource "aws_s3_bucket_policy" "receipts" {
  bucket = aws_s3_bucket.receipts.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid       = "DenyInsecureTransport"
      Effect    = "Deny"
      Principal = "*"
      Action    = "s3:*"
      Resource  = [aws_s3_bucket.receipts.arn, "${aws_s3_bucket.receipts.arn}/*"]
      Condition = { Bool = { "aws:SecureTransport" = "false" } }
    }]
  })
  depends_on = [aws_s3_bucket_public_access_block.receipts]
}

output "bucket_name" {
  value = aws_s3_bucket.receipts.bucket
}

output "bucket_arn" {
  value = aws_s3_bucket.receipts.arn
}
