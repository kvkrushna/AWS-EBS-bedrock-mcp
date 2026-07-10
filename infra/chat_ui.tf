# --------------------------------------------------------------------------
# Public cloud dev: React UI (S3 + CloudFront) + Chat API (Lambda + HTTP API).
# Local dev: npm run dev:chat in lambdas/ and npm run dev in agent-ui/.
# API key (x-api-key) limits unauthenticated use of the public API URL.
# --------------------------------------------------------------------------

resource "random_password" "chat_api_key" {
  count = local.cloud_ui_enabled ? 1 : 0

  length  = 32
  special = false
}

# --- Chat API Lambda -------------------------------------------------------

data "archive_file" "chat_api" {
  count = local.cloud_ui_enabled ? 1 : 0

  type        = "zip"
  source_dir  = "${path.module}/../lambdas/dist/chat"
  output_path = "${path.module}/build/chat-api.zip"
}

resource "aws_cloudwatch_log_group" "chat_api" {
  count = local.cloud_ui_enabled ? 1 : 0

  name              = "/aws/lambda/${local.name_prefix}-chat-api"
  retention_in_days = var.log_retention_days
  kms_key_id        = aws_kms_key.main.arn
}

resource "aws_iam_role" "chat_api" {
  count = local.cloud_ui_enabled ? 1 : 0

  name               = "${local.name_prefix}-chat-api-role"
  assume_role_policy = data.aws_iam_policy_document.lambda_assume.json
}

resource "aws_iam_role_policy_attachment" "chat_api_basic" {
  count = local.cloud_ui_enabled ? 1 : 0

  role       = aws_iam_role.chat_api[0].name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaBasicExecutionRole"
}

data "aws_iam_policy_document" "chat_api_inline" {
  count = local.cloud_ui_enabled ? 1 : 0

  statement {
    sid = "InvokeAgenticCore"
    actions = [
      "bedrock-agentcore:InvokeHarness",
      "bedrock-agentcore:InvokeAgentRuntime",
    ]
    resources = [local.harness_arn]
  }
}

resource "aws_iam_role_policy" "chat_api" {
  count = local.cloud_ui_enabled ? 1 : 0

  name   = "${local.name_prefix}-chat-api-inline"
  role   = aws_iam_role.chat_api[0].id
  policy = data.aws_iam_policy_document.chat_api_inline[0].json
}

resource "aws_lambda_function" "chat_api" {
  count = local.cloud_ui_enabled ? 1 : 0

  function_name = "${local.name_prefix}-chat-api"
  role          = aws_iam_role.chat_api[0].arn
  runtime       = "nodejs20.x"
  handler       = "index.handler"
  memory_size   = 512
  timeout       = 120

  filename         = data.archive_file.chat_api[0].output_path
  source_code_hash = data.archive_file.chat_api[0].output_base64sha256

  environment {
    variables = {
      HARNESS_ARN  = local.harness_arn
      CORS_ORIGINS = "https://${aws_cloudfront_distribution.ui[0].domain_name}"
      CHAT_API_KEY = random_password.chat_api_key[0].result
    }
  }

  depends_on = [aws_cloudwatch_log_group.chat_api]
}

# --- HTTP API (public URL, no custom domain) --------------------------------

resource "aws_apigatewayv2_api" "chat" {
  count = local.cloud_ui_enabled ? 1 : 0

  name          = "${local.name_prefix}-chat-api"
  protocol_type = "HTTP"
  cors_configuration {
    allow_origins = ["https://${aws_cloudfront_distribution.ui[0].domain_name}"]
    allow_methods = ["GET", "POST", "OPTIONS"]
    allow_headers = ["content-type", "x-api-key"]
  }
}

resource "aws_apigatewayv2_integration" "chat" {
  count = local.cloud_ui_enabled ? 1 : 0

  api_id                 = aws_apigatewayv2_api.chat[0].id
  integration_type       = "AWS_PROXY"
  integration_uri        = aws_lambda_function.chat_api[0].invoke_arn
  payload_format_version = "2.0"
}

resource "aws_apigatewayv2_route" "health" {
  count = local.cloud_ui_enabled ? 1 : 0

  api_id    = aws_apigatewayv2_api.chat[0].id
  route_key = "GET /api/health"
  target    = "integrations/${aws_apigatewayv2_integration.chat[0].id}"
}

resource "aws_apigatewayv2_route" "chat" {
  count = local.cloud_ui_enabled ? 1 : 0

  api_id    = aws_apigatewayv2_api.chat[0].id
  route_key = "POST /api/chat"
  target    = "integrations/${aws_apigatewayv2_integration.chat[0].id}"
}

resource "aws_apigatewayv2_route" "options" {
  count = local.cloud_ui_enabled ? 1 : 0

  api_id    = aws_apigatewayv2_api.chat[0].id
  route_key = "OPTIONS /api/{proxy+}"
  target    = "integrations/${aws_apigatewayv2_integration.chat[0].id}"
}

resource "aws_apigatewayv2_stage" "chat" {
  count = local.cloud_ui_enabled ? 1 : 0

  api_id      = aws_apigatewayv2_api.chat[0].id
  name        = "$default"
  auto_deploy = true
}

resource "aws_lambda_permission" "chat_api" {
  count = local.cloud_ui_enabled ? 1 : 0

  statement_id  = "AllowAPIGatewayInvoke"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.chat_api[0].function_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_apigatewayv2_api.chat[0].execution_arn}/*/*"
}

# --- UI hosting (S3 + CloudFront) -------------------------------------------

resource "aws_s3_bucket" "ui" {
  count = local.cloud_ui_enabled ? 1 : 0

  bucket = "${local.name_prefix}-ui-${data.aws_caller_identity.current.account_id}"
}

resource "aws_s3_bucket_public_access_block" "ui" {
  count = local.cloud_ui_enabled ? 1 : 0

  bucket = aws_s3_bucket.ui[0].id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_cloudfront_origin_access_control" "ui" {
  count = local.cloud_ui_enabled ? 1 : 0

  name                              = "${local.name_prefix}-ui-oac"
  origin_access_control_origin_type = "s3"
  signing_behavior                  = "always"
  signing_protocol                  = "sigv4"
}

resource "aws_cloudfront_distribution" "ui" {
  count = local.cloud_ui_enabled ? 1 : 0

  enabled             = true
  default_root_object = "index.html"
  comment             = "${local.name_prefix} React chat UI (cloud dev)"

  origin {
    domain_name              = aws_s3_bucket.ui[0].bucket_regional_domain_name
    origin_id                = "s3-ui"
    origin_access_control_id = aws_cloudfront_origin_access_control.ui[0].id
  }

  default_cache_behavior {
    allowed_methods        = ["GET", "HEAD", "OPTIONS"]
    cached_methods         = ["GET", "HEAD"]
    target_origin_id       = "s3-ui"
    viewer_protocol_policy = "redirect-to-https"
    compress               = true

    forwarded_values {
      query_string = false
      cookies { forward = "none" }
    }
  }

  custom_error_response {
    error_code         = 403
    response_code      = 200
    response_page_path = "/index.html"
  }

  custom_error_response {
    error_code         = 404
    response_code      = 200
    response_page_path = "/index.html"
  }

  restrictions {
    geo_restriction {
      restriction_type = "none"
    }
  }

  viewer_certificate {
    cloudfront_default_certificate = true
  }
}

data "aws_iam_policy_document" "ui_bucket" {
  count = local.cloud_ui_enabled ? 1 : 0

  statement {
    sid    = "CloudFrontRead"
    effect = "Allow"
    principals {
      type        = "Service"
      identifiers = ["cloudfront.amazonaws.com"]
    }
    actions   = ["s3:GetObject"]
    resources = ["${aws_s3_bucket.ui[0].arn}/*"]
    condition {
      test     = "StringEquals"
      variable = "AWS:SourceArn"
      values   = [aws_cloudfront_distribution.ui[0].arn]
    }
  }
}

resource "aws_s3_bucket_policy" "ui" {
  count = local.cloud_ui_enabled ? 1 : 0

  bucket = aws_s3_bucket.ui[0].id
  policy = data.aws_iam_policy_document.ui_bucket[0].json
}
