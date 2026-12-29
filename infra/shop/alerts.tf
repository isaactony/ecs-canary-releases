# Tells a person. ECS rolls back by itself, but somebody still has to find out why.
resource "aws_sns_topic" "alerts" {
  count = var.alert_email == null ? 0 : 1
  name  = "${local.name}-alerts"
}

resource "aws_sns_topic_subscription" "email" {
  count     = length(aws_sns_topic.alerts)
  topic_arn = aws_sns_topic.alerts[0].arn
  protocol  = "email"
  endpoint  = var.alert_email
}

resource "aws_cloudwatch_event_rule" "rollback" {
  count       = length(aws_sns_topic.alerts)
  name        = "${local.name}-rollback"
  description = "ECS gave up on a release"
  event_pattern = jsonencode({
    source      = ["aws.ecs"]
    detail-type = ["ECS Deployment State Change"]
    resources   = [aws_ecs_service.app.arn]
    detail      = { eventName = ["SERVICE_DEPLOYMENT_FAILED"] }
  })
}

resource "aws_cloudwatch_event_target" "rollback" {
  count = length(aws_sns_topic.alerts)
  rule  = aws_cloudwatch_event_rule.rollback[0].name
  arn   = aws_sns_topic.alerts[0].arn
  input_transformer {
    input_paths    = { why = "$.detail.reason", at = "$.detail.updatedAt" }
    input_template = "\"A release to ${local.name} was taken back at <at>. <why>\""
  }
}

data "aws_iam_policy_document" "alerts" {
  count = length(aws_sns_topic.alerts)
  statement {
    sid       = "Rollbacks"
    actions   = ["sns:Publish"]
    resources = [aws_sns_topic.alerts[0].arn]
    principals {
      type        = "Service"
      identifiers = ["events.amazonaws.com"]
    }
    condition {
      test     = "ArnEquals"
      variable = "aws:SourceArn"
      values   = [aws_cloudwatch_event_rule.rollback[0].arn]
    }
  }
  statement {
    sid       = "Alarms"
    actions   = ["sns:Publish"]
    resources = [aws_sns_topic.alerts[0].arn]
    principals {
      type        = "Service"
      identifiers = ["cloudwatch.amazonaws.com"]
    }
    condition {
      test     = "ArnEquals"
      variable = "aws:SourceArn"
      values   = [aws_cloudwatch_metric_alarm.errors.arn, aws_cloudwatch_metric_alarm.slow.arn]
    }
  }
}

resource "aws_sns_topic_policy" "alerts" {
  count  = length(aws_sns_topic.alerts)
  arn    = aws_sns_topic.alerts[0].arn
  policy = data.aws_iam_policy_document.alerts[0].json
}
