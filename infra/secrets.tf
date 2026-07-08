# --------------------------------------------------------------------------
# EBS credentials secret. Terraform creates the empty container; you populate
# the value out-of-band so credentials never live in state as plaintext vars:
#
#   aws secretsmanager put-secret-value \
#     --secret-id <ebs_secret_name> \
#     --secret-string '{"username":"EBS_SVC","password":"..."}'
# --------------------------------------------------------------------------

resource "aws_secretsmanager_secret" "ebs" {
  name        = var.ebs_secret_name
  description = "Oracle EBS service-account credentials for the MCP server"
  kms_key_id  = aws_kms_key.main.arn
}

# Seed an empty placeholder version so the secret is resolvable pre-population.
# Subsequent manual updates are ignored by Terraform.
resource "aws_secretsmanager_secret_version" "ebs_placeholder" {
  secret_id     = aws_secretsmanager_secret.ebs.id
  secret_string = jsonencode({ username = "ebs-mock-user", password = "ebs-mock-password-dev" })

  lifecycle {
    ignore_changes = [secret_string]
  }
}