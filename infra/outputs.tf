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

output "nat_allowlist_ip" {
  description = "NAT gateway public IP — give this to the EBS/ISG firewall team to allow-list"
  value       = aws_eip.nat.public_ip
}

output "vpc_id" {
  value = aws_vpc.main.id
}

output "private_subnet_ids" {
  value = aws_subnet.private[*].id
}
