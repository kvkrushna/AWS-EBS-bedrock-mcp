# --------------------------------------------------------------------------
# AgentCore MCP Gateway + Lambda target (Python provisioner — Windows-safe).
# --------------------------------------------------------------------------

resource "null_resource" "gateway" {
  count = var.create_gateway ? 1 : 0

  triggers = {
    lambda_arn = aws_lambda_function.mcp.arn
    role_arn   = aws_iam_role.gateway_invoke.arn
    tools_hash = filemd5("${path.module}/../config/gateway-tools.json")
    gw_name    = "${local.name_prefix}-gateway"
    tgt_name   = "EbsTools"
    auth_type  = var.gateway_auth_type
    region     = var.aws_region
    profile    = var.aws_profile
    id_file    = "${path.module}/build/gateway-id.txt"
    script     = filemd5("${path.module}/../scripts/agentcore_ops.py")
  }

  provisioner "local-exec" {
    command = join(" ", [
      "python",
      "${path.module}/../scripts/agentcore_ops.py",
      "create-gateway",
      "--gateway-name", "${local.name_prefix}-gateway",
      "--role-arn", aws_iam_role.gateway_invoke.arn,
      "--lambda-arn", aws_lambda_function.mcp.arn,
      "--tools-file", "${path.module}/../config/gateway-tools.json",
      "--id-file", "${path.module}/build/gateway-id.txt",
      "--target-name", "EbsTools",
      "--authorizer-type", var.gateway_auth_type,
      "--region", var.aws_region,
      "--profile", var.aws_profile,
    ])
  }

  provisioner "local-exec" {
    when       = destroy
    on_failure = continue
    command = join(" ", [
      "python",
      "${path.module}/../scripts/agentcore_ops.py",
      "delete-gateway",
      "--id-file", self.triggers.id_file,
      "--region", self.triggers.region,
      "--profile", self.triggers.profile,
    ])
  }
}
