# --------------------------------------------------------------------------
# IAM role assumed by the Bedrock Agent (created by `deploy.sh agent`).
# Grants the agent permission to invoke the foundation model and apply the
# guardrail. The agent itself is created out-of-band because the classic
# bedrock-agent API + AgentCore Gateway wiring is not yet in the AWS provider.
# --------------------------------------------------------------------------

data "aws_iam_policy_document" "agent_assume" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["bedrock.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [data.aws_caller_identity.current.account_id]
    }
  }
}

data "aws_iam_policy_document" "agent" {
  # Cross-region inference (e.g. apac.amazon.nova-pro-v1:0) requires access to the
  # profile plus foundation models in every destination region listed in the profile.
  statement {
    sid = "InvokeModel"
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
    sid       = "InvokeToolLambda"
    actions   = ["lambda:InvokeFunction"]
    resources = [aws_lambda_function.mcp.arn]
  }
}

resource "aws_iam_role" "agent" {
  name               = "${local.name_prefix}-agent-role"
  assume_role_policy = data.aws_iam_policy_document.agent_assume.json
}

resource "aws_iam_role_policy" "agent" {
  name   = "${local.name_prefix}-agent"
  role   = aws_iam_role.agent.id
  policy = data.aws_iam_policy_document.agent.json
}