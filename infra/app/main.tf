terraform {
  required_version = ">= 1.11"
  required_providers {
    aws     = { source = "hashicorp/aws", version = "~> 6.75" }
    random  = { source = "hashicorp/random", version = "~> 3.9" }
    archive = { source = "hashicorp/archive", version = "~> 2.7" }
  }
  backend "s3" {
    key          = "checkout/app.tfstate"
    region       = "us-east-1"
    use_lockfile = true
  }
}

variable "first_image_tag" {
  description = "The release to start with. After that, the pipeline decides what runs"
  type        = string
}

variable "canary_percent" {
  type    = number
  default = 10
}

variable "canary_minutes" {
  description = "How long the few customers try the new version. It must be longer than the alarms take to react"
  type        = number
  default     = 5
}

variable "profile" {
  type    = string
  default = null
}

provider "aws" {
  region  = "us-east-1"
  profile = var.profile
  default_tags { tags = { Project = "ecs-canary" } }
}

locals { name = "checkout" }

data "aws_ecr_repository" "checkout" { name = local.name }
