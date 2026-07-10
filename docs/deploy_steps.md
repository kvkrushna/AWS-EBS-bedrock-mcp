# Deploy & Install Steps

Simple guide to set up the Oracle EBS Assistant — local dev or public cloud URL.

```
React Chat UI → Node.js API → Agentic Core (Guardrails) → MCP Gateway → Lambda → Oracle EBS
```

Deploys go to **whatever AWS account and region your CLI profile points to** (`config/dev.tfvars`).
Resource names are derived from `project` + `environment` (default: `ebs-mcp-dev-*`).

> **Important:** Do **not** copy `infra/terraform.tfstate` or `infra/build/` from another machine or
> account. Those files are account-specific and are recreated during deploy.

---

## 1. Prerequisites

Install these once:

| Tool | Version |
|------|---------|
| Node.js | 20+ |
| Python | 3.10+ |
| Terraform | 1.5+ |
| AWS CLI | 2.19+ (`aws configure`) |

Also enable **Bedrock model access** in your AWS region (default: `ap-south-1`).

---

## 2. Clone & configure (new AWS account)

```powershell
git clone <your-repo-url>
cd AWS-EBS-bedrock-mcp

# AWS CLI credentials for the target account
aws configure --profile default

# Copy account-specific config (not committed to git)
copy config\aws.config.example.json config\aws.config.json
notepad config\aws.config.json   # aws_profile, aws_region, account_id
notepad config\dev.tfvars        # aws_profile, aws_region, Owner email
```

### `config/dev.tfvars` — minimum for first test

| Setting | First test | With real EBS (later) |
|---------|------------|------------------------|
| `ebs_mock` | `true` | `false` |
| `enable_vpc` | `false` | `true` |
| `enable_cloud_ui` | `true` (for public URL) | `true` |
| `ebs_base_url` | mock placeholder | real ISG host from EBS team |

### New-account checklist

```
[ ] aws configure (credentials for target account)
[ ] config/aws.config.json — profile, region, account_id
[ ] config/dev.tfvars — profile, region, owner email
[ ] Bedrock model access enabled in console
[ ] Do NOT copy infra/build/ or *.tfstate from another machine
```

---

## 3. First-time AWS backend deploy

### Step A — Tool Lambda (`lambdas/`)

```powershell
cd lambdas
npm install
npm run build
cd ..
```

### Step B — Infrastructure (`infra/`)

```powershell
cd infra
terraform init
terraform apply "-var-file=../config/dev.tfvars"
cd ..
```

Creates Lambda, Gateway, Guardrails, KMS, Secrets Manager, and related backend resources.
Gateway ID is saved to `infra/build/gateway-id.txt`.

> **Cloud UI:** When `enable_cloud_ui = true`, the first apply does **not** create
> CloudFront / API Gateway / chat Lambda yet. Those require `infra/build/harness-arn.txt`
> from Step C, then a second apply in Step D.

### Step C — Agentic Core Harness (required before UI)

The chat API and cloud UI need `infra/build/harness-arn.txt`.

**Option A — deploy.sh (Git Bash / WSL, recommended):**

```bash
./deploy.sh --env dev --action harness
```

**Option B — PowerShell:**

```powershell
cd infra
$role     = terraform output -raw harness_execution_role_arn
$gwId     = Get-Content build\gateway-id.txt
$guardId  = terraform output -raw guardrail_id
$guardVer = terraform output -raw guardrail_version
cd ..

python scripts\agentcore_ops.py create-harness `
  --harness-name ebs_mcp_harness_dev `
  --role-arn $role `
  --gateway-id-file infra\build\gateway-id.txt `
  --gateway-tool-name EbsTools `
  --model-id apac.anthropic.claude-3-haiku-20240307-v1:0 `
  --guardrail-id $guardId `
  --guardrail-version $guardVer `
  --prompt-file config\harness-prompt.txt `
  --id-file infra\build\harness-id.txt `
  --region ap-south-1 --profile default
```

Creates `infra/build/harness-arn.txt`.

### Step D — Apply cloud UI infra (if not created in Step B)

If `enable_cloud_ui = true` and harness was created after the first apply:

```powershell
cd infra
terraform apply "-var-file=../config/dev.tfvars"
cd ..
```

### Step E — Verify backend

```bash
./deploy.sh --env dev --action verify
./deploy.sh --env dev --action invoke
```

---

## 4. Run locally (dev on your machine)

Requires `infra/build/harness-arn.txt` from Step C.

```powershell
# Option A — one script
.\scripts\start-ui.ps1

# Option B — two terminals
# Terminal 1 — Chat API (http://127.0.0.1:8001)
cd lambdas
npm install
npm run dev:chat

# Terminal 2 — React UI (http://localhost:5173)
cd agent-ui
npm install
npm run dev
```

Open **http://localhost:5173**

Example prompts:

- *"What is the status of invoice INV-100?"*
- *"Look up supplier ACME"*
- *"Show purchase order 12345"*

---

## 5. Deploy public URL (cloud dev)

Requires harness from Step C and `enable_cloud_ui = true` in `dev.tfvars`.

```powershell
.\scripts\deploy-cloud-ui.ps1
```

This script:

1. Builds the chat API Lambda (`lambdas/dist/chat/`)
2. Updates the Chat API Lambda in AWS
3. Builds the React UI with API URL + API key baked in
4. Uploads to S3 and invalidates CloudFront

### Get URLs

```powershell
cd infra
terraform output cloudfront_ui_url
terraform output chat_api_url
terraform output -raw chat_api_key
```

Share the **CloudFront URL** (e.g. `https://dxxxx.cloudfront.net`). No custom domain required.

### Cloud dev security

| Control | How |
|---------|-----|
| API key | Embedded in UI build (`x-api-key` header) |
| CORS | API allows only the CloudFront origin |
| Budget alerts | Set `alarm_email` in `config/dev.tfvars` |

Retrieve API key: `terraform output -raw chat_api_key`

---

## 6. Redeploy after code changes

| What changed | Commands |
|--------------|----------|
| **Lambda tool code** (`lambdas/src/`) | `cd lambdas; npm run build` → `cd ..\infra; terraform apply "-var-file=../config/dev.tfvars"` |
| **Chat API** (`lambdas/src/chat/`) — cloud | `.\scripts\deploy-cloud-ui.ps1` |
| **Chat API** — local only | Restart: `cd lambdas; npm run dev:chat` |
| **React UI** (`agent-ui/src/`) — cloud | `.\scripts\deploy-cloud-ui.ps1` |
| **React UI** — local only | Restart: `cd agent-ui; npm run dev` |
| **Terraform / infra** | `cd infra; terraform apply "-var-file=../config/dev.tfvars"` |
| **Harness prompt** (`config/harness-prompt.txt`) | `./deploy.sh --action harness` |

### Safe cloud redeploy (after any code change)

```powershell
# 1. Rebuild tool Lambda if lambdas/ changed
cd lambdas; npm run build; cd ..

# 2. Apply infra if lambdas/ or infra/ changed
cd infra; terraform apply "-var-file=../config/dev.tfvars" -auto-approve; cd ..

# 3. Redeploy cloud UI + chat API if lambdas/src/chat/ or agent-ui/ changed
.\scripts\deploy-cloud-ui.ps1
```

---

## 7. New machine, same AWS account (team handoff)

If resources already exist in AWS and you only need to work from a new laptop:

1. Clone repo and run `aws configure` with access to the **same** account.
2. **Recommended:** use remote Terraform state (see `infra/backend.tf.example`).
3. If `infra/build/harness-arn.txt` is missing, recreate the harness:
   ```bash
   ./deploy.sh --env dev --action harness
   ```
4. Run `terraform apply` to sync; then `.\scripts\deploy-cloud-ui.ps1` for cloud UI updates.

Do **not** copy `infra/build/` or `*.tfstate` from a **different** AWS account.

---

## 8. When EBS/ISG credentials arrive (enable VPC + real EBS)

**Enable both together** — VPC is required for real EBS because the ISG firewall must allow-list the Lambda egress IP (NAT Elastic IP).

### Step 1 — Update `config/dev.tfvars`

```hcl
enable_vpc   = true
ebs_mock     = false
ebs_base_url = "https://your-ebs-host.example.com"   # from EBS team
```

### Step 2 — Apply infrastructure (creates VPC, NAT, private subnets)

```powershell
cd infra
terraform apply "-var-file=../config/dev.tfvars"
```

### Step 3 — Share NAT IPs with EBS firewall team

```powershell
terraform output nat_allowlist_ips
```

Give **all** listed IPs to the EBS/ISG team for allow-listing.

### Step 4 — Store EBS credentials in Secrets Manager

```powershell
# Interactive (recommended)
./deploy.sh --env dev --action secret

# Or manual
aws secretsmanager put-secret-value `
  --secret-id ebs-mcp/dev/ebs-credentials `
  --secret-string '{"username":"EBS_SVC_USER","password":"your-password"}' `
  --region ap-south-1 --profile default
```

### Step 5 — Verify Lambda → EBS path

```powershell
./deploy.sh --env dev --action verify
```

| Setting | Now (dev/mock) | With real EBS |
|---------|----------------|---------------|
| `enable_vpc` | `false` | `true` |
| `ebs_mock` | `true` | `false` |
| `ebs_base_url` | mock placeholder | real ISG host |
| NAT / firewall | not needed | allow-list `nat_allowlist_ips` |

---

## 9. Quick reference

| Goal | Command |
|------|---------|
| Full backend (first time) | `lambdas` build → `terraform apply` → `./deploy.sh --action harness` |
| Local UI | `.\scripts\start-ui.ps1` or `npm run dev:chat` in `lambdas/` + `npm run dev` in `agent-ui/` |
| Public UI deploy | `.\scripts\deploy-cloud-ui.ps1` |
| Public URL | `terraform output cloudfront_ui_url` |
| API URL | `terraform output chat_api_url` |
| EBS credentials | `./deploy.sh --action secret` |
| Tear down | `terraform destroy "-var-file=../config/dev.tfvars"` (see [delete_steps.md](delete_steps.md)) |

---

## 10. Common errors

| Error | Cause | Fix |
|-------|-------|-----|
| `HARNESS_ARN not set` / `harness-arn.txt missing` | Harness not created | `./deploy.sh --action harness` |
| Cloud UI resources not created | `enable_cloud_ui=true` but no harness ARN | Create harness, then `terraform apply` |
| `Unauthorized: invalid API key` | Stale UI build | Run `.\scripts\deploy-cloud-ui.ps1` again |
| Terraform wants to recreate everything | State from a different account | Fresh `terraform init` + apply; don't copy old state |
| Gateway/harness wrong account | Copied `infra/build/` from another machine | Delete `infra/build/*`, re-run apply + harness |
| Bedrock timeout / 503 | Model not enabled or quota exhausted | Enable Bedrock model access in console |

---

## 11. Secrets & git — do not commit

| Safe in git | Keep out of git (gitignored) |
|-------------|------------------------------|
| `config/dev.tfvars` (no passwords) | `config/aws.config.json` (account-specific) |
| `config/*.example.json`, `*.example` templates | `config/backend.hcl` (S3 state bucket) |
| Source code | `infra/build/` (ARNs, gateway/harness IDs) |
| | `infra/*.tfstate` |
| | `lambdas/dist/`, `agent-ui/dist/` |
| | `.env`, `__pycache__/`, `*.tsbuildinfo` |

Real secrets live in **AWS Secrets Manager** (EBS creds) and **Terraform state** (chat API key).
Retrieve chat API key: `terraform output -raw chat_api_key`

---

## Related docs

- [delete_steps.md](delete_steps.md) — tear down AWS resources
- [README.md](../README.md) — project overview
- [agent-ui/README.md](../agent-ui/README.md) — chat agent UI details
- [architecture.svg](architecture.svg) — architecture diagram
- [harness.md](harness.md) — AgentCore Harness setup
- [USAGE.md](USAGE.md) — full usage guide
