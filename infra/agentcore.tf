# --------------------------------------------------------------------------
# Amazon Bedrock AgentCore Gateway integration.
#
# The Gateway itself is created outside Terraform (bedrock-agentcore APIs are
# not yet in the AWS provider) — see agent/agent-instructions.md for the CLI
# steps. Terraform provisions the IAM role the Gateway assumes to invoke the
# tool Lambda, plus a resource-based permission as a belt-and-braces grant.
#
# When you create the Gateway target, pass `gateway_invocation_role_arn`
# (output) as the target's invocation role and `mcp_lambda_arn` as the target.
# --------------------------------------------------------------------------

data "aws_iam_policy_document" "gateway_assume" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["bedrock-agentcore.amazonaws.com"]
    }
    # Scope to this account to prevent confused-deputy.
    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [data.aws_caller_identity.current.account_id]
    }
  }
}

resource "aws_iam_role" "gateway_invoke" {
  name               = "${local.name_prefix}-gateway-invoke-role"
  assume_role_policy = data.aws_iam_policy_document.gateway_assume.json
}

data "aws_iam_policy_document" "gateway_invoke" {
  statement {
    sid       = "InvokeToolLambda"
    actions   = ["lambda:InvokeFunction"]
    resources = [aws_lambda_function.mcp.arn]
  }
}

resource "aws_iam_role_policy" "gateway_invoke" {
  name   = "${local.name_prefix}-gateway-invoke"
  role   = aws_iam_role.gateway_invoke.id
  policy = data.aws_iam_policy_document.gateway_invoke.json
}

# Resource-based grant so the AgentCore service can invoke the tool Lambda.
resource "aws_lambda_permission" "agentcore" {
  statement_id   = "AllowAgentCoreGatewayInvoke"
  action         = "lambda:InvokeFunction"
  function_name  = aws_lambda_function.mcp.function_name
  principal      = "bedrock-agentcore.amazonaws.com"
  source_account = data.aws_caller_identity.current.account_id
}

resource "aws_lambda_permission" "bedrock_agent" {
  statement_id  = "AllowBedrockAgentInvoke"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.mcp.function_name
  principal     = "bedrock.amazonaws.com"
  source_arn    = "arn:aws:bedrock:${var.aws_region}:${data.aws_caller_identity.current.account_id}:agent/*"
}