# Invented customers. Runs only when you start it, as a one-off task next to the shop.
resource "aws_ecs_task_definition" "load" {
  count                    = var.customers ? 1 : 0
  family                   = "${local.name}-load"
  requires_compatibilities = ["FARGATE"]
  network_mode             = "awsvpc"
  cpu                      = 256
  memory                   = 512
  execution_role_arn       = aws_iam_role.start.arn
  runtime_platform {
    cpu_architecture        = "ARM64"
    operating_system_family = "LINUX"
  }
  container_definitions = jsonencode([{
    name       = "k6"
    image      = "grafana/k6:1.3.0"
    essential  = true
    entryPoint = ["sh", "-c"]
    command    = ["echo \"$SCRIPT\" | base64 -d > /tmp/shop.js && exec k6 run --quiet /tmp/shop.js"]
    environment = [
      { name = "SCRIPT", value = filebase64("${path.module}/../../load/shop.js") },
      { name = "URL", value = "http://${aws_lb.main.dns_name}" },
      { name = "RATE", value = "30" },
      { name = "APPS", value = "4.2,4.2,3.1,none" }, # one in four never updated their phone app
      { name = "DURATION", value = "3h" },
    ]
    logConfiguration = { logDriver = "awslogs", options = {
      awslogs-group = aws_cloudwatch_log_group.logs["load"].name, awslogs-region = "us-east-1", awslogs-stream-prefix = "k6"
    } }
  }])
}

output "load_network" {
  value = "awsvpcConfiguration={subnets=[${join(",", aws_subnet.private[*].id)}],securityGroups=[${aws_security_group.app.id}]}"
}
