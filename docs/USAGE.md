# Usage Guide

How to configure, deploy, operate, and tear down the AgentCore Harness → AgentCore
Gateway (MCP) → Oracle EBS stack. See [architecture.svg](architecture.svg) for the
picture, [deploy_steps.md](deploy_steps.md) for step-by-step install, and
[../SCOPE.md](../SCOPE.md) for scope/decisions.

---

## 1. Prerequisites

- **Terraform** ≥ 1.5, **Node.js** ≥ 20, **AWS CLI** ≥ 2.19 (for the gateway/harness verbs)
- AWS credentials/profile with permission to create the stack's resources
- **Bedrock model access** enabled in the target region
- EBS **ISG REST** endpoints published, an EBS **service account**, and the ability
  to **allow-list** the NAT egress IP(s) on the EBS firewall

## 2. One-time configuration

Everything you provide lives in [`../config/`](../config):

```bash
cp config/aws.config.example.json config/aws.config.json   # required on each machine (gitignored)
$EDITOR config/aws.config.json   # aws_profile, aws_region, account_id
$EDITOR config/dev.tfvars         # Terraform values (profile, region, EBS URL, CIDRs)
```

| File | Committed? | Purpose |
|------|------------|---------|
| `aws.config.example.json` | Yes | Template for `aws.config.json` |
| `aws.config.json` | **No** (gitignored) | Your account id / profile for helper scripts |
| `dev.tfvars` | Yes | Terraform variable values |
| `harness-prompt.txt` | Yes | System prompt for the AgentCore Harness |

Key `dev.tfvars` values: `aws_profile`, `aws_region`, `ebs_base_url`,
`ebs_rest_context`, `alarm_email`, `monthly_budget_usd`, `nat_high_availability`,
`enable_cloud_ui`.

**Fill in the real ISG aliases** — each tool in `lambdas/src/tools/*.ts` uses an
`XX_*_SVC/...` placeholder path. Replace with your deployed ISG service alias/method
(and switch `ebsClient.get` → `ebsClient.post` if the service is POST).

## 3. Deploy (in order)

`deploy.sh` is the single entry point. Actions:

| Action | What it does |
|--------|--------------|
| `apply` | Build Lambda bundles, `terraform apply` (also creates the gateway if configured) |
| `plan` | Build + `terraform plan` (preview) |
| `secret` | Prompt for EBS creds, store in Secrets Manager |
| `gateway` | (Re)create the AgentCore MCP Gateway + Lambda target |
| `harness` | Create/update the AgentCore Harness (reads `config/harness-prompt.txt`) |
| `verify` | Test-invoke a tool Lambda as the gateway would (checks the EBS path) |
| `invoke` | End-to-end invoke via AgentCore Harness |
| `delete-classic-agent` | Remove legacy Bedrock Agents Classic agent (if present) |
| `output` | Print Terraform outputs |
| `destroy` | Tear the environment down |

Typical first run:

```bash
./deploy.sh --action apply
./deploy.sh --action harness            # creates infra/build/harness-arn.txt
./deploy.sh --action apply              # second apply: cloud UI if enable_cloud_ui=true
./deploy.sh --action secret             # store EBS service-account creds (when using real EBS)
./deploy.sh --action verify             # smoke-test the tool → EBS path
./deploy.sh --action invoke             # end-to-end harness test
```

> **Cloud UI note:** When `enable_cloud_ui = true`, the first `apply` creates the
> backend only (~29 resources). CloudFront, API Gateway, and the chat Lambda are
> created on the **second** `apply` after `harness` writes `infra/build/harness-arn.txt`.
> Then run `.\scripts\deploy-cloud-ui.ps1` to build and upload the React UI.

Flags: `--env <name>` (targets `config/<name>.tfvars`), `--auto-approve`,
`--skip-build`, `--dry-run`.

### Dry-run the evolving APIs first

The `gateway`/`harness` actions call the `bedrock-agentcore-control` APIs via
`scripts/agentcore_ops.py` (boto3). Preview commands with `--dry-run` if needed:

```bash
./deploy.sh --action gateway --dry-run
./deploy.sh --action harness --dry-run
```

`deploy.sh` also checks each subcommand exists and warns if your AWS CLI is below
`MIN_AWS_CLI`.

## 4. Post-deploy wiring

1. **Allow-list** every IP in the `nat_allowlist_ips` output on the EBS firewall
   (one per AZ in HA mode; skip when `enable_vpc = false`).
2. Confirm the **Harness** is READY (`infra/build/harness-arn.txt` after `./deploy.sh --action harness`).
3. Attach **Guardrail** policy to the Gateway if required (`guardrail_id`/`guardrail_version` outputs).
4. **Cloud UI:** run `.\scripts\deploy-cloud-ui.ps1` and share `terraform output cloudfront_ui_url`.

## 5. Operate

- **Outputs:** `./deploy.sh --action output` (or `terraform -chdir=infra output`).
- **Local chat UI:** `npm run dev:chat` in `lambdas/` + `npm run dev` in `agent-ui/`
  (or `.\scripts\start-ui.ps1` on Windows).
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
- **Team-safe state (optional):** enable the S3 backend —
  `mv infra/backend.tf.example infra/backend.tf`, then
  `cp config/backend.hcl.example config/backend.hcl` and fill it in (bootstrap
  commands are in that file). `deploy.sh` auto-wires it when `config/backend.hcl`
  exists. Not required for solo dev.

## 7. Tear down

See [delete_steps.md](delete_steps.md) for the full order (harness → empty S3 → destroy).

```bash
./deploy.sh --action destroy
```

Removes the stack (gateway deletion runs via the Terraform destroy provisioner).
The EBS secret and CloudTrail S3 bucket use `force_destroy`/managed deletion.

## 8. Troubleshooting

| Symptom | Likely cause / fix |
|---------|--------------------|
| `... still contains REPLACE_ME` | Fill in `config/<env>.tfvars` |
| `no 'bedrock-agentcore-control create-gateway'` | AWS CLI too old — use boto3 via `scripts/agentcore_ops.py` |
| `apply` prints "SKIP: ... create-gateway" | CLI lacks the verb; run `./deploy.sh --action gateway` after upgrading |
| Cloud UI not created after first `apply` | Expected — run `./deploy.sh --action harness` then `apply` again |
| `HARNESS_ARN not set` / missing `harness-arn.txt` | Run `./deploy.sh --action harness` |
| Tool returns `EBS ISG request failed` | ISG alias/path wrong, creds not set, or NAT IP not allow-listed |
| Lambda can't read the secret | Run `./deploy.sh --action secret`; check KMS `Decrypt` on the role |
| EBS creds not configured error | Secret still holds placeholder — run `--action secret` |

## Related docs

- [deploy_steps.md](deploy_steps.md) — install & redeploy guide
- [harness.md](harness.md) — AgentCore Harness configuration
- [delete_steps.md](delete_steps.md) — complete AWS cleanup
