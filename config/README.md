# config/

Everything you must fill in to connect to **your** AWS environment lives here.
None of these files contain secrets — real credentials go into AWS Secrets Manager
after `terraform apply` (see root README step 4).

| File | Purpose |
|------|---------|
| `aws.config.example.json` | Template — copy to `aws.config.json` and edit |
| `aws.config.json` | Your AWS account id / region / CLI profile (used by helper scripts) |
| `dev.tfvars` | Terraform variable values for the **dev** environment |
| `ebs.config.example.json` | Reference values for the EBS endpoint (non-secret) |
| `harness-prompt.txt` | System prompt for the AgentCore Harness |

## What to fill in

1. **`aws.config.json`** — `aws_profile`, `aws_region`, `account_id`.
   Terraform reads region/profile from `dev.tfvars`; this JSON is for CLI scripts.
2. **`dev.tfvars`** — the values Terraform provisions with. At minimum set
   `aws_profile`, `aws_region`, `ebs_base_url`, and confirm the CIDRs don't clash
   with your existing VPCs / the EBS network.

## Never commit real secrets

EBS credentials are stored in **Secrets Manager**, not in these files. The Terraform
creates the empty secret; you populate it with `aws secretsmanager put-secret-value`.