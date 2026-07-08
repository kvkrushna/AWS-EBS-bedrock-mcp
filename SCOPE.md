# Project Scope — AWS Bedrock Agent ↔ Oracle EBS via MCP Server

**Author:** vamshikrushna.kandala@test.com
**Date:** 2026-07-07
**Status:** Draft v1

---

## 1. Objective

Build a conversational AI agent on **Amazon Bedrock** that lets business users query and act on **Oracle E-Business Suite (EBS)** data using natural language. The agent reaches EBS through a set of **tools** exposed by an **MCP (Model Context Protocol) server** that is itself hosted in AWS.

**Interaction flow:**

```
User Prompt ─► Bedrock Agent ─► AgentCore Gateway ─► Lambda tool target ─► Oracle EBS
   (NL)        (reason/plan)     (MCP + auth)         (EBS logic, VPC)      (ISG REST)
                     ▲                                                          │
                     └──────────────────── response / result ◄─────────────────┘
```


---

## 2. In Scope

- A Bedrock agent (foundation model + instructions) that interprets user prompts and decides which tool(s) to call.
- An MCP server, deployed entirely within the AWS environment, that publishes EBS operations as MCP tools.
- Secure connectivity from AWS to Oracle EBS over ISG REST (EBS is external to the VPC; reached over the public internet with NAT-IP allow-listing).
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
| MCP / tool bridge | MCP Gateway | Bedrock AgentCore Gateway | Implements MCP protocol, inbound auth, tool schemas; invokes the tool Lambda |
| Tool backend | EBS tool functions | AWS Lambda (Node.js/TS, in VPC) | Hold EBS logic; invoked by the Gateway as a Lambda target |
| Integration | EBS adapter | ISG REST client | Call EBS Integrated SOA Gateway REST services |
| Data source | Oracle EBS | External to VPC (ISG REST over internet) | System of record |

### 4.2 MCP hosting decision

> **Decision (v1):** **Amazon Bedrock AgentCore Gateway + AWS Lambda tool targets.**
> We do **not** write an MCP server — the Gateway implements the MCP protocol,
> inbound auth (IAM/JWT), transport, and tool discovery. Our EBS logic lives in a
> plain Node.js/TypeScript **Lambda** that the Gateway invokes as a Lambda target.
> The Lambda stays **in the VPC behind NAT** so the allow-listed NAT IP is used to
> reach EBS (a direct OpenAPI-to-ISG target would egress from Gateway-managed
> infrastructure with a non-allow-listable IP). See `infra/` and `lambdas/`.

_Alternatives considered: a custom MCP server on ECS Fargate or Lambda+API Gateway
(more code, we own the protocol); AgentCore Gateway with an OpenAPI target calling
ISG directly (least code, but breaks NAT-IP allow-listing). Not selected for v1._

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

- **Identity:** end-user auth (Cognito / IdP) before reaching the agent. _Pending — gateway inbound auth is `AWS_IAM` today; Cognito/IdP not yet wired._
- **Agent → MCP:** AgentCore Gateway handles inbound auth (IAM/JWT) and per-tool authorization. ✅ IAM.
- **MCP → EBS:** service account with least-privilege EBS responsibility; credentials in **AWS Secrets Manager**. ✅
- **Network:** MCP Lambda in **private subnets** with egress via **NAT**; EBS is external and reached over the **public internet** (HTTPS). The NAT Elastic IP(s) are allow-listed on the EBS firewall. No VPN/Direct Connect. ✅
- **Data:** TLS in transit; **KMS** (customer-managed key) at rest for the secret + logs; **PII masking** in tool responses (Lambda layer) + Guardrail. ✅
- **Audit:** **CloudTrail** + **CloudWatch** logs with a correlationId per prompt/tool call/EBS request. ✅
- **Guardrails:** **Bedrock Guardrail** for prompt-injection + PII masking. ✅ _(denied-topics: extend as needed.)_

---

## 7. Non-Functional Requirements

- **Latency:** target < 5s end-to-end for simple lookups.
- **Availability:** Lambda across 2 AZs; **NAT per-AZ** (`nat_high_availability`); 99.9% target.
- **Scalability:** stateless tools; **Lambda concurrency** scales automatically (no servers to scale).
- **Observability:** structured JSON logging, **X-Ray active tracing**, CloudWatch **dashboard + alarms**. ✅
- **Cost:** **AWS Budget** with 80%/100% alerts; monitor Bedrock token + EBS call volume. ✅

---

## 8. Phases & Milestones

| Phase | Deliverable | Status |
|-------|-------------|--------|
| 0 — Foundations | VPC, NAT, Secrets Manager, KMS, IAM baseline (Terraform) | ✅ built |
| 1 — Tool Lambda MVP | Read-only EBS tools as an AgentCore Lambda target; ISG client | ✅ built (ISG aliases pending) |
| 2 — Gateway + agent | AgentCore MCP Gateway + Bedrock agent (`deploy.sh gateway`/`agent`) | ✅ scripted (needs a supporting AWS CLI; real ISG aliases) |
| 3 — Hardening | Guardrail, KMS, X-Ray, alarms/dashboard, CloudTrail, budget | ✅ built (Cognito/IdP auth pending) |
| 4 — Expand tools | Full 6-tool read-only set (§5) | ✅ built |
| 5 — Write-back | Transactional tools (hold release, PO approval) + approval workflow | ⬜ future |
| 6 — UX | Chat channel integration (web/Slack/Teams) | ⬜ future |

---

**Resolved:** EBS is **external to the VPC**, reached via **ISG REST** over the public
internet (§4.3); MCP host = **AgentCore Gateway + Lambda tool targets** (§4.2).

Still open:
1. **ISG service aliases** — the real deployed aliases/methods (tools use `XX_*_SVC` placeholders) and GET vs. POST per service.
2. **Foundation model** — confirm the Claude-on-Bedrock model id enabled in the region (`AGENT_MODEL_ID`).
3. **Identity provider** — Cognito vs. corporate IdP for gateway inbound auth (currently `AWS_IAM`).
4. Read-only for GA, or limited write-back in an earlier phase?
5. Expected user count and query volume (sizing/cost).

---

## 10. Risks

- **EBS firewall allow-listing** — every NAT Elastic IP (one per AZ in HA mode) must be allow-listed; coordinate the list with the EBS/network team.
- EBS API performance/throttling under concurrent agent calls.
- Prompt injection leading to unintended tool calls — mitigated by the Guardrail + strict tool schemas + read-only phase 1.
- **AgentCore/CLI maturity** — the `bedrock-agentcore-control` / `bedrock-agent` APIs are evolving; `deploy.sh` guards with capability checks + `--dry-run` (min `MIN_AWS_CLI`).
