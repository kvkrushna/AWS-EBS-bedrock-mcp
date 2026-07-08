# --------------------------------------------------------------------------
# AgentCore MCP Gateway + Lambda target, managed by Terraform via a
# null_resource wrapper (the bedrock-agentcore APIs are not yet in the AWS
# provider). Runs the create/delete CLI calls on apply/destroy.
#
# Degrades gracefully: if the CLI lacks 'bedrock-agentcore-control' it logs and
# skips, so `terraform apply` never fails for that reason. Set create_gateway =
# false to disable entirely.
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
  }

  provisioner "local-exec" {
    interpreter = ["bash", "-c"]
    command     = <<-EOT
      set -euo pipefail
      if ! aws bedrock-agentcore-control create-gateway help >/dev/null 2>&1; then
        echo "SKIP: this AWS CLI has no 'bedrock-agentcore-control create-gateway'; create the gateway later with ./deploy.sh --action gateway (upgrade the AWS CLI first)"
        exit 0
      fi
      GW=$(aws bedrock-agentcore-control create-gateway \
        --profile ${var.aws_profile} --region ${var.aws_region} \
        --name ${local.name_prefix}-gateway \
        --role-arn ${aws_iam_role.gateway_invoke.arn} \
        --protocol-type MCP --authorizer-type ${var.gateway_auth_type} \
        --query 'gatewayId' --output text)
      mkdir -p ${path.module}/build
      echo "$GW" > ${path.module}/build/gateway-id.txt
      TOOLS=$(cat ${path.module}/../config/gateway-tools.json)
      aws bedrock-agentcore-control create-gateway-target \
        --profile ${var.aws_profile} --region ${var.aws_region} \
        --gateway-identifier "$GW" --name EbsTools \
        --target-configuration "{\"mcp\":{\"lambda\":{\"lambdaArn\":\"${aws_lambda_function.mcp.arn}\",\"toolSchema\":{\"inlinePayload\":$TOOLS}}}}"
      echo "Gateway $GW created with EbsTools target."
    EOT
  }

  provisioner "local-exec" {
    when        = destroy
    on_failure  = continue
    interpreter = ["bash", "-c"]
    command     = <<-EOT
      if [ -f ${self.triggers.id_file} ]; then
        aws bedrock-agentcore-control delete-gateway \
          --profile ${self.triggers.profile} --region ${self.triggers.region} \
          --gateway-identifier "$(cat ${self.triggers.id_file})" || true
      fi
    EOT
  }
}