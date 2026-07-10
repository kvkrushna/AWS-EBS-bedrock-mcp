# Delete Steps — Complete AWS Cleanup

Step-by-step guide to remove **all** project resources from your AWS account.

```
Order matters: Harness → (optional Classic agent) → empty S3 UI → Terraform destroy → verify
```

> **Warning:** This permanently deletes Lambdas, CloudFront, API Gateway, Guardrails, secrets, IAM roles, and AgentCore resources. Back up anything you need before proceeding.

---

## What gets removed

| Layer | Resources |
|-------|-----------|
| **Cloud UI** | S3 UI bucket, CloudFront distribution, API Gateway, Chat Lambda |
| **Agentic Core** | Harness (manual step), MCP Gateway (via Terraform destroy) |
| **Tools** | EBS tool Lambda, VPC/NAT (if `enable_vpc = true`) |
| **Security** | Bedrock Guardrail, KMS key, Secrets Manager secret |
| **Ops** | CloudWatch logs/alarms/dashboard, SNS topic, budget, CloudTrail + S3 |

---

## 1. Prerequisites

Same tools as deploy:

- AWS CLI configured (`aws configure`)
- Terraform >= 1.5
- Python >= 3.10

Confirm region and profile match your deployment (`config/dev.tfvars`):

```powershell
# Default for this project
$Profile = "default"
$Region  = "ap-south-1"
```

---

## 2. Stop local dev (optional)

If running locally, stop the dev servers:

```powershell
Get-NetTCPConnection -LocalPort 8001,5173 -State Listen -ErrorAction SilentlyContinue |
  ForEach-Object { Stop-Process -Id $_.OwningProcess -Force -ErrorAction SilentlyContinue }
```

---

## 3. Delete Agentic Core Harness

The harness is **not** managed by Terraform — delete it first.

```powershell
cd D:\projects\AWS-EBS-bedrock-mcp

python scripts\agentcore_ops.py delete-harness `
  --id-file infra\build\harness-id.txt `
  --region ap-south-1 `
  --profile default
```

If `harness-id.txt` is missing, find the harness in the AWS console (**Bedrock → AgentCore → Harnesses**) and delete it manually, or pass the ID:

```powershell
# List harnesses (if id file is missing)
aws bedrock-agentcore-control list-harnesses --region ap-south-1 --profile default
```

---

## 4. Delete Classic Bedrock Agent (optional)

Only if you previously deployed the old Classic agent (`ebs-mcp-agent-dev`):

```powershell
python scripts\agentcore_ops.py delete-classic-agent `
  --agent-name ebs-mcp-agent-dev `
  --region ap-south-1 `
  --profile default
```

---

## 5. Empty the UI S3 bucket (if cloud UI was deployed)

Terraform cannot delete a non-empty S3 bucket unless `force_destroy` is set. Empty it first:

```powershell
cd infra

# Get bucket name from Terraform state
$Bucket = terraform output -raw ui_bucket_name 2>$null

if ($Bucket) {
  Write-Host "Emptying s3://$Bucket ..."
  aws s3 rm "s3://$Bucket" --recursive --profile default --region ap-south-1
} else {
  Write-Host "No cloud UI bucket in state — skip this step."
}
```

---

## 6. Terraform destroy (removes everything else)

This deletes Gateway (via destroy provisioner), Lambdas, CloudFront, API Gateway, IAM, Guardrails, secrets, KMS, monitoring, and CloudTrail.

```powershell
cd D:\projects\AWS-EBS-bedrock-mcp\infra

terraform destroy "-var-file=../config/dev.tfvars" -auto-approve
```

**Linux / Git Bash alternative:**

```bash
cd infra
terraform destroy -var-file=../config/dev.tfvars -auto-approve
```

Or via deploy script (if bash is available):

```bash
./deploy.sh --env dev --action destroy --auto-approve
```

> CloudFront deletion can take **15–20 minutes**. Wait for Terraform to finish.

### If destroy fails

| Error | Fix |
|-------|-----|
| S3 bucket not empty | Re-run step 5, then `terraform destroy` again |
| CloudFront still deploying | Wait a few minutes and retry |
| Gateway delete skipped | Manually delete in console or run `delete-gateway` (step 7) |
| KMS key pending deletion | Wait 7–30 days (scheduled deletion) or cancel in IAM → KMS console |

---

## 7. Manual cleanup (if Terraform left orphans)

Run these only if something remains after `terraform destroy`.

### Delete MCP Gateway manually

Gateway targets must be deleted **before** the gateway (Terraform destroy may skip otherwise).

```powershell
$GatewayId = "ebs-mcp-dev-gateway-XXXXXXXX"   # from infra\build\gateway-id.txt or list-gateways

# 1. List and delete each target
aws bedrock-agentcore-control list-gateway-targets `
  --gateway-identifier $GatewayId --region ap-south-1 --profile default

aws bedrock-agentcore-control delete-gateway-target `
  --gateway-identifier $GatewayId --target-id <TARGET_ID> `
  --region ap-south-1 --profile default

# 2. Wait ~15s, then delete gateway
aws bedrock-agentcore-control delete-gateway `
  --gateway-identifier $GatewayId --region ap-south-1 --profile default
```

Or via script (only works if `gateway-id.txt` still exists):

```powershell
python scripts\agentcore_ops.py delete-gateway `
  --id-file infra\build\gateway-id.txt `
  --region ap-south-1 `
  --profile default
```

### Delete leftover Lambdas

```powershell
aws lambda delete-function --function-name ebs-mcp-dev-mcp-server --region ap-south-1 --profile default
aws lambda delete-function --function-name ebs-mcp-dev-chat-api --region ap-south-1 --profile default
```

### Delete leftover log groups

```powershell
# Lambda log groups
aws logs delete-log-group --log-group-name /aws/lambda/ebs-mcp-dev-mcp-server --region ap-south-1 --profile default
aws logs delete-log-group --log-group-name /aws/lambda/ebs-mcp-dev-chat-api --region ap-south-1 --profile default

# AgentCore harness runtime log group (often left after harness delete)
aws logs describe-log-groups --region ap-south-1 --profile default `
  --query "logGroups[?contains(logGroupName,'harness_ebs_mcp')].logGroupName" --output text |
  ForEach-Object { aws logs delete-log-group --log-group-name $_ --region ap-south-1 --profile default }
```

### Delete leftover secret

Secrets may enter a **scheduled deletion** window instead of being removed immediately:

```powershell
aws secretsmanager delete-secret `
  --secret-id ebs-mcp/dev/ebs-credentials `
  --force-delete-without-recovery `
  --region ap-south-1 --profile default
```

### KMS key (pending deletion)

Terraform schedules KMS key deletion with a **7–30 day** waiting period. The key is disabled but still visible until the deletion date.

```powershell
# Check status
aws kms describe-key --key-id alias/ebs-mcp-dev --region ap-south-1 --profile default `
  --query "KeyMetadata.{State:KeyState,DeletionDate:DeletionDate,Description:Description}"
```

No action needed for account closure — AWS deletes it automatically on the scheduled date. To view: **KMS console → Customer managed keys → Filter "ebs-mcp"**.

---

## 8. Clean up local build files (optional)

Remove local IDs so a future deploy starts fresh:

```powershell
cd D:\projects\AWS-EBS-bedrock-mcp

Remove-Item infra\build\harness-id.txt -ErrorAction SilentlyContinue
Remove-Item infra\build\harness-arn.txt -ErrorAction SilentlyContinue
Remove-Item infra\build\gateway-id.txt -ErrorAction SilentlyContinue
Remove-Item infra\build\gateway-arn.txt -ErrorAction SilentlyContinue
Remove-Item infra\terraform.tfstate -ErrorAction SilentlyContinue
Remove-Item infra\terraform.tfstate.backup -ErrorAction SilentlyContinue
```

> Keep `terraform.tfstate` if you use remote state (S3 backend). Only delete local state if you deployed with local state.

---

## 9. Verify everything is gone

Check these in the AWS Console (`ap-south-1`):

| Service | What to check |
|---------|---------------|
| **Lambda** | No `ebs-mcp-dev-*` functions |
| **API Gateway** | No `ebs-mcp-dev-chat-api` |
| **CloudFront** | No distribution for this project |
| **S3** | No `ebs-mcp-dev-*` buckets |
| **Bedrock AgentCore** | No harness or gateway named `ebs-mcp-dev-*` / `ebs_mcp_harness_dev` |
| **Bedrock Guardrails** | No `ebs-mcp-dev-guardrail` |
| **Secrets Manager** | No `ebs-mcp/dev/ebs-credentials` |
| **IAM** | No roles named `ebs-mcp-dev-*` |
| **CloudWatch** | No dashboard `ebs-mcp-dev`, no alarms `ebs-mcp-dev-*` |

**CLI quick check:**

```powershell
# Tagged resources (most reliable)
aws resourcegroupstaggingapi get-resources --region ap-south-1 --profile default `
  --tag-filters Key=Project,Values=ebs-mcp --query "ResourceTagMappingList[].ResourceARN"

aws lambda list-functions --region ap-south-1 --profile default `
  --query "Functions[?starts_with(FunctionName, 'ebs-mcp-dev')].FunctionName"

aws s3 ls --profile default | findstr ebs-mcp-dev

aws logs describe-log-groups --region ap-south-1 --profile default `
  --query "logGroups[?contains(logGroupName,'ebs-mcp') || contains(logGroupName,'ebs_mcp')].logGroupName"
```

All should return empty (except KMS key in `PendingDeletion` — see section 7).

---

## 10. Account deactivation checklist

Before closing your AWS account, confirm:

| Check | Expected |
|-------|----------|
| Lambda `ebs-mcp-dev-*` | None |
| S3 `ebs-mcp-dev-*` | None |
| CloudFront / API Gateway | None |
| AgentCore gateways & harnesses | None |
| Guardrails `ebs-mcp-dev-*` | None |
| Secrets `ebs-mcp/dev/ebs-credentials` | None (force-deleted) |
| CloudWatch log groups (`ebs-mcp`, `harness_ebs_mcp`) | None |
| IAM roles `ebs-mcp-dev-*` | None |
| KMS key `ebs-mcp-dev` | `PendingDeletion` only (auto-removes in 7–30 days) |

**Only expected leftover:** KMS key in `PendingDeletion` state — disabled, no cost, auto-deleted on schedule.

---

## Quick reference (full teardown)

```powershell
# 1. Delete harness
python scripts\agentcore_ops.py delete-harness --id-file infra\build\harness-id.txt --region ap-south-1 --profile default

# 2. Empty UI bucket (if deployed)
$Bucket = terraform -chdir=infra output -raw ui_bucket_name 2>$null
if ($Bucket) { aws s3 rm "s3://$Bucket" --recursive --region ap-south-1 --profile default }

# 3. Destroy all Terraform resources
terraform -chdir=infra destroy "-var-file=../config/dev.tfvars" -auto-approve

# 4. Orphan cleanup (if verify finds leftovers)
aws secretsmanager delete-secret --secret-id ebs-mcp/dev/ebs-credentials --force-delete-without-recovery --region ap-south-1 --profile default
aws logs describe-log-groups --region ap-south-1 --profile default --query "logGroups[?contains(logGroupName,'ebs')].logGroupName" --output text

# 5. Verify (should be empty except KMS PendingDeletion)
aws resourcegroupstaggingapi get-resources --region ap-south-1 --tag-filters Key=Project,Values=ebs-mcp
```

---

## Related docs

- [deploy_steps.md](deploy_steps.md) — install & deploy guide
- [USAGE.md](USAGE.md) — operations reference
- [README.md](../README.md) — project overview
