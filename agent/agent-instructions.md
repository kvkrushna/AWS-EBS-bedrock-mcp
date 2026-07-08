# Bedrock Agent — configuration notes

The MCP server Lambda is the tool backend. Wire it to a Bedrock agent via
**AgentCore Gateway** (register the `mcp_endpoint` Terraform output as an MCP
target), then give the agent the instructions below.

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

Claude on Bedrock (see [claude-api] for current model ids). Enable model access
in the deployment region first.

## Available tools

| Tool | Purpose |
|------|---------|
| `get_supplier` | Supplier lookup by number or name |
| `get_invoice_status` | AP invoice status / holds / payment |
| `get_purchase_order` | PO header, lines, approval status |

## Guardrails

Attach a Bedrock Guardrail for prompt-injection filtering and PII masking before
non-dev use. See [SCOPE.md](../SCOPE.md) §6.
