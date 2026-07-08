output "mcp_endpoint" {
  description = "MCP server URL — register this as an MCP target in AgentCore Gateway"
  value       = "${aws_apigatewayv2_stage.default.invoke_url}/mcp"
}

output "lambda_function_name" {
  description = "Name of the MCP server Lambda"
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
