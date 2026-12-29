# Made once. The image store, and the only door GitHub has into this AWS account.
terraform {
  required_version = ">= 1.11"
  required_providers { aws = { source = "hashicorp/aws", version = "~> 6.75" } }
  backend "s3" {
    key          = "checkout/shared.tfstate"
    region       = "us-east-1"
    use_lockfile = true
  }
}

variable "repository" {
  description = "The GitHub repository allowed to release, as owner/name"
  type        = string
}

variable "owner_id" {
  description = "gh api repos/OWNER/NAME --jq .owner.id"
  type        = number
}

variable "repository_id" {
  description = "gh api repos/OWNER/NAME --jq .id"
  type        = number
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

data "aws_caller_identity" "me" {}

locals {
  account = data.aws_caller_identity.me.account_id
  owner   = split("/", var.repository)[0]
  name    = split("/", var.repository)[1]
  # Repositories made after 15 July 2026 carry their ids, so nobody can take over the name later and inherit the access.
  subject = "repo:${local.owner}@${var.owner_id}/${local.name}@${var.repository_id}:environment:production"
}

resource "aws_ecr_repository" "checkout" {
  name                 = "checkout"
  image_tag_mutability = "IMMUTABLE" # a tag always means the same image, so a rollback is really a rollback
  force_delete         = true
  image_scanning_configuration { scan_on_push = true }
}

resource "aws_ecr_lifecycle_policy" "checkout" {
  repository = aws_ecr_repository.checkout.name
  policy = jsonencode({ rules = [{
    rulePriority = 1, description = "Keep the last 20 releases", action = { type = "expire" }
    selection    = { tagStatus = "any", countType = "imageCountMoreThan", countNumber = 20 }
  }] })
}

resource "aws_iam_openid_connect_provider" "github" {
  url            = "https://token.actions.githubusercontent.com"
  client_id_list = ["sts.amazonaws.com"]
}

# GitHub gets a pass that lasts an hour, only for this repository, and only from its production environment.
resource "aws_iam_role" "release" {
  name = "checkout-release"
  assume_role_policy = jsonencode({ Version = "2012-10-17", Statement = [{
    Effect    = "Allow", Action = "sts:AssumeRoleWithWebIdentity"
    Principal = { Federated = aws_iam_openid_connect_provider.github.arn }
    Condition = { StringEquals = {
      "token.actions.githubusercontent.com:aud" = "sts.amazonaws.com"
      "token.actions.githubusercontent.com:sub" = local.subject
    } }
  }] })
}

resource "aws_iam_role_policy" "release" {
  name = "release-checkout"
  role = aws_iam_role.release.id
  policy = jsonencode({ Version = "2012-10-17", Statement = [
    { Effect = "Allow", Action = "ecr:GetAuthorizationToken", Resource = "*" },
    {
      Effect = "Allow", Resource = aws_ecr_repository.checkout.arn
      Action = [
        "ecr:BatchCheckLayerAvailability", "ecr:BatchGetImage", "ecr:CompleteLayerUpload", "ecr:DescribeImageScanFindings",
        "ecr:DescribeImages", "ecr:GetDownloadUrlForLayer", "ecr:InitiateLayerUpload", "ecr:PutImage", "ecr:UploadLayerPart",
      ]
    },
    { Effect = "Allow", Action = ["ecs:DescribeTaskDefinition", "ecs:RegisterTaskDefinition"], Resource = "*" },
    {
      Effect    = "Allow", Action = "ecs:TagResource"
      Resource  = "arn:aws:ecs:us-east-1:${local.account}:task-definition/checkout:*"
      Condition = { StringEquals = { "ecs:CreateAction" = "RegisterTaskDefinition" } }
    },
    {
      Effect   = "Allow", Action = ["ecs:DescribeServices", "ecs:UpdateService", "ecs:ListServiceDeployments", "ecs:DescribeServiceDeployments"]
      Resource = ["arn:aws:ecs:us-east-1:${local.account}:service/checkout/checkout", "arn:aws:ecs:us-east-1:${local.account}:service-deployment/checkout/checkout/*"]
    },
    {
      Effect = "Allow", Action = "cloudwatch:DescribeAlarms", Resource = "*"
    },
    {
      Effect    = "Allow", Action = "iam:PassRole"
      Resource  = ["arn:aws:iam::${local.account}:role/checkout-start", "arn:aws:iam::${local.account}:role/checkout-app"]
      Condition = { StringEquals = { "iam:PassedToService" = "ecs-tasks.amazonaws.com" } }
    },
  ] })
}

output "release_role" { value = aws_iam_role.release.arn }
output "image" { value = aws_ecr_repository.checkout.repository_url }
