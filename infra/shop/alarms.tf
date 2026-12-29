# The two groups swap jobs at every release, so an alarm on one of them would watch the wrong side half the time.
# These work out the number for each side and look at the worse one.
locals {
  sides = { a = "blue", b = "green" }
}

resource "aws_cloudwatch_metric_alarm" "errors" {
  alarm_name          = "${local.name}-errors"
  alarm_description   = "More than 5% of requests to either version failed in the last minute"
  comparison_operator = "GreaterThanThreshold"
  threshold           = 5
  evaluation_periods  = 1
  treat_missing_data  = "notBreaching"
  alarm_actions       = aws_sns_topic.alerts[*].arn

  metric_query {
    id          = "worst"
    label       = "Worst error rate, percent"
    return_data = true
    expression  = "MAX([rate_a, rate_b])"
  }
  dynamic "metric_query" {
    for_each = local.sides
    content {
      id         = "rate_${metric_query.key}"
      expression = "IF(FILL(requests_${metric_query.key}, 0) >= 20, 100 * FILL(errors_${metric_query.key}, 0) / requests_${metric_query.key}, 0)"
    }
  }
  dynamic "metric_query" {
    for_each = local.sides
    content {
      id = "requests_${metric_query.key}"
      metric {
        namespace   = "AWS/ApplicationELB"
        metric_name = "RequestCount"
        stat        = "Sum"
        period      = 60
        dimensions  = { LoadBalancer = aws_lb.main.arn_suffix, TargetGroup = aws_lb_target_group.side[metric_query.value].arn_suffix }
      }
    }
  }
  dynamic "metric_query" {
    for_each = local.sides
    content {
      id = "errors_${metric_query.key}"
      metric {
        namespace   = "AWS/ApplicationELB"
        metric_name = "HTTPCode_Target_5XX_Count"
        stat        = "Sum"
        period      = 60
        dimensions  = { LoadBalancer = aws_lb.main.arn_suffix, TargetGroup = aws_lb_target_group.side[metric_query.value].arn_suffix }
      }
    }
  }
}

resource "aws_cloudwatch_metric_alarm" "slow" {
  alarm_name          = "${local.name}-slow"
  alarm_description   = "One in twenty requests to either version took over half a second"
  comparison_operator = "GreaterThanThreshold"
  threshold           = 0.5
  evaluation_periods  = 1
  treat_missing_data  = "notBreaching"
  alarm_actions       = aws_sns_topic.alerts[*].arn

  metric_query {
    id          = "worst"
    label       = "Worst p95, seconds"
    return_data = true
    expression  = "MAX([FILL(p95_a, 0), FILL(p95_b, 0)])"
  }
  dynamic "metric_query" {
    for_each = local.sides
    content {
      id = "p95_${metric_query.key}"
      metric {
        namespace   = "AWS/ApplicationELB"
        metric_name = "TargetResponseTime"
        stat        = "p95"
        period      = 60
        dimensions  = { LoadBalancer = aws_lb.main.arn_suffix, TargetGroup = aws_lb_target_group.side[metric_query.value].arn_suffix }
      }
    }
  }
}

resource "aws_cloudwatch_dashboard" "releases" {
  dashboard_name = local.name
  dashboard_body = jsonencode({ widgets = [for i, w in [
    { title = "Requests a minute, by side", metric = "RequestCount", stat = "Sum" },
    { title = "Failed requests a minute, by side", metric = "HTTPCode_Target_5XX_Count", stat = "Sum" },
    { title = "p95 response time in seconds, by side", metric = "TargetResponseTime", stat = "p95" },
    ] : {
    type = "metric", x = 0, y = i * 6, width = 18, height = 6
    properties = {
      title = w.title, region = "us-east-1", period = 60, stat = w.stat, view = "timeSeries"
      metrics = [for side in ["blue", "green"] : [
        "AWS/ApplicationELB", w.metric, "TargetGroup", aws_lb_target_group.side[side].arn_suffix,
        "LoadBalancer", aws_lb.main.arn_suffix, { label = side, color = side == "blue" ? "#257de0" : "#2f9e66" }
      ]]
    }
  }] })
}
