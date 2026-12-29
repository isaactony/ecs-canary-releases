# Where every release goes first. No customers here, so there is nobody to protect and no reason to wait.
terraform {
  required_version = ">= 1.11"
  required_providers { aws = { source = "hashicorp/aws", version = "~> 6.75" } }
  backend "s3" {
    key          = "checkout/staging.tfstate"
    region       = "us-east-1"
    use_lockfile = true
  }
}

variable "first_image_tag" { type = string }

variable "profile" {
  type    = string
  default = null
}

provider "aws" {
  region  = "us-east-1"
  profile = var.profile
  default_tags { tags = { Project = "ecs-canary", Environment = "staging" } }
}

module "shop" {
  source           = "../shop"
  environment      = "staging"
  first_image_tag  = var.first_image_tag
  containers       = 1
  canary_percent   = 10
  canary_minutes   = 0
  keep_old_minutes = 0
  settings         = { PAYMENTS_MODE = "test" }
}

output "url" { value = module.shop.url }
