# Where the customers are.
terraform {
  required_version = ">= 1.11"
  required_providers { aws = { source = "hashicorp/aws", version = "~> 6.75" } }
  backend "s3" {
    key          = "checkout/production.tfstate"
    region       = "us-east-1"
    use_lockfile = true
  }
}

variable "first_image_tag" { type = string }

variable "profile" {
  type    = string
  default = null
}

variable "alert_email" {
  description = "Who hears about a rollback"
  type        = string
  default     = null
}

provider "aws" {
  region  = "us-east-1"
  profile = var.profile
  default_tags { tags = { Project = "ecs-canary", Environment = "production" } }
}

module "shop" {
  source           = "../shop"
  environment      = "production"
  first_image_tag  = var.first_image_tag
  containers       = 2
  canary_percent   = 10
  canary_minutes   = 5
  keep_old_minutes = 3
  customers        = true
  alert_email      = var.alert_email
}

output "url" { value = module.shop.url }
output "load_network" { value = module.shop.load_network }
