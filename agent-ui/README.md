# Oracle EBS Assistant — Agent UI

ChatGPT-style React UI that talks to **Agentic Core (Guardrails) → MCP Gateway → Lambda → Oracle EBS**.

```
React Chat UI  →  Node.js API  →  Agentic Core  →  MCP Gateway  →  EBS Tools  →  Oracle EBS
```

**Agentic Core** runs the agent loop: understands your question, picks the right EBS
tool, and formats the answer. **Bedrock Guardrails** filter prompts and responses
(PII masking, prompt-injection protection).

## Prerequisites

- Node.js 20+
- Agentic Core deployed (`./deploy.sh --action harness`)
- AWS credentials configured (`default` profile, `ap-south-1`)

## Quick start (Windows)

**Terminal 1 — Chat API:**
```powershell
cd lambdas
npm install
npm run dev:chat
```

**Terminal 2 — React UI:**
```powershell
cd agent-ui
npm install
npm run dev
```

Open **http://localhost:5173**

## Environment variables (optional)

| Variable | Default |
|----------|---------|
| `AWS_PROFILE` | `default` |
| `AWS_REGION` | `ap-south-1` |
| `HARNESS_ARN` | Agentic Core ARN from `infra/build/harness-arn.txt` |
| `PORT` | `8001` |

## Example prompts

- "Look up supplier ACME"
- "What is the status of invoice INV-100?"
- "Show purchase order 12345"

## Production / cloud dev (public URL)

Terraform can host the UI on **S3 + CloudFront** and the chat API on **API Gateway + Lambda** (no custom domain):

```powershell
# 1. Build chat Lambda + apply AWS infra
cd lambdas
npm install
npm run build:chat
cd ..\infra
terraform apply -var-file=../config/dev.tfvars

# 2. Build UI pointing at API Gateway + upload to S3
cd ..
.\scripts\deploy-cloud-ui.ps1
```

Share the **`cloudfront_ui_url`** output (e.g. `https://d1234abcd.cloudfront.net`).

### Security (cloud dev)

- **API key** — Terraform generates a random key; the UI build embeds it (`VITE_API_KEY`). Direct API calls need `x-api-key`.
- **CORS** — Chat API accepts requests only from the CloudFront domain.
- **Budget alerts** — Set `alarm_email` in `config/dev.tfvars`.
- **Cognito** — Add later for production-style login.

**Local dev** still uses `npm run dev:chat` in `lambdas/` and `npm run dev` in `agent-ui/` — unchanged.
