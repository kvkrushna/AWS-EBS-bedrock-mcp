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

output "agent_role_arn" {
  description = "IAM role for the Bedrock agent (used by deploy.sh agent)"
  value       = aws_iam_role.agent.arn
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
