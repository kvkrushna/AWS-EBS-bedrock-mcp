# React Chat UI → Agentic Core → MCP Gateway → Oracle EBS

An **Agentic Core** (Bedrock AgentCore + Guardrails) that answers natural-language
questions about Oracle E-Business Suite (EBS). **Amazon Bedrock AgentCore Gateway**
turns AWS Lambda tool functions into MCP tools — the Gateway handles the MCP protocol
and auth; our Lambda (in the VPC, behind NAT) holds only the EBS logic.

```
React Chat UI ─► Node.js API ─► Agentic Core (Guardrails) ─► MCP Gateway ─► Lambda ─► Oracle EBS
```

See [SCOPE.md](SCOPE.md) for the full project scope and decisions.

**Docs:** [Usage guide](docs/USAGE.md) · [Testing approach](docs/TESTING.md) ·
[Architecture diagram](docs/architecture.svg) · [Harness setup](docs/harness.md)

## Repository layout

```
.
├── SCOPE.md              # Project scope document
├── config/               # ← You provide AWS + EBS connection values here
│   ├── aws.config.example.json # Template — copy to aws.config.json (gitignored)
│   ├── dev.tfvars              # Terraform variable values for the dev env (fill in)
│   ├── ebs.config.example.json # EBS endpoint reference (non-secret)
│   └── README.md
├── infra/                # Terraform for all AWS infrastructure
│   ├── versions.tf  providers.tf  variables.tf  outputs.tf
│   ├── vpc.tf  secrets.tf  kms.tf  iam.tf  lambda.tf
│   ├── agentcore.tf  gateway.tf            # MCP gateway + harness IAM role
│   ├── guardrail.tf  monitoring.tf  cloudtrail.tf
│   └── backend.tf.example                    # opt-in S3 remote state
├── agent-ui/             # React chat agent UI (see agent-ui/README.md)
├── lambdas/              # Node.js Lambdas (MCP tools + Chat API)
│   ├── package.json  tsconfig.json
│   └── src/
│       ├── handler.ts          # MCP tool Lambda (AgentCore Gateway target)
│       ├── dispatch.ts         # Resolve tool from Gateway client context
│       ├── chat/               # Chat API (Agentic Core invoke + SSE)
│       │   ├── handler.ts      # Lambda entry (API Gateway)
│       │   └── server.ts       # Express local dev server
│       ├── tools/              # One file per EBS tool
│       ├── ebs/                # EBS ISG REST client
│       └── common/             # config, secrets, logging
```

## Prerequisites

- Terraform >= 1.5, AWS CLI configured, Node.js >= 20, Python >= 3.10
- Bedrock model access enabled in your region
- EBS reachable over HTTPS from AWS; the NAT egress IP allow-listed on the EBS firewall

## Deploy

Use the `deploy.sh` driver — it builds the Lambda bundle and runs Terraform.

```bash
cp config/aws.config.example.json config/aws.config.json   # required on each machine (gitignored)
$EDITOR config/aws.config.json
$EDITOR config/dev.tfvars

# 2. Preview, then apply (creates Gateway + Harness when configured)
./deploy.sh --env dev --action plan
./deploy.sh --env dev --action apply

# 3. Store EBS ISG credentials, then verify + invoke
./deploy.sh --env dev --action secret
./deploy.sh --env dev --action verify    # test the Lambda → EBS path
./deploy.sh --env dev --action invoke    # end-to-end harness test

# Tear down
./deploy.sh --env dev --action destroy
```

**Remote state (recommended for teams):** enable the opt-in S3 backend —
`mv infra/backend.tf.example infra/backend.tf`, then
`cp config/backend.hcl.example config/backend.hcl` and fill it in (bootstrap
commands are in that file). `deploy.sh` auto-wires it when `config/backend.hcl` exists.

After apply, the script prints the Terraform outputs:
- **`mcp_lambda_arn`** + **`gateway_invocation_role_arn`** — Gateway Lambda target
- **`harness_execution_role_arn`** — Harness execution role
- **`nat_allowlist_ip`** — give to the EBS/ISG firewall team to allow-list

### Manual equivalent

```bash
cd lambdas && npm ci && npm run build && cd ../infra
terraform init && terraform apply -var-file=../config/dev.tfvars
```

## Chat UI (local dev)

After the Agentic Core is deployed, run the ChatGPT-style React UI:

```powershell
# One-click (Windows) — opens two terminals
.\scripts\start-ui.ps1
```

Or manually:

```powershell
# Terminal 1 — Chat API
cd lambdas
npm install
npm run dev:chat

# Terminal 2 — React UI
cd agent-ui
npm install
npm run dev
```

Open **http://localhost:5173** and try prompts like *"What is the status of invoice INV-100?"*

## Cloud dev (public URL, no custom domain)

After Agentic Core is deployed (`harness-arn.txt` exists):

```powershell
# 1. Build chat Lambda + apply infra (S3, CloudFront, API Gateway)
cd lambdas
npm install
npm run build:chat
cd ..\infra
terraform apply -var-file=../config/dev.tfvars

# 2. Build UI with API URL + upload to S3
cd ..
.\scripts\deploy-cloud-ui.ps1
```

Terraform outputs:

| Output | Example |
|--------|---------|
| `cloudfront_ui_url` | `https://d1234abcd.cloudfront.net` |
| `chat_api_url` | `https://abc123.execute-api.ap-south-1.amazonaws.com` |

Share the **CloudFront URL** for public access. No `company.com` required.

**Local dev is unchanged** — keep using `npm run dev:chat` in `lambdas/` and `npm run dev` in `agent-ui/`.

### Cloud dev security

A public URL means anyone with the link can use your chat and Agentic Core (cost + data). For dev/testing:

| Control | Implementation |
|---------|----------------|
| API key | Random 32-char key on API Gateway Lambda (`x-api-key` header, embedded in UI build) |
| CORS | API allows only the CloudFront origin |
| Budget alerts | Set `alarm_email` in `dev.tfvars` for 80%/100% budget notifications |
| Auth later | Add Cognito login when moving beyond trusted testers |

Retrieve the API key: `terraform output -raw chat_api_key`

See [agent-ui/README.md](agent-ui/README.md) for details.
