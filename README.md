# Bedrock Agent → MCP Server → Oracle EBS

An AWS Bedrock agent that answers natural-language questions about Oracle E-Business
Suite (EBS) by calling tools exposed by an **MCP server hosted as an AWS Lambda**.

```
User Prompt ─► Bedrock Agent ─► AgentCore Gateway ─► API Gateway ─► Lambda (MCP server) ─► Oracle EBS
```

See [SCOPE.md](SCOPE.md) for the full project scope and decisions.

## Repository layout

```
.
├── SCOPE.md              # Project scope document
├── config/               # ← You provide AWS + EBS connection values here
│   ├── aws.config.json         # AWS account / region / profile (fill in)
│   ├── dev.tfvars              # Terraform variable values for the dev env (fill in)
│   ├── ebs.config.example.json # EBS endpoint reference (non-secret)
│   └── README.md
├── infra/                # Terraform for all AWS infrastructure
│   ├── versions.tf  providers.tf  variables.tf
│   ├── vpc.tf  secrets.tf  iam.tf  lambda.tf  apigateway.tf
│   └── outputs.tf
└── lambdas/              # Node.js + TypeScript MCP server Lambda
    ├── package.json  tsconfig.json
    └── src/
        ├── handler.ts          # Lambda entry (API Gateway → JSON-RPC)
        ├── mcp/                # MCP (JSON-RPC 2.0) protocol handling
        ├── tools/              # One file per EBS tool
        ├── ebs/                # EBS REST client
        └── common/             # config, secrets, logging
```

## Prerequisites

- Terraform >= 1.6, AWS CLI configured, Node.js >= 20
- Bedrock model access enabled in your region
- Network path to EBS (VPN / Direct Connect) if EBS is on-prem/OCI

## Deploy

Use the `deploy.sh` driver — it builds the Lambda bundle and runs Terraform.

```bash
# 1. Fill in your values (replace every REPLACE_ME)
cp config/aws.config.example.json config/aws.config.json   # then edit
$EDITOR config/dev.tfvars

# 2. Preview, then apply
./deploy.sh --env dev --action plan
./deploy.sh --env dev --action apply

# 3. Store EBS ISG credentials in Secrets Manager (prompts securely)
./deploy.sh --env dev --action secret

# Tear down
./deploy.sh --env dev --action destroy
```

After apply, the script prints the Terraform outputs:
- **`mcp_endpoint`** — register as an MCP target in Bedrock AgentCore Gateway.
- **`nat_allowlist_ip`** — give to the EBS/ISG firewall team to allow-list.

### Manual equivalent

```bash
cd lambdas && npm ci && npm run build && cd ../infra
terraform init && terraform apply -var-file=../config/dev.tfvars
```