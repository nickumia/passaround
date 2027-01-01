# A whole Passaround on AWS. Copy this folder, fill in terraform.tfvars, then:
#   bash ../../api/build_layer.sh && terraform init && terraform apply
# Keep the state private: it holds the form's signing secret. To keep it in
# S3, copy backend.tf.example to backend.tf and fill it in.

provider "aws" {
  region = var.region

  default_tags {
    tags = { Project = "Passaround", ManagedBy = "Terraform" }
  }
}

module "passaround" {
  source = "../../infra"
  # From another repo, pin a release instead:
  # source = "git::https://github.com/nickumia/passaround.git//infra?ref=v0.1.0"

  google_client_id = var.google_client_id
  allowed_emails   = var.allowed_emails
  cors_origins     = var.cors_origins
}

variable "region" {
  type    = string
  default = "us-east-1"
}

variable "google_client_id" {
  type = string
}

variable "allowed_emails" {
  type      = list(string)
  sensitive = true
}

variable "cors_origins" {
  type = list(string)
}

output "api_endpoint" {
  value = module.passaround.api_endpoint
}
