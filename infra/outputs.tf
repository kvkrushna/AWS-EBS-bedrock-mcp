output "mcp_lambda_arn" {
  description = "Tool Lambda ARN — register as the AgentCore Gateway target"
  value       = aws_lambda_function.mcp.arn
}

output "gateway_invocation_role_arn" {
  description = "IAM role the AgentCore Gateway assumes to invoke the tool Lambda"
  value       = aws_iam_role.gateway_invoke.arn
}

output "lambda_function_name" {
  description = "Name of the tool Lambda"
  value       = aws_lambda_function.mcp.function_name
}

output "ebs_secret_name" {
  description = "Secrets Manager secret to populate with EBS credentials"
  value       = aws_secretsmanager_secret.ebs.name
}

output "ebs_secret_arn" {
  value = aws_secretsmanager_secret.ebs.arn
}

output "nat_allowlist_ips" {
  description = "NAT gateway public IPs for EBS firewall allow-listing (empty when enable_vpc = false)"
  value       = aws_eip.nat[*].public_ip
}

output "enable_vpc" {
  description = "Whether the stack deployed VPC + NAT and runs the Lambda in private subnets"
  value       = var.enable_vpc
}

output "harness_execution_role_arn" {
  description = "IAM execution role for the AgentCore Harness (used by deploy.sh harness)"
  value       = aws_iam_role.harness.arn
}

# Deprecated alias — kept for scripts that still reference agent_role_arn.
output "agent_role_arn" {
  description = "Deprecated: use harness_execution_role_arn"
  value       = aws_iam_role.harness.arn
}

output "guardrail_id" {
  description = "Bedrock Guardrail id to attach to the agent"
  value       = aws_bedrock_guardrail.main.guardrail_id
}

output "guardrail_version" {
  value = aws_bedrock_guardrail_version.main.version
}

output "dashboard_name" {
  value = aws_cloudwatch_dashboard.main.dashboard_name
}

output "vpc_id" {
  value = var.enable_vpc ? aws_vpc.main[0].id : null
}

output "private_subnet_ids" {
  value = var.enable_vpc ? aws_subnet.private[*].id : []
}

output "cloudfront_ui_url" {
  description = "Public HTTPS URL for the React chat UI (CloudFront, no custom domain)"
  value       = local.cloud_ui_enabled ? "https://${aws_cloudfront_distribution.ui[0].domain_name}" : null
}

output "chat_api_url" {
  description = "Public HTTPS URL for the Node.js chat API (API Gateway)"
  value       = local.cloud_ui_enabled ? aws_apigatewayv2_api.chat[0].api_endpoint : null
}

output "ui_bucket_name" {
  description = "S3 bucket for the React agent UI static files (upload agent-ui/dist here)"
  value       = local.cloud_ui_enabled ? aws_s3_bucket.ui[0].id : null
}

output "cloudfront_distribution_id" {
  description = "CloudFront distribution id (for cache invalidation after UI upload)"
  value       = local.cloud_ui_enabled ? aws_cloudfront_distribution.ui[0].id : null
}

output "chat_api_key" {
  description = "API key for cloud chat API (sent as x-api-key header; embedded in UI build)"
  value       = local.cloud_ui_enabled ? random_password.chat_api_key[0].result : null
  sensitive   = true
}
