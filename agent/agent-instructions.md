# Bedrock Agent — configuration notes

The EBS tools live in a plain AWS Lambda. **Amazon Bedrock AgentCore Gateway**
exposes that Lambda as MCP tools — the Gateway implements the MCP protocol,
inbound auth, and transport; our Lambda only holds EBS logic.

```
Bedrock Agent ─► AgentCore Gateway ─► Lambda (tool target, VPC/NAT) ─► EBS ISG
```

## 1. Create the Gateway + Lambda target

After `terraform apply`, use these outputs:

| Output | Use |
|--------|-----|
| `mcp_lambda_arn` | The Gateway **target** (the Lambda to invoke) |
| `gateway_invocation_role_arn` | IAM role the Gateway assumes to invoke it |

Create a Gateway with an MCP protocol, then add a **Lambda target**. Tool names and
`inputSchema` values must match `lambdas/src/tools/*` — the canonical gateway
registration file is `config/gateway-tools.json` (all six Phase-1 tools). Outline
(fill in your identifiers; verify against current `aws bedrock-agentcore` CLI/SDK,
which is evolving):

```bash
# a) Create the gateway (MCP protocol, inbound auth = IAM or JWT)
aws bedrock-agentcore-control create-gateway \
  --name ebs-mcp-gateway \
  --role-arn "$GATEWAY_INVOCATION_ROLE_ARN" \
  --protocol-type MCP

# b) Add the Lambda target — use config/gateway-tools.json for the tool schemas
aws bedrock-agentcore-control create-gateway-target \
  --gateway-identifier "$GATEWAY_ID" \
  --name EbsTools \
  --target-configuration '{ "mcp": { "lambda": {
      "lambdaArn": "'"$MCP_LAMBDA_ARN"'",
      "toolSchema": { "inlinePayload": '"$(cat config/gateway-tools.json)"' }
    } } }'
```

The Gateway passes the tool name to the Lambda as
`context.clientContext.custom.bedrockAgentCoreToolName` (prefixed with the target
name, e.g. `EbsTools___get_supplier`) — `lambdas/src/dispatch.ts` strips the prefix.

## 2. Attach the Gateway to the agent

Point the Bedrock agent at the Gateway's MCP endpoint as its tool source. The
agent discovers the tools from the Gateway automatically.

## Agent instructions (system prompt)

> You are an Oracle EBS assistant for internal finance and procurement users.
> Answer questions about suppliers, invoices, and purchase orders by calling the
> available tools — never invent EBS data. If a tool returns no record, say so
> plainly. Ask a clarifying question when the user's request is missing a
> required identifier (e.g. an invoice number). You have read-only access; if a
> user asks to change data, explain that write operations are not yet supported.
> Summarize results in business terms and include the key identifiers (supplier
> number, invoice number, PO number, amounts, status).

## Foundation model

Amazon Nova on Bedrock (default: `apac.amazon.nova-pro-v1:0` inference profile in
`deploy.sh`; also
available in ap-south-1: `amazon.nova-lite-v1:0`, `amazon.nova-micro-v1:0`,
`amazon.nova-2-lite-v1:0`). Enable model access in the deployment region first.

Override before `./deploy.sh --action agent` (PowerShell):

```powershell
# $env:AGENT_MODEL_ID = "anthropic.claude-3-5-sonnet-20241022-v2:0"  # previous default
$env:AGENT_MODEL_ID = "apac.amazon.nova-pro-v1:0"
```

## Available tools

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
Terraform. Attach it to the agent using the outputs `guardrail_id` and
`guardrail_version`. See [SCOPE.md](../SCOPE.md) §6 and `infra/guardrail.tf`.