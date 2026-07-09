# --------------------------------------------------------------------------
# Bedrock Guardrail (SCOPE.md §6) — prompt-injection filtering + PII masking.
# Attach `guardrail_id` / `guardrail_version` to gateway policies for the harness.
# --------------------------------------------------------------------------

resource "aws_bedrock_guardrail" "main" {
  name                      = "${local.name_prefix}-guardrail"
  description               = "EBS assistant guardrail: prompt-injection + PII masking"
  blocked_input_messaging   = "This request can't be processed."
  blocked_outputs_messaging = "The response was withheld by content policy."

  # Prompt-attack / harmful-content filtering.
  content_policy_config {
    filters_config {
      type            = "PROMPT_ATTACK"
      input_strength  = "HIGH"
      output_strength = "NONE"
    }
    filters_config {
      type            = "MISCONDUCT"
      input_strength  = "MEDIUM"
      output_strength = "MEDIUM"
    }
  }

  # PII masking in model responses (anonymize sensitive entities).
  sensitive_information_policy_config {
    pii_entities_config {
      type   = "EMAIL"
      action = "ANONYMIZE"
    }
    pii_entities_config {
      type   = "PHONE"
      action = "ANONYMIZE"
    }
    pii_entities_config {
      type   = "US_SOCIAL_SECURITY_NUMBER"
      action = "BLOCK"
    }
    pii_entities_config {
      type   = "CREDIT_DEBIT_CARD_NUMBER"
      action = "BLOCK"
    }
  }
}

resource "aws_bedrock_guardrail_version" "main" {
  guardrail_arn = aws_bedrock_guardrail.main.guardrail_arn
  description   = "v1"
}