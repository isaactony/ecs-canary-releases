# One shop. Staging and production both use this, so staging is a real rehearsal and not a lookalike.
terraform {
  required_providers {
    aws     = { source = "hashicorp/aws", version = "~> 6.75" }
    random  = { source = "hashicorp/random", version = "~> 3.9" }
    archive = { source = "hashicorp/archive", version = "~> 2.7" }
  }
}

variable "environment" { type = string }

variable "first_image_tag" {
  description = "The release to start with. After that, the pipeline decides what runs"
  type        = string
}

variable "containers" { type = number }

variable "canary_percent" { type = number }

variable "canary_minutes" {
  description = "How long the few customers try the new version. It must be longer than the alarms take to react"
  type        = number
}

variable "keep_old_minutes" {
  description = "How long the old version stays ready after everyone has moved"
  type        = number
}

variable "settings" {
  description = "Environment variables for the application"
  type        = map(string)
  default     = {}
}

variable "customers" {
  description = "Create the invented customers"
  type        = bool
  default     = false
}

variable "alert_email" {
  description = "Who hears about a rollback. Leave it out for nobody"
  type        = string
  default     = null
}

locals { name = "checkout-${var.environment}" }

data "aws_ecr_repository" "checkout" { name = "checkout" }
