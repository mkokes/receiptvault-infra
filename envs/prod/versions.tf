terraform {
  required_version = ">= 1.10"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
    cloudflare = {
      source  = "cloudflare/cloudflare"
      version = "~> 5.0"
    }
    archive = {
      source  = "hashicorp/archive"
      version = "~> 2.0"
    }
  }

  # Partial config: the bucket comes from bootstrap's output, passed at init:
  #   terraform init -backend-config="bucket=receiptvault-tfstate-<account-id>"
  backend "s3" {
    key          = "prod/terraform.tfstate"
    region       = "us-east-1"
    encrypt      = true
    use_lockfile = true
  }
}

provider "aws" {
  region = "us-east-1"
  default_tags {
    tags = { Project = "receiptvault", Environment = "prod", ManagedBy = "terraform" }
  }
}

# Reads CLOUDFLARE_API_TOKEN (Zone DNS Edit on martykokes.com only).
provider "cloudflare" {}
