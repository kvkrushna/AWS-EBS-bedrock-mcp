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
# The AgentCore Harness attaches to the Gateway as an `agentcore_gateway` tool.
# Harness creation is out-of-band via deploy.sh / scripts/agentcore_ops.py.
# --------------------------------------------------------------------------

moved {
  from = aws_iam_role.agent
  to   = aws_iam_role.harness
}

moved {
  from = aws_iam_role_policy.agent
  to   = aws_iam_role_policy.harness
}

data "aws_iam_policy_document" "harness_assume" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["bedrock-agentcore.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [data.aws_caller_identity.current.account_id]
    }
    condition {
      test     = "ArnLike"
      variable = "aws:SourceArn"
      values   = ["arn:aws:bedrock-agentcore:${var.aws_region}:${data.aws_caller_identity.current.account_id}:*"]
    }
  }
}

data "aws_iam_policy_document" "harness" {
  statement {
    sid = "BedrockModelInvocation"
    actions = [
      "bedrock:InvokeModel",
      "bedrock:InvokeModelWithResponseStream",
      "bedrock:GetInferenceProfile",
      "bedrock:ListInferenceProfiles",
      "bedrock:UseInferenceProfile",
    ]
    resources = concat(
      [
        "arn:aws:bedrock:${var.aws_region}:${data.aws_caller_identity.current.account_id}:inference-profile/*",
      ],
      [
        for region in var.agent_inference_regions :
        "arn:aws:bedrock:${region}::foundation-model/*"
      ],
    )
  }

  statement {
    sid       = "ApplyGuardrail"
    actions   = ["bedrock:ApplyGuardrail"]
    resources = [aws_bedrock_guardrail.main.guardrail_arn]
  }

  statement {
    sid       = "InvokeGateway"
    actions   = ["bedrock-agentcore:InvokeGateway"]
    resources = ["arn:aws:bedrock-agentcore:${var.aws_region}:${data.aws_caller_identity.current.account_id}:gateway/*"]
  }

  statement {
    sid = "HarnessRuntimeObservability"
    actions = [
      "logs:CreateLogGroup",
      "logs:CreateLogStream",
      "logs:PutLogEvents",
      "logs:DescribeLogGroups",
      "logs:DescribeLogStreams",
      "xray:PutTraceSegments",
      "xray:PutTelemetryRecords",
      "xray:GetSamplingRules",
      "xray:GetSamplingTargets",
    ]
    resources = ["*"]
  }

  statement {
    sid     = "HarnessWorkloadIdentity"
    actions = ["bedrock-agentcore:GetWorkloadAccessToken", "bedrock-agentcore:GetWorkloadAccessTokenForJWT"]
    resources = [
      "arn:aws:bedrock-agentcore:${var.aws_region}:${data.aws_caller_identity.current.account_id}:workload-identity-directory/default",
    ]
  }

  # Harness auto-provisions AgentCore Memory for session context.
  statement {
    sid = "AgentCoreMemory"
    actions = [
      "bedrock-agentcore:CreateEvent",
      "bedrock-agentcore:DeleteEvent",
      "bedrock-agentcore:GetEvent",
      "bedrock-agentcore:ListEvents",
      "bedrock-agentcore:RetrieveMemoryRecords",
    ]
    resources = [
      "arn:aws:bedrock-agentcore:${var.aws_region}:${data.aws_caller_identity.current.account_id}:memory/*",
    ]
  }
}

resource "aws_iam_role" "harness" {
  name               = "${local.name_prefix}-harness-role"
  assume_role_policy = data.aws_iam_policy_document.harness_assume.json
}

resource "aws_iam_role_policy" "harness" {
  name   = "${local.name_prefix}-harness"
  role   = aws_iam_role.harness.id
  policy = data.aws_iam_policy_document.harness.json
}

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
