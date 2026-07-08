# Bedrock Agent → MCP Server → Oracle EBS

An AWS Bedrock agent that answers natural-language questions about Oracle E-Business
Suite (EBS). **Amazon Bedrock AgentCore Gateway** turns AWS Lambda tool functions
into MCP tools — the Gateway handles the MCP protocol and auth; our Lambda (in the
VPC, behind NAT) holds only the EBS logic.

```
User Prompt ─► Bedrock Agent ─► AgentCore Gateway ─► Lambda (tool target, VPC) ─► Oracle EBS (ISG)
```

See [SCOPE.md](SCOPE.md) for the full project scope and decisions.

**Docs:** [Usage guide](docs/USAGE.md) · [Testing approach](docs/TESTING.md) ·
[Architecture diagram](docs/architecture.svg) · [Agent setup](agent/agent-instructions.md)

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
│   ├── versions.tf  providers.tf  variables.tf  outputs.tf
│   ├── vpc.tf  secrets.tf  kms.tf  iam.tf  lambda.tf
│   ├── agentcore.tf  gateway.tf  agent.tf   # MCP gateway + Bedrock agent role
│   ├── guardrail.tf  monitoring.tf  cloudtrail.tf
│   └── backend.tf.example                    # opt-in S3 remote state
└── lambdas/              # Node.js + TypeScript tool Lambda (AgentCore target)
    ├── package.json  tsconfig.json
    └── src/
        ├── handler.ts          # Lambda entry (AgentCore Gateway tool target)
        ├── dispatch.ts         # Resolve tool from Gateway client context
        ├── tools/              # One file per EBS tool
        ├── ebs/                # EBS ISG REST client
        └── common/             # config, secrets, logging
```

## Prerequisites

- Terraform >= 1.5, AWS CLI configured, Node.js >= 20
- Bedrock model access enabled in your region
- EBS reachable over HTTPS from AWS; the NAT egress IP allow-listed on the EBS firewall

## Deploy

Use the `deploy.sh` driver — it builds the Lambda bundle and runs Terraform.

```bash
# 1. Fill in your values (replace every REPLACE_ME)
cp config/aws.config.example.json config/aws.config.json   # then edit
$EDITOR config/dev.tfvars

# 2. Preview, then apply (apply also creates the MCP gateway when the CLI supports it)
./deploy.sh --env dev --action plan
./deploy.sh --env dev --action apply

# 3. Store EBS ISG credentials, then create the gateway + Bedrock agent
./deploy.sh --env dev --action secret
./deploy.sh --env dev --action gateway   # re-run if apply skipped it
./deploy.sh --env dev --action agent     # Bedrock agent + guardrail
./deploy.sh --env dev --action verify    # test the Lambda → EBS path

# Tear down
./deploy.sh --env dev --action destroy
```

**Evolving AWS APIs — dry-run first:** the `gateway` and `agent` actions call the
still-evolving `bedrock-agentcore-control` / `bedrock-agent` verbs. On a new machine,
preview the exact commands before running them for real:

```bash
./deploy.sh --env dev --action gateway --dry-run
./deploy.sh --env dev --action agent   --dry-run
```

`deploy.sh` also checks each subcommand exists and warns if your AWS CLI is below
`MIN_AWS_CLI` (a single knob at the top of the script). If a flag has drifted,
adjust it once the dry-run shows the mismatch.

**Remote state (recommended for teams):** enable the opt-in S3 backend —
`mv infra/backend.tf.example infra/backend.tf`, then
`cp config/backend.hcl.example config/backend.hcl` and fill it in (bootstrap
commands are in that file). `deploy.sh` auto-wires it when `config/backend.hcl` exists.

After apply, the script prints the Terraform outputs:
- **`mcp_lambda_arn`** + **`gateway_invocation_role_arn`** — used to create the
  AgentCore Gateway Lambda target (see [agent/agent-instructions.md](agent/agent-instructions.md)).
- **`nat_allowlist_ip`** — give to the EBS/ISG firewall team to allow-list.

### Manual equivalent

```bash
cd lambdas && npm ci && npm run build && cd ../infra
terraform init && terraform apply -var-file=../config/dev.tfvars
```