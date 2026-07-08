# Usage Guide

How to configure, deploy, operate, and tear down the Bedrock Agent → AgentCore
Gateway (MCP) → Oracle EBS stack. See [architecture.svg](architecture.svg) for the
picture and [../SCOPE.md](../SCOPE.md) for scope/decisions.

---

## 1. Prerequisites

- **Terraform** ≥ 1.5, **Node.js** ≥ 20, **AWS CLI** ≥ 2.19 (for the gateway/agent verbs)
- AWS credentials/profile with permission to create the stack's resources
- **Bedrock model access** enabled in the target region
- EBS **ISG REST** endpoints published, an EBS **service account**, and the ability
  to **allow-list** the NAT egress IP(s) on the EBS firewall

## 2. One-time configuration

Everything you provide lives in [`../config/`](../config):

```bash
cp config/aws.config.example.json config/aws.config.json   # optional, for scripts
$EDITOR config/dev.tfvars      # fill every REPLACE_ME (profile, region, EBS URL, CIDRs)
```

Key `dev.tfvars` values: `aws_profile`, `aws_region`, `ebs_base_url`,
`ebs_rest_context`, `alarm_email`, `monthly_budget_usd`, `nat_high_availability`.

**Fill in the real ISG aliases** — each tool in `lambdas/src/tools/*.ts` uses an
`XX_*_SVC/...` placeholder path. Replace with your deployed ISG service alias/method
(and switch `ebsClient.get` → `ebsClient.post` if the service is POST).

## 3. Deploy (in order)

`deploy.sh` is the single entry point. Actions:

| Action | What it does |
|--------|--------------|
| `apply` | Build the Lambda bundle, `terraform apply` (also creates the gateway if the CLI supports it) |
| `plan` | Build + `terraform plan` (preview) |
| `secret` | Prompt for EBS creds, store in Secrets Manager |
| `gateway` | (Re)create the AgentCore MCP Gateway + Lambda target |
| `agent` | Create the Bedrock agent with the guardrail attached |
| `verify` | Test-invoke a tool Lambda as the gateway would (checks the EBS path) |
| `output` | Print Terraform outputs |
| `destroy` | Tear the environment down |

Typical first run:

```bash
./deploy.sh --action apply
./deploy.sh --action secret            # store EBS service-account creds
./deploy.sh --action gateway           # re-run if apply skipped it
./deploy.sh --action agent             # create the Bedrock agent
./deploy.sh --action verify            # smoke-test the tool → EBS path
```

Flags: `--env <name>` (targets `config/<name>.tfvars`), `--auto-approve`,
`--skip-build`, `--dry-run`.

### Dry-run the evolving APIs first

The `gateway`/`agent` actions call the still-evolving `bedrock-agentcore-control`
/ `bedrock-agent` verbs. Preview the exact commands before running them:

```bash
./deploy.sh --action gateway --dry-run
./deploy.sh --action agent   --dry-run
```

`deploy.sh` also checks each subcommand exists and warns if your AWS CLI is below
`MIN_AWS_CLI`.

## 4. Post-deploy wiring

1. **Allow-list** every IP in the `nat_allowlist_ips` output on the EBS firewall
   (one per AZ in HA mode).
2. **Attach the gateway** to the agent as its MCP tool source, then
   `aws bedrock-agent prepare-agent --agent-id <id>` (see
   [../agent/agent-instructions.md](../agent/agent-instructions.md) §2).
3. Confirm **Guardrail** is attached (`guardrail_id`/`guardrail_version` outputs).

## 5. Operate

- **Outputs:** `./deploy.sh --action output` (or `terraform -chdir=infra output`).
- **Verify a specific tool:**
  ```bash
  TOOL=get_purchase_order ARGS='{"poNumber":"12345"}' ./deploy.sh --action verify
  ```
- **Logs:** CloudWatch log group `/aws/lambda/ebs-mcp-<env>-mcp-server`
  (structured JSON, filter by `correlationId`).
- **Traces:** X-Ray service map (active tracing is on).
- **Dashboard:** CloudWatch dashboard `ebs-mcp-<env>` (invocations, errors, p50/p95).
- **Alarms/budget:** subscribe by setting `alarm_email` in `dev.tfvars`.

## 6. Environments & remote state

- Add `config/<env>.tfvars` per environment; pass `--env <env>`.
- **Team-safe state:** enable the S3 backend —
  `mv infra/backend.tf.example infra/backend.tf`, then
  `cp config/backend.hcl.example config/backend.hcl` and fill it in (bootstrap
  commands are in that file). `deploy.sh` auto-wires it when `config/backend.hcl`
  exists.

## 7. Tear down

```bash
./deploy.sh --action destroy
```

Removes the stack (gateway deletion runs via the Terraform destroy provisioner).
The EBS secret and CloudTrail S3 bucket use `force_destroy`/managed deletion.

## 8. Troubleshooting

| Symptom | Likely cause / fix |
|---------|--------------------|
| `... still contains REPLACE_ME` | Fill in `config/<env>.tfvars` |
| `no 'bedrock-agentcore-control create-gateway'` | AWS CLI too old — upgrade, or `--dry-run` to inspect |
| `apply` prints "SKIP: ... create-gateway" | CLI lacks the verb; run `./deploy.sh --action gateway` after upgrading |
| Tool returns `EBS ISG request failed` | ISG alias/path wrong, creds not set, or NAT IP not allow-listed |
| Lambda can't read the secret | Run `./deploy.sh --action secret`; check KMS `Decrypt` on the role |
| EBS creds not configured error | Secret still holds `REPLACE_ME` — run `--action secret` |