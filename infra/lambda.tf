# --------------------------------------------------------------------------
# MCP server Lambda. Bundle is built by `cd lambdas && npm run build`, which
# emits lambdas/dist/index.js. Terraform zips that directory on apply.
# --------------------------------------------------------------------------

data "archive_file" "mcp" {
  type        = "zip"
  source_dir  = "${path.module}/../lambdas/dist"
  output_path = "${path.module}/build/mcp-server.zip"
}

resource "aws_cloudwatch_log_group" "mcp" {
  name              = "/aws/lambda/${local.name_prefix}-mcp-server"
  retention_in_days = var.log_retention_days
  kms_key_id        = aws_kms_key.main.arn
}

resource "aws_lambda_function" "mcp" {
  function_name = "${local.name_prefix}-mcp-server"
  role          = aws_iam_role.lambda.arn
  runtime       = "nodejs20.x"
  handler       = "index.handler"
  memory_size   = var.lambda_memory_mb
  timeout       = var.lambda_timeout_s

  filename         = data.archive_file.mcp.output_path
  source_code_hash = data.archive_file.mcp.output_base64sha256

  dynamic "vpc_config" {
    for_each = var.enable_vpc ? [1] : []
    content {
      subnet_ids         = aws_subnet.private[*].id
      security_group_ids = [aws_security_group.lambda[0].id]
    }
  }

  tracing_config {
    mode = "Active"
  }

  environment {
    variables = {
      EBS_BASE_URL     = var.ebs_base_url
      EBS_REST_CONTEXT = var.ebs_rest_context
      EBS_SECRET_ARN   = aws_secretsmanager_secret.ebs.arn
      EBS_MOCK         = var.ebs_mock ? "true" : "false"
      MCP_SERVER_NAME  = "${local.name_prefix}-ebs-tools"
      LOG_LEVEL        = "info"
      MASK_PII         = "true"
    }
  }

  depends_on = [
    aws_iam_role_policy_attachment.lambda_basic,
    aws_iam_role_policy_attachment.lambda_vpc,
    aws_cloudwatch_log_group.mcp,
  ]
}
