data "aws_iam_policy_document" "trust" {
  for_each = { tasks = "ecs-tasks.amazonaws.com", ecs = "ecs.amazonaws.com", lambda = "lambda.amazonaws.com" }
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = [each.value]
    }
  }
}

# Starts the container. Pulls the image and writes the logs.
resource "aws_iam_role" "start" {
  name               = "${local.name}-start"
  assume_role_policy = data.aws_iam_policy_document.trust["tasks"].json
}

resource "aws_iam_role_policy_attachment" "start" {
  role       = aws_iam_role.start.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AmazonECSTaskExecutionRolePolicy"
}

# What the application itself may do on AWS, which is nothing.
resource "aws_iam_role" "app" {
  name               = "${local.name}-app"
  assume_role_policy = data.aws_iam_policy_document.trust["tasks"].json
}

# Lets ECS move the load balancer's weights and call the smoke test.
resource "aws_iam_role" "ecs" {
  name               = "${local.name}-ecs"
  assume_role_policy = data.aws_iam_policy_document.trust["ecs"].json
}

resource "aws_iam_role_policy_attachment" "ecs" {
  role       = aws_iam_role.ecs.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonECSInfrastructureRolePolicyForLoadBalancers"
}

resource "aws_iam_role_policy" "ecs" {
  name = "call-smoke-test"
  role = aws_iam_role.ecs.id
  policy = jsonencode({ Version = "2012-10-17", Statement = [{
    Effect = "Allow", Action = "lambda:InvokeFunction", Resource = [aws_lambda_function.smoke.arn, "${aws_lambda_function.smoke.arn}:*"]
  }] })
}

resource "aws_cloudwatch_log_group" "logs" {
  for_each          = toset(["app", "load"])
  name              = "/ecs/${local.name}/${each.key}"
  retention_in_days = 7
}

resource "aws_ecs_cluster" "main" { name = local.name }

resource "aws_ecs_task_definition" "app" {
  family                   = local.name
  requires_compatibilities = ["FARGATE"]
  network_mode             = "awsvpc"
  cpu                      = 256
  memory                   = 512
  execution_role_arn       = aws_iam_role.start.arn
  task_role_arn            = aws_iam_role.app.arn
  runtime_platform {
    cpu_architecture        = "ARM64"
    operating_system_family = "LINUX"
  }
  container_definitions = jsonencode([{
    name                   = "checkout"
    image                  = "${data.aws_ecr_repository.checkout.repository_url}:${var.first_image_tag}"
    essential              = true
    readonlyRootFilesystem = true
    portMappings           = [{ containerPort = 8080, protocol = "tcp" }]
    environment            = [for name, value in var.settings : { name = name, value = value }]
    logConfiguration = { logDriver = "awslogs", options = {
      awslogs-group = aws_cloudwatch_log_group.logs["app"].name, awslogs-region = "us-east-1", awslogs-stream-prefix = "app"
    } }
  }])
}

resource "aws_ecs_service" "app" {
  name                               = local.name
  cluster                            = aws_ecs_cluster.main.id
  task_definition                    = aws_ecs_task_definition.app.arn
  desired_count                      = var.containers
  launch_type                        = "FARGATE"
  deployment_minimum_healthy_percent = 100
  deployment_maximum_percent         = 200
  health_check_grace_period_seconds  = 30
  wait_for_steady_state              = true

  network_configuration {
    subnets         = aws_subnet.private[*].id
    security_groups = [aws_security_group.app.id]
  }

  load_balancer {
    target_group_arn = aws_lb_target_group.side["blue"].arn
    container_name   = "checkout"
    container_port   = 8080
    advanced_configuration {
      alternate_target_group_arn = aws_lb_target_group.side["green"].arn
      production_listener_rule   = aws_lb_listener_rule.customers.arn
      test_listener_rule         = aws_lb_listener_rule.test.arn
      role_arn                   = aws_iam_role.ecs.arn
    }
  }

  deployment_configuration {
    strategy             = "CANARY"
    bake_time_in_minutes = var.keep_old_minutes
    canary_configuration {
      canary_percent              = var.canary_percent
      canary_bake_time_in_minutes = var.canary_minutes
    }
    lifecycle_hook {
      hook_target_arn  = aws_lambda_function.smoke.arn
      role_arn         = aws_iam_role.ecs.arn
      lifecycle_stages = ["POST_TEST_TRAFFIC_SHIFT"]
    }
  }

  deployment_circuit_breaker {
    enable   = true
    rollback = true
  }

  alarms {
    enable      = true
    rollback    = true
    alarm_names = [aws_cloudwatch_metric_alarm.errors.alarm_name, aws_cloudwatch_metric_alarm.slow.alarm_name]
  }

  depends_on = [aws_iam_role_policy_attachment.ecs, aws_iam_role_policy.ecs, aws_route_table_association.private, aws_nat_gateway.main]
  lifecycle { ignore_changes = [task_definition] } # the pipeline decides which release runs
}
