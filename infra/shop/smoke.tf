data "archive_file" "smoke" {
  type        = "zip"
  source_file = "${path.module}/../../smoke/handler.py"
  output_path = "${path.module}/../../build/smoke.zip"
}

resource "aws_iam_role" "smoke" {
  name               = "${local.name}-smoke"
  assume_role_policy = data.aws_iam_policy_document.trust["lambda"].json
}

resource "aws_cloudwatch_log_group" "smoke" {
  name              = "/aws/lambda/${local.name}-smoke"
  retention_in_days = 7
}

resource "aws_iam_role_policy" "smoke" {
  name = "write-logs"
  role = aws_iam_role.smoke.id
  policy = jsonencode({ Version = "2012-10-17", Statement = [{
    Effect = "Allow", Action = ["logs:CreateLogStream", "logs:PutLogEvents"], Resource = "${aws_cloudwatch_log_group.smoke.arn}:*"
  }] })
}

resource "aws_lambda_function" "smoke" {
  function_name    = "${local.name}-smoke"
  role             = aws_iam_role.smoke.arn
  runtime          = "python3.13"
  architectures    = ["arm64"]
  handler          = "handler.handler"
  timeout          = 60
  filename         = data.archive_file.smoke.output_path
  source_code_hash = data.archive_file.smoke.output_base64sha256
  environment {
    variables = { URL = "http://${aws_lb.main.dns_name}", TOKEN = random_password.test_header.result }
  }
  depends_on = [aws_cloudwatch_log_group.smoke, aws_iam_role_policy.smoke]
}
