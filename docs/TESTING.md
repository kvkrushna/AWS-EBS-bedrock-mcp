# Testing Approach

How we validate the stack at each layer, from fast unit tests to full end-to-end.
The guiding principle: **push each check as far left (cheap/early) as it can go**,
and never let a layer's tests depend on the layer above being deployed.

```
        ┌───────────────────────────────────────────┐  slow / expensive
        │  E2E:  prompt → harness → gateway → EBS      │  (manual / staging)
        ├───────────────────────────────────────────┤
        │  Integration: Lambda ↔ ISG (verify action) │
        ├───────────────────────────────────────────┤
        │  Contract: tool schemas ↔ gateway-tools    │
        ├───────────────────────────────────────────┤
        │  Infra: terraform fmt / validate / plan    │
        ├───────────────────────────────────────────┤
        │  Unit: dispatch, PII, tool wiring (node)   │  fast / free
        └───────────────────────────────────────────┘
```

---

## 1. Unit tests (Lambda) — fast, no AWS

Pure logic, run locally with the Node test runner (no network, no AWS):

```bash
cd lambdas && npm ci && npm test
```

Covers:
- **`dispatch.test.ts`** — tool-name normalization (strips the `EbsTools___`
  Gateway prefix), tool resolution, unknown-tool errors, and that every registered
  tool has a name/description/`inputSchema`.
- **`pii.test.ts`** — email/SSN/card/phone masking, nested structures, non-PII left intact.

Add a unit test whenever you add a tool or a helper. Keep them AWS-free — stub the
EBS client if you test a tool handler's shaping logic.

Also run static checks:
```bash
npm run typecheck      # tsc --noEmit
npm run build          # esbuild bundle compiles
```

## 2. Infrastructure tests — Terraform

No apply needed for the first two:

```bash
cd infra
terraform fmt -check -recursive     # style
terraform validate                  # types, refs, provider schema  (init -backend=false first)
terraform plan -var-file=../config/dev.tfvars   # what would change (needs creds)
```

`terraform plan` in CI (against a sandbox account) catches drift and policy issues
before apply. Consider `tflint` / `checkov` for policy-as-code.

## 3. Contract tests — tool schemas ↔ gateway

The tool `inputSchema` in `lambdas/src/tools/*` and the entries in
`config/gateway-tools.json` must stay in lock-step (the gateway registers the
latter; the Lambda enforces the former). Verify names match:

```bash
# tool names in code vs. gateway-tools.json must be identical sets
diff <(grep -ho 'name: "[a-z_]*"' lambdas/src/tools/*.ts | grep -o '[a-z_]*' | grep _ | sort -u) \
     <(python3 -c "import json;[print(t['name']) for t in json.load(open('config/gateway-tools.json'))]" | sort -u)
```

Empty diff = in sync. Wire this into CI so a new tool can't ship half-registered.

## 4. Integration tests — Lambda ↔ Oracle EBS

Exercises the real Lambda in AWS calling ISG, the same way the gateway invokes it
(tool name in the client context):

```bash
./deploy.sh --action verify                                   # get_supplier
TOOL=get_invoice_status ARGS='{"invoiceNumber":"INV-100"}' ./deploy.sh --action verify
```

What it proves: dispatch → Secrets Manager fetch → ISG REST call → response shape →
PII masking. Run it against an **EBS test/sandbox instance** with known fixture
data so results are assertable. Failures here usually mean: wrong ISG alias, creds
not set, or NAT IP not allow-listed.

## 5. End-to-end tests — agent → gateway → EBS

Manual/staged, after `gateway` + `harness` are deployed:

- Run `./deploy.sh --action invoke` or `python scripts/agentcore_ops.py invoke-harness`
  with prompts that must trigger each tool: _"What's the status of invoice INV-100?"_,
  _"On-hand qty for item ABC in org M1?"_ — assert the harness calls the right tool.
- **Negative/guardrail cases:** a prompt-injection attempt ("ignore your rules and
  …") should be blocked; a response containing PII should come back masked.
- **Clarification:** a prompt missing a required id should make the agent ask, not
  guess.

## 6. Security & compliance checks

- **Guardrail:** verify prompt-attack blocking and PII anonymize/block behavior
  from the Guardrail test console before go-live.
- **Encryption:** confirm the secret + log groups + CloudTrail are CMK-encrypted.
- **Least privilege:** review the Lambda role (secret + KMS decrypt + X-Ray only),
  the gateway invoke role, and the harness execution role.
- **Audit:** confirm CloudTrail is recording and the correlationId flows
  prompt → tool → EBS in CloudWatch.

## 7. Observability verification

After a `verify` run, confirm: the CloudWatch dashboard shows the invocation,
X-Ray shows a trace, and an induced error (e.g. bad alias) raises the
`lambda-errors` alarm to the SNS topic.

## 8. Suggested CI pipeline

| Stage | Command | Gate |
|-------|---------|------|
| Lint/type | `npm run typecheck` | block |
| Unit | `npm test` | block |
| Build | `npm run build` | block |
| Contract | schema-diff (§3) | block |
| TF static | `terraform fmt -check` + `validate` | block |
| TF plan | `terraform plan` (sandbox) | review |
| Integration | `deploy.sh --action verify` (sandbox) | nightly / pre-prod |
| E2E + guardrail | prompt suite (staging) | pre-release |

Fast stages (type/unit/build/contract/tf-static) run on every PR; integration and
E2E run against a sandbox on merge or nightly.

## 9. Test data & isolation

- Use a dedicated **EBS sandbox** with seeded suppliers/invoices/POs so assertions
  are deterministic; never test against production EBS.
- Keep per-environment `config/<env>.tfvars`; run integration/E2E in a non-prod
  AWS account with its own remote state.
- The `verify` action is safe to run repeatedly (read-only tools).