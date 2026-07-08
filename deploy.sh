#!/usr/bin/env bash
#
# Deployment driver for the Bedrock Agent → AgentCore Gateway (MCP) → Oracle EBS stack.
# Builds the Lambda bundle, runs Terraform, then wires the AgentCore MCP Gateway.
#
# Usage:
#   ./deploy.sh [--env <name>] [--action <action>] [--skip-build] [--auto-approve] [--dry-run]
#
# --dry-run prints the bedrock-agentcore-control / bedrock-agent commands instead
# of running them — use it to verify flags against your AWS CLI version, since
# those APIs are still evolving (min tested aws-cli in MIN_AWS_CLI below).
#
# Actions:
#   apply    build Lambda + terraform apply            (default)
#   plan     build Lambda + terraform plan
#   secret   store EBS ISG credentials in Secrets Manager
#   gateway  (re)create the AgentCore MCP Gateway + Lambda tool target (also run by apply)
#   agent    create the Bedrock agent with the guardrail attached
#   verify   test-invoke a tool Lambda through a simulated Gateway call (checks EBS path)
#   output   print terraform outputs
#   destroy  tear the env down
#
# Typical first run:
#   ./deploy.sh --action apply && ./deploy.sh --action secret \
#     && ./deploy.sh --action gateway && ./deploy.sh --action agent
#
set -euo pipefail

# --------------------------------------------------------------------------
# Resolve paths (script is repo root).
# --------------------------------------------------------------------------
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LAMBDA_DIR="${ROOT_DIR}/lambdas"
INFRA_DIR="${ROOT_DIR}/infra"
CONFIG_DIR="${ROOT_DIR}/config"

# --------------------------------------------------------------------------
# Defaults + arg parsing.
# --------------------------------------------------------------------------
ENV="dev"
ACTION="apply"
SKIP_BUILD="false"
AUTO_APPROVE=""
DRY_RUN="false"

# Minimum AWS CLI that ships the bedrock-agentcore-control / bedrock-agent verbs
# used by the gateway/agent actions. Bump as the APIs stabilise.
MIN_AWS_CLI="2.19.0"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --env)          ENV="$2"; shift 2 ;;
    --action)       ACTION="$2"; shift 2 ;;
    --skip-build)   SKIP_BUILD="true"; shift ;;
    --auto-approve) AUTO_APPROVE="-auto-approve"; shift ;;
    --dry-run)      DRY_RUN="true"; shift ;;
    -h|--help)      grep '^#' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "Unknown argument: $1" >&2; exit 1 ;;
  esac
done

TFVARS="${CONFIG_DIR}/${ENV}.tfvars"
GATEWAY_TOOLS_FILE="${CONFIG_DIR}/gateway-tools.json"
GATEWAY_NAME="ebs-mcp-gateway-${ENV}"
TARGET_NAME="EbsTools"
# Inbound auth for the Gateway endpoint. AWS_IAM keeps it in-account for the MVP;
# switch to CUSTOM_JWT (Cognito/your IdP) before non-dev use. See SCOPE.md §6.
GATEWAY_AUTH_TYPE="AWS_IAM"

# Bedrock agent settings (override AGENT_MODEL_ID for your region's model).
AGENT_NAME="ebs-mcp-agent-${ENV}"
AGENT_MODEL_ID="${AGENT_MODEL_ID:-anthropic.claude-3-5-sonnet-20241022-v2:0}"
AGENT_PROMPT_FILE="${ROOT_DIR}/agent/agent-prompt.txt"

# --------------------------------------------------------------------------
# Helpers.
# --------------------------------------------------------------------------
log()  { printf '\n\033[1;34m▶ %s\033[0m\n' "$*"; }
die()  { printf '\033[1;31m✗ %s\033[0m\n' "$*" >&2; exit 1; }

require_tool() {
  command -v "$1" >/dev/null 2>&1 || die "Required tool not found on PATH: $1"
}

# Warn (don't block) if the AWS CLI is older than the version known to carry the
# evolving bedrock-agentcore-control / bedrock-agent verbs.
check_aws_cli_version() {
  local ver
  ver="$(aws --version 2>&1 | sed -E 's|.*aws-cli/([0-9.]+).*|\1|')"
  local lowest
  lowest="$(printf '%s\n%s\n' "$MIN_AWS_CLI" "$ver" | sort -V | head -1)"
  if [[ "$ver" != "$MIN_AWS_CLI" && "$lowest" != "$MIN_AWS_CLI" ]]; then
    log "WARNING: aws-cli ${ver} < ${MIN_AWS_CLI}; the gateway/agent actions may"
    printf '  reject flags. Run with --dry-run to inspect, or upgrade the AWS CLI.\n'
  fi
}

# Verify a specific service subcommand exists in THIS CLI before using it, so a
# missing/renamed verb fails with clear guidance instead of a raw usage error.
require_cli_cmd() {
  local svc="$1" cmd="$2"
  aws "$svc" "$cmd" help >/dev/null 2>&1 || die \
    "This AWS CLI has no '${svc} ${cmd}'. Upgrade the AWS CLI (>= ${MIN_AWS_CLI}) or check the current verb name with 'aws ${svc} help'. Use --dry-run to see the intended command."
}

# Run an aws CLI call — or, under --dry-run, print it and return a placeholder
# (so command substitution still yields a value for downstream steps).
awsrun() {
  if [[ "$DRY_RUN" == "true" ]]; then
    printf '  [dry-run] aws %s\n' "$*" >&2
    echo "DRY_RUN_PLACEHOLDER"
    return 0
  fi
  aws "$@"
}

preflight() {
  log "Preflight checks"
  require_tool terraform
  require_tool node
  require_tool npm
  require_tool aws
  [[ -f "$TFVARS" ]] || die "Missing var file: $TFVARS (copy from an example and fill it in)"
  if grep -q "REPLACE_ME" "$TFVARS"; then
    die "$TFVARS still contains REPLACE_ME placeholders — fill them in first"
  fi
  echo "  env=${ENV}  action=${ACTION}  tfvars=${TFVARS}  dry_run=${DRY_RUN}"
  check_aws_cli_version
}

build_lambda() {
  if [[ "$SKIP_BUILD" == "true" ]]; then
    log "Skipping Lambda build (--skip-build)"
    return
  fi
  log "Building MCP server Lambda bundle"
  cd "$LAMBDA_DIR"
  if [[ -f package-lock.json ]]; then npm ci; else npm install; fi
  npm run build
  [[ -f "${LAMBDA_DIR}/dist/index.js" ]] || die "Build did not produce dist/index.js"
}

tf() {
  cd "$INFRA_DIR"
  terraform "$@"
}

# terraform init, auto-wiring the S3 backend when config/backend.hcl is present.
tf_init() {
  local backend_args=()
  if [[ -f "${CONFIG_DIR}/backend.hcl" ]]; then
    backend_args+=(-backend-config="${CONFIG_DIR}/backend.hcl")
    log "Using remote S3 backend (config/backend.hcl)"
  fi
  tf init -input=false "${backend_args[@]}"
}

# --------------------------------------------------------------------------
# Read AWS profile/region from the tfvars for aws-cli actions.
# --------------------------------------------------------------------------
# Extract a scalar value from the tfvars file (BSD/GNU-safe: no \s).
tfvar() { grep -E "^[[:space:]]*$1[[:space:]]*=" "$TFVARS" | head -1 | sed -E 's/.*=[[:space:]]*"?([^"#]+)"?.*/\1/' | xargs; }

put_secret() {
  local profile region secret_name
  profile="$(tfvar aws_profile)"
  region="$(tfvar aws_region)"
  log "Populating EBS ISG credentials in Secrets Manager"
  secret_name="$(tf output -raw ebs_secret_name)"
  read -r -p "  EBS service-account username: " EBS_USER
  read -r -s -p "  EBS service-account password: " EBS_PASS; echo
  aws secretsmanager put-secret-value \
    --profile "$profile" --region "$region" \
    --secret-id "$secret_name" \
    --secret-string "$(printf '{"username":"%s","password":"%s"}' "$EBS_USER" "$EBS_PASS")" \
    >/dev/null
  echo "  Secret '${secret_name}' updated."
}

# --------------------------------------------------------------------------
# Create the AgentCore MCP Gateway and register the tool Lambda as a target.
# This is what actually establishes the Bedrock Agent → MCP → EBS connection.
#
# NOTE: the bedrock-agentcore-control API is evolving — if a flag is rejected,
# check `aws bedrock-agentcore-control help` and adjust. The manual reference is
# in agent/agent-instructions.md.
# --------------------------------------------------------------------------
create_gateway() {
  local profile region role_arn lambda_arn tools_json target_config gateway_id
  profile="$(tfvar aws_profile)"
  region="$(tfvar aws_region)"

  require_cli_cmd bedrock-agentcore-control create-gateway
  require_cli_cmd bedrock-agentcore-control create-gateway-target
  [[ -f "$GATEWAY_TOOLS_FILE" ]] || die "Missing tool schema file: $GATEWAY_TOOLS_FILE"

  role_arn="$(tf output -raw gateway_invocation_role_arn)"
  lambda_arn="$(tf output -raw mcp_lambda_arn)"

  log "Creating AgentCore MCP Gateway '${GATEWAY_NAME}'"
  gateway_id="$(awsrun bedrock-agentcore-control create-gateway \
    --profile "$profile" --region "$region" \
    --name "$GATEWAY_NAME" \
    --role-arn "$role_arn" \
    --protocol-type MCP \
    --authorizer-type "$GATEWAY_AUTH_TYPE" \
    --query 'gatewayId' --output text)"
  echo "  gatewayId=${gateway_id}"

  log "Registering Lambda tool target '${TARGET_NAME}' (${lambda_arn})"
  tools_json="$(cat "$GATEWAY_TOOLS_FILE")"
  target_config="$(printf '{"mcp":{"lambda":{"lambdaArn":"%s","toolSchema":{"inlinePayload":%s}}}}' \
    "$lambda_arn" "$tools_json")"

  awsrun bedrock-agentcore-control create-gateway-target \
    --profile "$profile" --region "$region" \
    --gateway-identifier "$gateway_id" \
    --name "$TARGET_NAME" \
    --target-configuration "$target_config" >/dev/null

  echo "  Target registered. Attach gateway '${gateway_id}' to your Bedrock agent"
  echo "  as its tool source (see agent/agent-instructions.md §2)."
}

# --------------------------------------------------------------------------
# Create the Bedrock agent with the guardrail attached, using the TF outputs
# (agent_role_arn, guardrail_id/version). Then attach the AgentCore Gateway as
# the tool source per agent/agent-instructions.md §2.
#
# NOTE: the bedrock-agent API + AgentCore tool wiring is evolving — verify flags
# against `aws bedrock-agent help` for your CLI version.
# --------------------------------------------------------------------------
create_agent() {
  local profile region role_arn guardrail_id guardrail_ver instruction agent_id
  profile="$(tfvar aws_profile)"
  region="$(tfvar aws_region)"

  require_cli_cmd bedrock-agent create-agent
  [[ -f "$AGENT_PROMPT_FILE" ]] || die "Missing agent prompt file: $AGENT_PROMPT_FILE"

  role_arn="$(tf output -raw agent_role_arn)"
  guardrail_id="$(tf output -raw guardrail_id)"
  guardrail_ver="$(tf output -raw guardrail_version)"
  instruction="$(cat "$AGENT_PROMPT_FILE")"

  log "Creating Bedrock agent '${AGENT_NAME}' (model ${AGENT_MODEL_ID})"
  agent_id="$(awsrun bedrock-agent create-agent \
    --profile "$profile" --region "$region" \
    --agent-name "$AGENT_NAME" \
    --agent-resource-role-arn "$role_arn" \
    --foundation-model "$AGENT_MODEL_ID" \
    --instruction "$instruction" \
    --guardrail-configuration "$(printf '{"guardrailIdentifier":"%s","guardrailVersion":"%s"}' "$guardrail_id" "$guardrail_ver")" \
    --query 'agent.agentId' --output text)"
  echo "  agentId=${agent_id}"

  echo "  Agent created with guardrail ${guardrail_id}:${guardrail_ver}."
  echo "  Next: attach the AgentCore Gateway '${GATEWAY_NAME}' as the agent's MCP"
  echo "  tool source, then 'aws bedrock-agent prepare-agent --agent-id ${agent_id}'"
  echo "  (see agent/agent-instructions.md §2)."
}

# --------------------------------------------------------------------------
# Test-invoke a tool Lambda the same way the Gateway would (tool name in the
# client context), to confirm the Lambda → EBS ISG path end-to-end.
#   ./deploy.sh --action verify            # defaults to get_supplier
#   TOOL=get_purchase_order ARGS='{"poNumber":"12345"}' ./deploy.sh --action verify
# --------------------------------------------------------------------------
verify_tool() {
  local profile region fn tool args client_ctx out
  profile="$(tfvar aws_profile)"
  region="$(tfvar aws_region)"
  fn="$(tf output -raw lambda_function_name)"
  tool="${TOOL:-get_supplier}"
  args="${ARGS:-{\"supplierName\":\"ACME\"}}"

  log "Invoking '${fn}' as tool '${tool}' (simulated Gateway call)"
  # Gateway passes the tool name via clientContext.custom.bedrockAgentCoreToolName.
  client_ctx="$(printf '{"custom":{"bedrockAgentCoreToolName":"%s___%s"}}' "$TARGET_NAME" "$tool" | base64)"
  out="$(mktemp)"
  aws lambda invoke \
    --profile "$profile" --region "$region" \
    --function-name "$fn" \
    --client-context "$client_ctx" \
    --payload "$args" --cli-binary-format raw-in-base64-out \
    "$out" >/dev/null
  echo "  Response:"; cat "$out"; echo; rm -f "$out"
}

# --------------------------------------------------------------------------
# Main.
# --------------------------------------------------------------------------
preflight

case "$ACTION" in
  plan)
    build_lambda
    tf_init
    tf plan -var-file="$TFVARS"
    ;;
  apply)
    build_lambda
    tf_init
    tf apply -var-file="$TFVARS" $AUTO_APPROVE
    log "Outputs"
    tf output
    cat <<EOF

Next steps:
  1. ./deploy.sh --env ${ENV} --action secret     # store EBS credentials
  2. Give ALL 'nat_allowlist_ips' (above) to the EBS/ISG firewall team to allow-list.
  3. ./deploy.sh --env ${ENV} --action gateway    # (re)create the MCP Gateway if it was skipped
  4. ./deploy.sh --env ${ENV} --action agent      # create the Bedrock agent + guardrail
  5. ./deploy.sh --env ${ENV} --action verify     # test the Lambda → EBS path
EOF
    ;;
  destroy)
    tf_init
    tf destroy -var-file="$TFVARS" $AUTO_APPROVE
    ;;
  output)
    tf output
    ;;
  secret)
    put_secret
    ;;
  gateway)
    # The gateway is managed by Terraform (null_resource.gateway); re-run it.
    # Falls back to the standalone CLI path if create_gateway=false.
    tf_init
    if tf state list 2>/dev/null | grep -q 'null_resource.gateway'; then
      tf apply -var-file="$TFVARS" -target='null_resource.gateway[0]' $AUTO_APPROVE
    else
      create_gateway
    fi
    ;;
  agent)
    create_agent
    ;;
  verify)
    verify_tool
    ;;
  *)
    die "Unknown action: ${ACTION} (use plan|apply|destroy|output|secret|gateway|agent|verify)"
    ;;
esac

log "Done."