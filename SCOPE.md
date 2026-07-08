# Project Scope — AWS Bedrock Agent ↔ Oracle EBS via MCP Server

**Author:** vamshikrushna.kandala@cesltd.com
**Date:** 2026-07-07
**Status:** Draft v1

---

## 1. Objective

Build a conversational AI agent on **Amazon Bedrock** that lets business users query and act on **Oracle E-Business Suite (EBS)** data using natural language. The agent reaches EBS through a set of **tools** exposed by an **MCP (Model Context Protocol) server** that is itself hosted in AWS.

**Interaction flow:**

```
User Prompt  ──►  Bedrock Agent  ──►  Tools  ──►  MCP Server (AWS)  ──►  Oracle EBS
   (NL)          (reason/plan)     (schema)      (protocol adapter)     (REST/SOAP)
                       ▲                                                     │
                       └──────────────── response / result ◄────────────────┘
```

---

## 2. In Scope

- A Bedrock agent (foundation model + instructions) that interprets user prompts and decides which tool(s) to call.
- An MCP server, deployed entirely within the AWS environment, that publishes EBS operations as MCP tools.
- Secure connectivity from AWS to Oracle EBS (whether EBS runs on-prem, on OCI, or on EC2).
- Authentication, authorization, and auditing across all hops.
- A defined initial set of EBS use cases (see §5).

## 3. Out of Scope (initial phase)

- Modifying Oracle EBS core modules or customizations inside EBS.
- Write-back / transactional posting to EBS (phase 1 is **read-only**; writes deferred to phase 2).
- Front-end chat UI beyond a minimal test harness (Slack/Teams/web UI is a later phase).
- Fine-tuning or custom-training a foundation model.

---

## 4. Architecture

### 4.1 Components

| Layer | Component | AWS Service / Tech | Responsibility |
|-------|-----------|--------------------|----------------|
| Model | Foundation model | Amazon Bedrock (Claude on Bedrock) | Natural-language reasoning, tool selection |
| Agent | Agent orchestration | Bedrock AgentCore / Bedrock Agents | Prompt handling, planning, tool invocation, memory |
| Tool bridge | MCP Gateway | Bedrock AgentCore Gateway (or custom) | Translate agent tool calls ↔ MCP protocol |
| MCP server | EBS MCP server | ECS Fargate / Lambda | Expose EBS operations as MCP tools |
| Integration | EBS adapter | REST client / OIC | Call EBS REST (ISG) or Integration Cloud APIs |
| Data source | Oracle EBS | On-prem / OCI / EC2 | System of record |

### 4.2 MCP Server hosting options (decision needed)

1. **ECS Fargate (recommended)** — long-running container, good for stateful MCP sessions (streamable HTTP / SSE), scales horizontally, sits in a private subnet.
2. **AWS Lambda** — cheapest, but cold starts and 15-min limit; best only for stateless request/response tools.
3. **Bedrock AgentCore Runtime** — managed hosting for the agent + MCP tools; least ops overhead if we stay inside the AgentCore ecosystem.

> **Decision (v1):** Phase 1 is implemented as a **Lambda-hosted MCP server** (Node.js/TypeScript) behind an HTTP API — cheapest path and a good fit for the stateless read-only tools. Registered as an MCP target in AgentCore Gateway. Revisit Fargate if stateful sessions or persistent EBS connection pooling become necessary. See `infra/` and `lambdas/`.

### 4.3 EBS connectivity options (decision needed)

**Decision (v1): Oracle EBS Integrated SOA Gateway (ISG) REST endpoints.**

- ISG exposes PL/SQL APIs / Business Service Objects as REST services under the
  `/webservices/rest/<serviceAlias>/<method>/` context path.
- Auth: HTTP Basic with the EBS service account; requests carry the
  `REST-Framework-Version` header.
- Each Phase-1 tool maps to a **deployed ISG service alias** — those aliases must
  be published in ISG and filled into the tool definitions (`lambdas/src/tools/*`).

_Alternatives considered: Oracle Integration Cloud (OIC) managed adapter; a custom
ORDS/read-replica layer. Not selected for v1._

Network path from AWS to EBS:
- **EBS is external to the VPC** — reached over the **public internet** via HTTPS
  to the ISG endpoint. No VPN / Direct Connect required.
- MCP Lambda runs in a **private subnet**; egress via **NAT gateway**. The NAT
  **Elastic IP** is the single stable source IP the EBS/ISG firewall allow-lists
  (Terraform output `nat_allowlist_ip`).
- TLS enforced end-to-end; validate the ISG server certificate.

---

## 5. Initial Use Cases (Phase 1 — read-only)

The MCP server will expose tools such as:

| Tool | Description | EBS area |
|------|-------------|----------|
| `get_supplier` | Look up a supplier by name/number | AP / Procurement |
| `get_invoice_status` | Invoice status, holds, payment | AP |
| `get_purchase_order` | PO header/lines/status | PO |
| `get_inventory_onhand` | On-hand qty by item/org | INV |
| `get_gl_balance` | GL account balance by period | GL |
| `get_employee` | Employee lookup | HR |

Each tool has a strict JSON input schema so the agent supplies validated parameters, and returns structured JSON.

---

## 6. Security & Compliance

- **Identity:** Users authenticate (Cognito / IdP) before reaching the agent; identity propagated as context.
- **Agent → MCP:** IAM auth / signed requests; MCP Gateway enforces per-tool authorization.
- **MCP → EBS:** Service account with least-privilege EBS responsibility; credentials in **AWS Secrets Manager**.
- **Network:** Private subnets, security groups, VPN/Direct Connect; no public EBS exposure.
- **Data:** Encryption in transit (TLS) and at rest (KMS); PII masking in tool responses where required.
- **Audit:** CloudTrail + CloudWatch logs of every prompt, tool call, and EBS query; correlate with request IDs.
- **Guardrails:** Bedrock Guardrails for prompt-injection, PII, and denied-topics filtering.

---

## 7. Non-Functional Requirements

- **Latency:** target < 5s end-to-end for simple lookups.
- **Availability:** MCP server multi-AZ; 99.9% target.
- **Scalability:** stateless tool design where possible; horizontal scaling on Fargate.
- **Observability:** structured logging, tracing (X-Ray / OpenTelemetry), dashboards + alarms.
- **Cost:** monitor Bedrock token usage and EBS API call volume; set budgets/alarms.

---

## 8. Phases & Milestones

| Phase | Deliverable |
|-------|-------------|
| 0 — Foundations | AWS account/VPC, network path to EBS, Secrets Manager, IAM baseline |
| 1 — MCP server MVP | 2–3 read-only EBS tools on Fargate; validated EBS connectivity |
| 2 — Bedrock agent | Agent + AgentCore Gateway wired to MCP server; test harness |
| 3 — Hardening | Guardrails, auth, audit logging, load test |
| 4 — Expand tools | Full read-only tool set (§5) |
| 5 — Write-back | Transactional tools (invoice hold release, PO approval, etc.) with approval workflow |
| 6 — UX | Chat channel integration (web/Slack/Teams) |

---

## 9. Open Questions / Decisions Needed

1. Where does EBS run today (on-prem / OCI / EC2)? Determines the network path.
2. EBS version and whether ISG/REST is already enabled, or if OIC is available.
3. MCP server host: **Fargate** vs. **AgentCore Runtime**.
4. Which Bedrock foundation model (Claude on Bedrock recommended).
5. Identity provider for end-user auth.
6. Read-only only for GA, or is limited write-back required in phase 1?
7. Expected user count and query volume (sizing/cost).

---

## 10. Risks

- EBS network connectivity from AWS is often the longest pole (VPN/Direct Connect lead time).
- EBS API performance/throttling under concurrent agent calls.
- Prompt injection leading to unintended tool calls — mitigated by guardrails + strict tool schemas + read-only phase 1.
- MCP protocol/tooling maturity on Bedrock — validate AgentCore Gateway MCP support early.
