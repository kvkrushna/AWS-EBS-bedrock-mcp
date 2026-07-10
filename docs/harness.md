# AgentCore Harness — configuration notes

The EBS tools live in a plain AWS Lambda. **Amazon Bedrock AgentCore Gateway**
exposes that Lambda as MCP tools. **AgentCore Harness** (managed orchestration)
replaces Bedrock Agents Classic — it runs the agent loop, calls the Gateway,
and invokes tools automatically.

```
User ─► AgentCore Harness ─► AgentCore Gateway ─► Lambda (tool target, VPC/NAT) ─► EBS ISG
```

## 1. Deploy order

After `terraform apply` (or `./deploy.sh --action apply`):

| Step | Command | What it creates |
|------|---------|-----------------|
| 1 | `./deploy.sh --action secret` | EBS credentials in Secrets Manager |
| 2 | `./deploy.sh --action gateway` | MCP Gateway + Lambda target (auto on apply) |
| 3 | `./deploy.sh --action harness` | AgentCore Harness wired to the Gateway |
| 4 | `./deploy.sh --action verify` | Smoke-test Lambda → EBS path |
| 5 | `./deploy.sh --action invoke` | End-to-end harness test |

Terraform outputs:

| Output | Use |
|--------|-----|
| `mcp_lambda_arn` | Gateway Lambda target |
| `gateway_invocation_role_arn` | IAM role the Gateway assumes to invoke Lambda |
| `harness_execution_role_arn` | IAM role the Harness assumes for models + Gateway |
| `guardrail_id` / `guardrail_version` | Enforce via Gateway policy |

## 2. Harness configuration

The harness is created by `scripts/agentcore_ops.py create-harness` with:

- **Model:** `HARNESS_MODEL_ID` env var (default: `apac.anthropic.claude-3-haiku-20240307-v1:0` — low cost)
- **System prompt:** `config/harness-prompt.txt`
- **Tools:** AgentCore Gateway (`EbsTools` target) attached as `agentcore_gateway` tool
- **Allowed tools:** `@EbsTools/*` (EBS tools only — no shell/file_operations)

Manual equivalent:

```bash
aws bedrock-agentcore-control create-harness \
  --harness-name ebs_mcp_harness_dev \
  --execution-role-arn "$HARNESS_EXECUTION_ROLE_ARN" \
  --model '{"bedrockModelConfig":{"modelId":"apac.anthropic.claude-3-haiku-20240307-v1:0"}}' \
  --system-prompt '[{"text":"..."}]' \
  --tools '[{"type":"agentcore_gateway","name":"EbsTools","config":{"agentCoreGateway":{"gatewayArn":"'"$GATEWAY_ARN"'","outboundAuth":{"awsIam":{}}}}}]}' \
  --allowed-tools '["@EbsTools/*"]'
```

Invoke:

```bash
python scripts/agentcore_ops.py invoke-harness \
  --id-file infra/build/harness-id.txt \
  --prompt "Look up supplier ACME" \
  --region ap-south-1 --profile default
```

## System prompt

See `config/harness-prompt.txt` for the full instructions. Summary:

> You are an Oracle EBS assistant for internal finance and procurement users.
> Answer questions by calling the available tools — never invent EBS data.

## Available tools (via Gateway)

| Tool | Purpose |
|------|---------|
| `get_supplier` | Supplier lookup by number or name |
| `get_invoice_status` | AP invoice status / holds / payment |
| `get_purchase_order` | PO header, lines, approval status |
| `get_inventory_onhand` | INV on-hand quantity by item/org |
| `get_gl_balance` | GL account balance by period |
| `get_employee` | HR employee lookup |

## Guardrails

A Bedrock Guardrail (prompt-injection filtering + PII masking) is provisioned by
Terraform. With AgentCore Harness, enforce it via **Gateway policies** rather than
direct agent attachment. See `infra/guardrail.tf` and [SCOPE.md](../SCOPE.md) §6.

## Foundation model

Default (low cost): **`apac.anthropic.claude-3-haiku-20240307-v1:0`** — Claude 3 Haiku; cheapest Anthropic option, fast, good for tool-calling assistants.

Upgrade options: `global.anthropic.claude-sonnet-4-6` (enterprise) · `apac.amazon.nova-micro-v1:0` (AWS Nova, very low cost)

Override before deploy (PowerShell):

```powershell
$env:HARNESS_MODEL_ID = "apac.anthropic.claude-3-haiku-20240307-v1:0"
./deploy.sh --action harness
```
